-- Search and label matching, take 2.
--
-- Before: every text match was scored (name_key() per row), so a common word
-- ("pinot": 15k products, "cabernet sauvignon": 12k) or a 1-2 letter query
-- (no trigram index help: "ch" matched 35k) took 2-10s, and an empty query
-- sorted all 185k vintages by rating count (~4s).
--
-- Now:
--   * names are read from the stored keys (name_k / place_k), not recomputed;
--   * the nearest names come straight off the GiST index (ORDER BY key <-> q),
--     capped, so ranking only ever sees a few hundred candidates. Results are
--     ranked by the same similarity as before, so the top of the list matches;
--   * 1-2 letter queries match the start of a wine or winery name;
--   * an empty query lists rated wines first, then the rest in name order,
--     read from the name index instead of sorting the whole catalog.

create or replace function public.search_wines(q text default ''::text, types wine_type[] default null::wine_type[], country_filter text default null::text, region_filter text default null::text, grape_filter text default null::text, vintage_filter integer default null::integer, max_price numeric default null::numeric, min_rating numeric default null::numeric, lim integer default 40)
returns setof wine_catalog
language plpgsql stable
set search_path to 'public', 'extensions'
as $fn$
declare
  k text := public.name_key(trim(coalesce(q, '')));
  pat text := '%' || k || '%';
  n int := greatest(1, least(coalesce(lim, 40), 100));
  filtered boolean := types is not null or country_filter is not null or region_filter is not null
    or grape_filter is not null or vintage_filter is not null or max_price is not null or min_rating is not null;
  -- Filters are applied after the text step, so leave them more candidates.
  cap int := case when filtered then 2000 else 300 end;
  hit_ids uuid[];
  page_ids uuid[];
  filters constant text := $f$
        ($2::wine_type[] is null or p.type = any($2))
    and ($3::text is null or p.country ilike $3)
    and ($4::text is null or p.region ilike $4)
    and ($5::text is null or exists (select 1 from unnest(p.grapes) g where g ilike $5))
    and ($6::int is null or v.year = $6)
    and ($7::numeric is null or v.price_estimate <= $7) $f$;
begin
  if k = '' then
    -- No text: rated wines first (most ratings first), then everything else by name.
    execute $q$
      select array(select id from (
        (select v.id, 0 as grp, s.ratings_count as rc, p.name, v.year
           from public.wine_rating_stats s
           join public.wine_vintages v on v.id = s.vintage_id
           join public.wine_products p on p.id = v.product_id
          where $q$ || filters || $q$
            and ($8::numeric is null or s.avg_rating >= $8)
          order by s.ratings_count desc, p.name, v.year desc nulls last
          limit $9)
        union all
        (select v.id, 1, 0, p.name, v.year
           from public.wine_products p
           join public.wine_vintages v on v.product_id = p.id
          where $8::numeric is null and $q$ || filters || $q$
            and not exists (select 1 from public.tasting_entries t
                            where t.vintage_id = v.id and t.rating is not null and t.visibility = 'public')
          order by p.name, v.year desc nulls last
          limit $9)
      ) x order by grp, rc desc, name, year desc nulls last limit $9) $q$
    into page_ids
    using null::uuid[], types, country_filter, region_filter, grape_filter, vintage_filter, max_price, min_rating, n;
  else
    if length(k) < 3 then
      -- Too short for trigrams: match the start of a wine or winery name.
      execute $q$
        select coalesce(array_agg(distinct id), '{}') from (
          (select p.id from public.wine_products p where p.name_k like $1 order by p.name_k limit $3)
          union all
          (select p.id from (select w.id from public.wineries w where w.name_k like $1 order by w.name_k limit 100) w
             join public.wine_products p on p.winery_id = w.id limit $3)
        ) h $q$
      into hit_ids using k || '%', k, cap;
    else
      execute $q$
        select coalesce(array_agg(distinct id), '{}') from (
          -- Nearest wine names first; keep the ones that actually match.
          (select c.id from (select p.id, p.name_k from public.wine_products p order by p.name_k <-> $2 limit $3) c
            where c.name_k like $1 or c.name_k % $2)
          union all
          -- Nearest wineries, then their wines.
          (select p.id from (select w.id, w.name_k from public.wineries w order by w.name_k <-> $2 limit 50) w
             join public.wine_products p on p.winery_id = w.id
            where w.name_k like $1 or w.name_k % $2
            limit $3)
          union all
          (select p.id from public.wine_products p where p.place_k like $1 limit $3)
          union all
          (select p.id from public.wine_products p
            where cardinality(p.grapes) > 0 and exists (select 1 from unnest(p.grapes) g where public.name_key(g) like $1)
            limit $3)
        ) h $q$
      into hit_ids using pat, k, cap;
    end if;
    if cardinality(hit_ids) = 0 then return; end if;

    execute $q$
      select array(
        select v.id
        from public.wine_vintages v
        join public.wine_products p on p.id = v.product_id
        join public.wineries w on w.id = p.winery_id
        left join public.wine_rating_stats s on s.vintage_id = v.id
        where p.id = any($1) and $q$ || filters || $q$
          and ($8::numeric is null or s.avg_rating >= $8)
        order by greatest(similarity(p.name_k, $10), similarity(w.name_k, $10)) desc,
          coalesce(s.ratings_count, 0) desc, p.name, v.year desc nulls last
        limit $9
      ) $q$
      into page_ids
      using hit_ids, types, country_filter, region_filter, grape_filter, vintage_filter, max_price, min_rating, n, k;
  end if;

  -- An id array keeps this a primary-key lookup on the view.
  return query
    select wc.* from public.wine_catalog wc
    where wc.id = any(page_ids)
    order by array_position(page_ids, wc.id);
