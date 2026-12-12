-- Enforce data-use consent for image assets when a speaker identity is attached.
ALTER TABLE public.media_assets
  DROP CONSTRAINT IF EXISTS media_asset_rights_evidence;

ALTER TABLE public.media_assets
  ADD CONSTRAINT media_asset_rights_evidence CHECK (
    rights_confirmed = false OR (
      length(btrim(COALESCE(rights_evidence, ''))) > 0
      AND (
        source_type = 'author_owned'
        OR (source_type = 'public_domain' AND length(btrim(COALESCE(source_url, ''))) > 0)
        OR (source_type = 'open_license' AND length(btrim(COALESCE(license_code, ''))) > 0)
        OR (source_type = 'explicit_permission' AND length(btrim(COALESCE(rights_evidence, ''))) > 0)
      )
    )
  );

CREATE OR REPLACE FUNCTION public.enforce_media_asset_usage_consent()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = pg_catalog, public
AS $$
DECLARE
  speaker_owner uuid;
  required_purpose text;
  latest_status text;
BEGIN
  IF NEW.speaker_id IS NOT NULL THEN
    SELECT user_id INTO speaker_owner
    FROM public.speaker_profiles
    WHERE id = NEW.speaker_id;

    IF NOT FOUND OR speaker_owner IS DISTINCT FROM NEW.owner_id THEN
      RAISE EXCEPTION 'media speaker profile must belong to the authenticated owner';
    END IF;

    FOREACH required_purpose IN ARRAY ARRAY['research', 'model_training', 'public_distribution']::text[] LOOP
      IF required_purpose = ANY(NEW.allowed_uses) THEN
        SELECT status INTO latest_status
        FROM public.speaker_consents
        WHERE speaker_id = NEW.speaker_id AND purpose = required_purpose
        ORDER BY created_at DESC, id DESC
        LIMIT 1;

        IF latest_status IS DISTINCT FROM 'granted' THEN
          RAISE EXCEPTION 'current % consent is required for this media usage', required_purpose;
        END IF;
      END IF;
    END LOOP;
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS media_asset_usage_consent ON public.media_assets;
CREATE TRIGGER media_asset_usage_consent
  BEFORE INSERT OR UPDATE OF owner_id, speaker_id, allowed_uses, rights_confirmed, visibility, status
  ON public.media_assets
  FOR EACH ROW EXECUTE FUNCTION public.enforce_media_asset_usage_consent();