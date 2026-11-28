-- Search and label matching computed name_key() (unaccent + lower) on every
-- candidate row, which costs ~13x a plain lower(). Store the keys once, and add
-- GiST trigram indexes so the nearest names can be read straight off the index
-- (ORDER BY key <-> query) instead of scoring every match.
alter table public.wine_products
  add column name_k text generated always as (public.name_key(name)) stored,
  add column place_k text generated always as (public.name_key(coalesce(region, '') || ' ' || coalesce(appellation, ''))) stored;

alter table public.wineries
  add column name_k text generated always as (public.name_key(name)) stored;

create index wine_products_name_k_gist on public.wine_products using gist (name_k extensions.gist_trgm_ops);
create index wine_products_name_k_gin on public.wine_products using gin (name_k extensions.gin_trgm_ops);
create index wine_products_place_k_gin on public.wine_products using gin (place_k extensions.gin_trgm_ops);
create index wine_products_name_k_prefix on public.wine_products (name_k text_pattern_ops);
create index wine_products_name_order on public.wine_products (name, id);
create index wineries_name_k_gist on public.wineries using gist (name_k extensions.gist_trgm_ops);
create index wineries_name_k_prefix on public.wineries (name_k text_pattern_ops);

analyze public.wine_products;
analyze public.wineries;
