-- Open sign-ups: a new account is a member straight away, no invite code needed.
--
-- The app only shows its invite step when `member_since` is null, so this also opens
-- versions already on the App Store. Invite links keep working to show who invited you.
-- To go back to invite-only: alter table public.profiles alter column member_since drop default;

alter table public.profiles alter column member_since set default now();

-- Let in everyone who signed up but got stuck at the invite step.
update public.profiles set member_since = now() where member_since is null;
