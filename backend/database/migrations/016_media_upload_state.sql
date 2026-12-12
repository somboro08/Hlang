ALTER TABLE public.media_assets
  DROP CONSTRAINT IF EXISTS media_assets_status_check;

ALTER TABLE public.media_assets
  ADD CONSTRAINT media_assets_status_check
    CHECK (status IN ('pending_upload', 'pending_review', 'approved', 'rejected', 'removed'));

ALTER TABLE public.media_assets
  ALTER COLUMN status SET DEFAULT 'pending_upload';

ALTER TABLE public.media_assets
  ADD COLUMN IF NOT EXISTS upload_completed_at timestamptz;

ALTER TABLE public.media_assets
  DROP CONSTRAINT IF EXISTS media_assets_upload_completion_check;

ALTER TABLE public.media_assets
  ADD CONSTRAINT media_assets_upload_completion_check
    CHECK (status = 'pending_upload' OR upload_completed_at IS NOT NULL);