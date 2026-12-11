-- Hlang uses the Go API as the only application-data access path.
-- The mobile client must not query the Supabase Data API directly.
-- No client-facing policies are created for the public schema.
--
-- The Go API connects with the server-side postgres role (BYPASSRLS) so
-- these policies protect against anon/authenticated Data API access without
-- blocking trusted backend queries. Never expose this database credential
-- or the Supabase service-role key to Flutter.
DO $$
DECLARE
  t RECORD;
BEGIN
  FOR t IN
    SELECT tablename
    FROM pg_tables
    WHERE schemaname = 'public'
  LOOP
    EXECUTE format(
      'ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',
      t.tablename
    );
  END LOOP;
END
$$;