end
$fn$;

-- Label matching: same approach. Nearest names off the index, capped, then the
-- same scoring as before.
create or replace function public.match_wines(producer text, wine_name text, vintage integer default null, lim integer default 5)
returns table(vintage_id uuid, score real)
language plpgsql stable
set search_path to 'public', 'extensions'
as $fn$
declare
  name_q text := public.name_key(coalesce(wine_name, producer, ''));
  producer_q text := public.name_key(coalesce(producer, wine_name, ''));
  full_q text := public.name_key(coalesce(producer, '') || ' ' || coalesce(wine_name, ''));
begin
  return query execute $q$
    with hits as (
      select c.id from (select p.id, p.name_k from public.wine_products p order by p.name_k <-> $1 limit 200) c
       where c.name_k % $1 or c.name_k % $3
      union
      select c.id from (select p.id, p.name_k from public.wine_products p order by p.name_k <-> $3 limit 200) c
       where c.name_k % $1 or c.name_k % $3
      union
      -- Nearest wineries: their wines count if the winery or the wine name matches.
      -- A shared wine name ("Sauvignon Blanc") has thousands of exact ties, so
      -- this is what brings in the right producer's bottle among them.
      select p.id from (select w.id, w.name_k from public.wineries w order by w.name_k <-> $2 limit 200) w
        join public.wine_products p on p.winery_id = w.id
       where w.name_k % $2 or p.name_k % $1 or p.name_k % $3
    ), scored as (
      select v.id, v.year, p.vintage_config,
        greatest(similarity(p.name_k, $1), similarity(p.name_k, $3)) * 0.6
        + similarity(w.name_k, $2) * 0.4 as base
      from hits
      join public.wine_products p on p.id = hits.id
      join public.wineries w on w.id = p.winery_id
      join public.wine_vintages v on v.product_id = p.id
    )
    select id, (base * case
       when $4::int is null then 0.9
       when year = $4 then 1.0
       -- An "any vintage" row for a vintage wine is the right wine; ensure_vintage() fills in the year.
       when year is null and coalesce(vintage_config, 'vintage') = 'vintage' then 0.97
       else 0.75 end)::real as score
    from scored
    order by score desc
    limit least($5, 20) $q$
  using name_q, producer_q, full_q, vintage, lim;
end
$fn$;

-- The old expression indexes are only used by the functions replaced above
-- (merge_lwin_import compares keys with =, which uses the btree ones).
drop index if exists public.wine_products_name_trgm;
drop index if exists public.wineries_name_trgm;
drop index if exists public.wine_products_name_key_trgm;
drop index if exists public.wineries_name_key_trgm;
drop index if exists public.wine_products_place_key_trgm;
