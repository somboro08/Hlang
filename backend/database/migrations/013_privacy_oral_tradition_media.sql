-- HLang privacy requests, oral traditions and rights-aware image metadata.
-- All new records are private by default. The Go API uses the server database
-- connection; direct Data API access remains denied for anon/authenticated.

CREATE TABLE IF NOT EXISTS privacy_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
  request_type text NOT NULL CHECK (request_type IN ('export', 'deletion')),
  status text NOT NULL DEFAULT 'requested'
    CHECK (status IN ('requested', 'processing', 'completed', 'rejected', 'cancelled')),
  requested_at timestamptz NOT NULL DEFAULT now(),
  completed_at timestamptz,
  completion_note text,
  CONSTRAINT privacy_requests_completion_consistent CHECK (
    (status = 'completed' AND completed_at IS NOT NULL)
    OR (status <> 'completed' AND completed_at IS NULL)
  ),
  CONSTRAINT privacy_requests_note_length CHECK (
    completion_note IS NULL OR length(completion_note) <= 2000
  )
);

CREATE INDEX IF NOT EXISTS privacy_requests_user_history_idx
  ON privacy_requests(user_id, requested_at DESC);

CREATE UNIQUE INDEX IF NOT EXISTS privacy_requests_one_open_per_type_idx
  ON privacy_requests(user_id, request_type)
  WHERE status IN ('requested', 'processing');

CREATE TABLE IF NOT EXISTS oral_tradition_records (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  language_code text NOT NULL REFERENCES languages(code) ON DELETE RESTRICT,
  dialect_id uuid REFERENCES dialects(id) ON DELETE SET NULL,
  record_type text NOT NULL CHECK (record_type IN ('proverb', 'song')),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 1 AND 180),
  original_text text NOT NULL CHECK (length(btrim(original_text)) BETWEEN 1 AND 12000),
  translation_text text,
  context_note text,
  genre text,
  speaker_id uuid NOT NULL REFERENCES speaker_profiles(id) ON DELETE RESTRICT,
  contributor_id uuid REFERENCES user_accounts(id) ON DELETE SET NULL,
  audio_contribution_id uuid REFERENCES audio_contributions(id) ON DELETE SET NULL,
  source_reference_id uuid REFERENCES source_references(id) ON DELETE SET NULL,
  attribution_mode text NOT NULL DEFAULT 'anonymous'
    CHECK (attribution_mode IN ('named', 'anonymous')),
  visibility text NOT NULL DEFAULT 'private'
    CHECK (visibility IN ('private', 'community', 'public')),
  publication_status text NOT NULL DEFAULT 'draft'
    CHECK (publication_status IN ('draft', 'under_review', 'published', 'rejected', 'archived')),
  reviewed_by uuid REFERENCES user_accounts(id) ON DELETE SET NULL,
  reviewed_at timestamptz,
  published_at timestamptz,
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT oral_tradition_text_lengths CHECK (
    translation_text IS NULL OR length(translation_text) <= 12000
  ),
  CONSTRAINT oral_tradition_context_lengths CHECK (
    context_note IS NULL OR length(context_note) <= 4000
  ),
  CONSTRAINT oral_tradition_genre_length CHECK (
    genre IS NULL OR length(genre) <= 80
  ),
  CONSTRAINT oral_tradition_publication_metadata CHECK (
    publication_status <> 'published' OR published_at IS NOT NULL
  )
);

CREATE INDEX IF NOT EXISTS oral_tradition_public_catalog_idx
  ON oral_tradition_records(language_code, record_type, genre, created_at DESC)
  WHERE publication_status = 'published' AND visibility = 'public';

CREATE INDEX IF NOT EXISTS oral_tradition_contributor_history_idx
  ON oral_tradition_records(contributor_id, created_at DESC);

CREATE OR REPLACE FUNCTION enforce_oral_tradition_publication_rights()
RETURNS trigger
LANGUAGE plpgsql
AS $$
DECLARE
  current_consent text;
  audio_speaker_id uuid;
BEGIN
  IF NEW.audio_contribution_id IS NOT NULL THEN
    SELECT speaker_id INTO audio_speaker_id
    FROM audio_contributions
    WHERE id = NEW.audio_contribution_id;

    IF NOT FOUND OR audio_speaker_id <> NEW.speaker_id THEN
      RAISE EXCEPTION 'oral tradition audio must belong to the declared speaker';
    END IF;
  END IF;

  IF NEW.publication_status = 'published' AND NEW.visibility = 'public' THEN
    SELECT status INTO current_consent
    FROM speaker_consents
    WHERE speaker_id = NEW.speaker_id
      AND purpose = 'public_distribution'
    ORDER BY created_at DESC, id DESC
    LIMIT 1;

    IF current_consent IS DISTINCT FROM 'granted' THEN
      RAISE EXCEPTION 'public distribution consent is required';
    END IF;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS oral_tradition_publication_rights ON oral_tradition_records;
