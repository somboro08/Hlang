-- Pin the search_path for trigger functions flagged by Supabase security
-- advisors. These are invoker trigger functions; no privilege escalation is
-- introduced by this setting.

ALTER FUNCTION public.set_updated_at() SET search_path = pg_catalog, public;
ALTER FUNCTION public.set_review_task_author() SET search_path = pg_catalog, public;
ALTER FUNCTION public.prevent_self_review_vote() SET search_path = pg_catalog, public;
