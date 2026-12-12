ALTER TABLE public.media_assets
  DROP CONSTRAINT IF EXISTS media_assets_upload_completion_check;

ALTER TABLE public.media_assets
  ADD CONSTRAINT media_assets_upload_completion_check
  CHECK (status IN ('pending_upload', 'removed') OR upload_completed_at IS NOT NULL);