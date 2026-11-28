-- Housekeeping from the Supabase performance advisor.
--
-- 1. RLS policies called auth.uid() once per row. Wrapped in a subselect it is
--    evaluated once per query. The conditions are otherwise unchanged.
alter policy "add own events" on public.app_events with check (((user_id IS NULL) OR (user_id = (select auth.uid()))));
alter policy "own bottles" on public.cellar_bottles using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "own collections" on public.cellar_collections using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "own placements" on public.cellar_placements using ((user_id = (select auth.uid()))) with check (((user_id = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM cellar_bottles b
  WHERE ((b.id = cellar_placements.bottle_id) AND (b.user_id = (select auth.uid())))))));
alter policy "own shelves" on public.cellar_shelves using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "members like visible comments" on public.comment_likes with check (((user_id = (select auth.uid())) AND is_member() AND (EXISTS ( SELECT 1
   FROM review_comments c
  WHERE ((c.id = comment_likes.comment_id) AND can_view_entry(c.entry_id))))));
alter policy "remove own comment likes" on public.comment_likes using ((user_id = (select auth.uid())));
alter policy "file reports" on public.content_reports with check (((reporter_id = (select auth.uid())) AND (status = 'open'::report_status)));
alter policy "see own reports" on public.content_reports using ((reporter_id = (select auth.uid())));
alter policy "own device tokens" on public.device_tokens using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "members react to visible entries" on public.entry_reactions with check (((user_id = (select auth.uid())) AND is_member() AND can_view_entry(entry_id)));
alter policy "reactions visible with entry" on public.entry_reactions using ((can_view_entry(entry_id) AND (NOT is_blocked_between((select auth.uid()), user_id))));
alter policy "remove own reactions" on public.entry_reactions using ((user_id = (select auth.uid())));
alter policy "record shares of visible entries" on public.entry_shares with check (((user_id = (select auth.uid())) AND can_view_entry(entry_id)));
alter policy "owners read their invite code" on public.invite_codes using ((user_id = (select auth.uid())));
alter policy "delete own notifications" on public.notifications using ((recipient_id = (select auth.uid())));
alter policy "mark own notifications read" on public.notifications using ((recipient_id = (select auth.uid()))) with check ((recipient_id = (select auth.uid())));
alter policy "own notifications" on public.notifications using (((recipient_id = (select auth.uid())) AND (NOT is_blocked_between(recipient_id, actor_id))));
alter policy "users update own profile" on public.profiles using ((id = (select auth.uid()))) with check ((id = (select auth.uid())));
alter policy "authors or entry owners delete comments" on public.review_comments using (((user_id = (select auth.uid())) OR (EXISTS ( SELECT 1
   FROM tasting_entries e
  WHERE ((e.id = review_comments.entry_id) AND (e.user_id = (select auth.uid())))))));
alter policy "comments visible with entry" on public.review_comments using ((can_view_entry(entry_id) AND ((user_id = (select auth.uid())) OR (NOT hidden_by_moderation)) AND (NOT is_blocked_between((select auth.uid()), user_id)) AND (NOT (EXISTS ( SELECT 1
   FROM content_reports r
  WHERE ((r.reporter_id = (select auth.uid())) AND (r.comment_id = review_comments.id)))))));
alter policy "users comment on visible entries" on public.review_comments with check (((user_id = (select auth.uid())) AND can_view_entry(entry_id)));
alter policy "users like visible entries" on public.review_likes with check (((user_id = (select auth.uid())) AND can_view_entry(entry_id)));
alter policy "users remove own likes" on public.review_likes using ((user_id = (select auth.uid())));
alter policy "own scan history" on public.scan_history using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "entries visible per visibility" on public.tasting_entries using ((can_view_content(user_id, visibility) AND ((user_id = (select auth.uid())) OR (NOT hidden_by_moderation)) AND (NOT (EXISTS ( SELECT 1
   FROM content_reports r
  WHERE ((r.reporter_id = (select auth.uid())) AND (r.entry_id = tasting_entries.id)))))));
