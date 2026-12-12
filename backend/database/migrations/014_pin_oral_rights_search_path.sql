-- Pin the publication-rights trigger function search path.
ALTER FUNCTION public.enforce_oral_tradition_publication_rights()
  SET search_path = pg_catalog, public;