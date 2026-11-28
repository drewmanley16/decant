-- Screens that made several requests one after another now make one.
-- All are security invoker: every row still goes through the same RLS policies
-- as the direct table reads they replace, so nobody sees anything new.

-- Discover: rated wines (most ratings first), padded with the wider catalog.
-- Was three requests (rating ids, their rows, the padding).
create or replace function public.catalog_sample(lim int default 40)
returns setof public.wine_catalog
language sql stable security invoker
set search_path to 'public'
as $$
  with rated as (
    select s.vintage_id as id, row_number() over (order by s.ratings_count desc) as pos
    from public.wine_rating_stats s
    order by s.ratings_count desc
    limit greatest(1, least(lim, 100))
  ), pad as (
    select v.id, 1000 + row_number() over () as pos
    from public.wine_vintages v
    where not exists (select 1 from rated r where r.id = v.id)
    limit greatest(0, least(lim, 100) - (select count(*) from rated))
  ), ids as (select * from rated union all select * from pad)
  select wc.* from ids join public.wine_catalog wc on wc.id = ids.id
  order by ids.pos;
$$;

-- Profile header: the profile, its counts and the viewer's relation to it.
-- Was five requests in a row.
create or replace function public.profile_summary(target uuid)
returns table(profile jsonb, followers bigint, following bigint, tastings bigint, my_status text)
language sql stable security invoker
set search_path to 'public'
as $$
  select to_jsonb(p),
    (select count(*) from public.user_follows f where f.followee_id = p.id and f.status = 'accepted'),
    (select count(*) from public.user_follows f where f.follower_id = p.id and f.status = 'accepted'),
    (select count(*) from public.tasting_entries t where t.user_id = p.id),
    (select f.status::text from public.user_follows f where f.follower_id = auth.uid() and f.followee_id = p.id)
  from public.profiles p
  where p.id = target;
$$;

-- Friends feed page: activity by the viewer and the people they follow.
-- Was two requests in a row (who I follow, then their activity).
create or replace function public.feed_activities(before timestamptz default null, lim int default 30)
returns table(id uuid, actor_id uuid, kind public.activity_kind, vintage_id uuid, entry_id uuid, created_at timestamptz)
language sql stable security invoker
set search_path to 'public'
as $$
  select a.id, a.actor_id, a.kind, a.vintage_id, a.entry_id, a.created_at
  from public.activities a
  where (a.actor_id = auth.uid()
         or a.actor_id in (select f.followee_id from public.user_follows f
                           where f.follower_id = auth.uid() and f.status = 'accepted'))
    and (before is null or a.created_at < before)
  order by a.created_at desc
  limit greatest(1, least(lim, 100));
$$;

-- Wine page: tastings of this wine by people the viewer follows.
-- Was two requests in a row.
create or replace function public.friend_ratings(wine uuid)
returns setof public.tasting_entries
language sql stable security invoker
set search_path to 'public'
as $$
  select t.* from public.tasting_entries t
  where t.vintage_id = wine
    and t.user_id in (select f.followee_id from public.user_follows f
                      where f.follower_id = auth.uid() and f.status = 'accepted')
  order by t.created_at desc;
$$;

revoke all on function public.catalog_sample(int) from public, anon;
revoke all on function public.profile_summary(uuid) from public, anon;
revoke all on function public.feed_activities(timestamptz, int) from public, anon;
revoke all on function public.friend_ratings(uuid) from public, anon;
grant execute on function public.catalog_sample(int) to authenticated;
grant execute on function public.profile_summary(uuid) to authenticated;
grant execute on function public.feed_activities(timestamptz, int) to authenticated;
grant execute on function public.friend_ratings(uuid) to authenticated;