alter policy "users delete own entries" on public.tasting_entries using ((user_id = (select auth.uid())));
alter policy "users update own entries" on public.tasting_entries using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "users write own entries" on public.tasting_entries with check ((user_id = (select auth.uid())));
alter policy "private notes owner only" on public.tasting_private_notes using ((user_id = (select auth.uid()))) with check (((user_id = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM tasting_entries e
  WHERE ((e.id = tasting_private_notes.entry_id) AND (e.user_id = (select auth.uid())))))));
alter policy "own blocks" on public.user_blocks using ((blocker_id = (select auth.uid()))) with check ((blocker_id = (select auth.uid())));
alter policy "follows visible to participants or when content is visible" on public.user_follows using (((follower_id = (select auth.uid())) OR (followee_id = (select auth.uid())) OR ((status = 'accepted'::follow_status) AND can_view_profile_content(followee_id) AND can_view_profile_content(follower_id))));
alter policy "users follow as themselves" on public.user_follows with check (((follower_id = (select auth.uid())) AND (NOT is_blocked_between(follower_id, followee_id))));
alter policy "users unfollow or remove followers" on public.user_follows using (((follower_id = (select auth.uid())) OR (followee_id = (select auth.uid()))));
alter policy "users delete own reviews" on public.wine_reviews using ((user_id = (select auth.uid())));
alter policy "users update own reviews" on public.wine_reviews using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));
alter policy "users write own reviews" on public.wine_reviews with check (((user_id = (select auth.uid())) AND (EXISTS ( SELECT 1
   FROM tasting_entries e
  WHERE ((e.id = wine_reviews.entry_id) AND (e.user_id = (select auth.uid())))))));
alter policy "own wishlist" on public.wishlists using ((user_id = (select auth.uid()))) with check ((user_id = (select auth.uid())));

-- 2. Foreign keys without an index: deleting the referenced row (an account,
--    an entry, a wine) had to scan the whole referencing table. The catalog's
--    created_by/uploaded_by columns are mostly empty, so those are partial.
create index if not exists activities_entry_id_idx on public.activities (entry_id);
create index if not exists activities_subject_user_id_idx on public.activities (subject_user_id);
create index if not exists activities_vintage_id_idx on public.activities (vintage_id);
create index if not exists cellar_bottles_collection_id_idx on public.cellar_bottles (collection_id);
create index if not exists cellar_bottles_vintage_id_idx on public.cellar_bottles (vintage_id);
create index if not exists comment_likes_user_id_idx on public.comment_likes (user_id);
create index if not exists content_reports_comment_id_idx on public.content_reports (comment_id);
create index if not exists content_reports_entry_id_idx on public.content_reports (entry_id);
create index if not exists content_reports_reported_user_id_idx on public.content_reports (reported_user_id);
create index if not exists device_tokens_user_id_idx on public.device_tokens (user_id);
create index if not exists entry_reactions_user_id_idx on public.entry_reactions (user_id);
create index if not exists entry_shares_user_id_idx on public.entry_shares (user_id);
create index if not exists notifications_actor_id_idx on public.notifications (actor_id);
create index if not exists notifications_entry_id_idx on public.notifications (entry_id);
create index if not exists review_comments_parent_id_idx on public.review_comments (parent_id);
create index if not exists review_comments_user_id_idx on public.review_comments (user_id);
create index if not exists scan_history_vintage_id_idx on public.scan_history (vintage_id);
create index if not exists tasting_private_notes_user_id_idx on public.tasting_private_notes (user_id);
create index if not exists wine_reviews_user_id_idx on public.wine_reviews (user_id);
create index if not exists wishlists_vintage_id_idx on public.wishlists (vintage_id);
create index if not exists wine_images_uploaded_by_idx on public.wine_images (uploaded_by) where uploaded_by is not null;
create index if not exists wine_products_created_by_idx on public.wine_products (created_by) where created_by is not null;
create index if not exists wine_vintages_created_by_idx on public.wine_vintages (created_by) where created_by is not null;
create index if not exists wineries_created_by_idx on public.wineries (created_by) where created_by is not null;

-- 3. An exact duplicate, and a grapes index nothing queries.
drop index if exists public.review_comments_entry_time;
drop index if exists public.wine_products_grapes_idx;