CREATE TRIGGER oral_tradition_publication_rights
  BEFORE INSERT OR UPDATE OF speaker_id, audio_contribution_id, visibility, publication_status
  ON oral_tradition_records
  FOR EACH ROW EXECUTE FUNCTION enforce_oral_tradition_publication_rights();

DROP TRIGGER IF EXISTS oral_tradition_set_updated_at ON oral_tradition_records;
CREATE TRIGGER oral_tradition_set_updated_at
  BEFORE UPDATE ON oral_tradition_records
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE IF NOT EXISTS media_assets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  owner_id uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
  speaker_id uuid REFERENCES speaker_profiles(id) ON DELETE SET NULL,
  linguistic_item_id uuid REFERENCES linguistic_items(id) ON DELETE CASCADE,
  oral_tradition_id uuid REFERENCES oral_tradition_records(id) ON DELETE CASCADE,
  object_key text NOT NULL UNIQUE,
  mime_type text NOT NULL CHECK (mime_type IN ('image/jpeg', 'image/png', 'image/webp')),
  file_size_bytes bigint NOT NULL CHECK (file_size_bytes BETWEEN 1 AND 10485760),
  checksum_sha256 text NOT NULL CHECK (checksum_sha256 ~ '^[a-f0-9]{64}$'),
  source_type text NOT NULL
    CHECK (source_type IN ('author_owned', 'public_domain', 'open_license', 'explicit_permission')),
  source_url text,
  creator_name text,
  license_code text,
  rights_evidence text,
  rights_confirmed boolean NOT NULL DEFAULT false,
  allowed_uses text[] NOT NULL DEFAULT ARRAY['community']::text[],
  visibility text NOT NULL DEFAULT 'private'
    CHECK (visibility IN ('private', 'community', 'public')),
  status text NOT NULL DEFAULT 'pending_review'
    CHECK (status IN ('pending_review', 'approved', 'rejected', 'removed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT media_asset_has_parent CHECK (
    linguistic_item_id IS NOT NULL OR oral_tradition_id IS NOT NULL
  ),
  CONSTRAINT media_asset_allowed_uses CHECK (
    allowed_uses <@ ARRAY['community', 'research', 'model_training', 'public_distribution']::text[]
    AND cardinality(allowed_uses) > 0
  ),
  CONSTRAINT media_asset_rights_evidence CHECK (
    rights_confirmed = false OR (
      source_type = 'author_owned'
      OR (source_type = 'public_domain' AND length(btrim(COALESCE(rights_evidence, ''))) > 0)
      OR (source_type = 'open_license' AND length(btrim(COALESCE(license_code, ''))) > 0)
      OR (source_type = 'explicit_permission' AND length(btrim(COALESCE(rights_evidence, ''))) > 0)
    )
  ),
  CONSTRAINT media_asset_public_rights CHECK (
    visibility <> 'public' OR (
      status = 'approved'
      AND rights_confirmed
      AND 'public_distribution' = ANY(allowed_uses)
    )
  )
);

CREATE INDEX IF NOT EXISTS media_assets_owner_history_idx
  ON media_assets(owner_id, created_at DESC);

CREATE INDEX IF NOT EXISTS media_assets_item_idx
  ON media_assets(linguistic_item_id)
  WHERE status = 'approved';

CREATE INDEX IF NOT EXISTS media_assets_oral_tradition_idx
  ON media_assets(oral_tradition_id)
  WHERE status = 'approved';

DROP TRIGGER IF EXISTS media_assets_set_updated_at ON media_assets;
CREATE TRIGGER media_assets_set_updated_at
  BEFORE UPDATE ON media_assets
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Images are stored privately; the API issues short-lived URLs only after
-- checking ownership, moderation state, and the requested usage permission.
INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
VALUES (
  'hlang-images',
  'hlang-images',
  false,
  10485760,
  ARRAY['image/jpeg', 'image/png', 'image/webp']::text[]
)
ON CONFLICT (id) DO UPDATE
SET public = false,
    file_size_limit = 10485760,
    allowed_mime_types = EXCLUDED.allowed_mime_types;

ALTER TABLE privacy_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE oral_tradition_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE media_assets ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS privacy_requests_deny_client_access ON privacy_requests;
CREATE POLICY privacy_requests_deny_client_access
  ON privacy_requests FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);

DROP POLICY IF EXISTS oral_tradition_records_deny_client_access ON oral_tradition_records;
CREATE POLICY oral_tradition_records_deny_client_access
  ON oral_tradition_records FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);

DROP POLICY IF EXISTS media_assets_deny_client_access ON media_assets;
CREATE POLICY media_assets_deny_client_access
  ON media_assets FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);
