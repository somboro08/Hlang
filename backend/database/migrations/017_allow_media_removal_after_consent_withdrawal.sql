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
  -- Withdrawal/removal must always remain possible, even after a consent is revoked.
  IF NEW.status = 'removed' THEN
    RETURN NEW;
  END IF;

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