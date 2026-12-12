-- Provision Hlang's private audio bucket. The application server is the only
-- component allowed to access objects; Flutter uploads through the Go API.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'hlang-audio',
  'hlang-audio',
  false,
  12582912,
  ARRAY['audio/wav']::text[]
)
ON CONFLICT (id) DO UPDATE
SET
  name = EXCLUDED.name,
  public = false,
  file_size_limit = EXCLUDED.file_size_limit,
  allowed_mime_types = EXCLUDED.allowed_mime_types;
