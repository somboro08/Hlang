CREATE TABLE IF NOT EXISTS oral_tradition_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  oral_tradition_id uuid NOT NULL REFERENCES oral_tradition_records(id) ON DELETE CASCADE,
  reviewer_id uuid REFERENCES user_accounts(id) ON DELETE SET NULL,
  decision text NOT NULL CHECK (decision IN ('approve', 'reject')),
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT oral_tradition_review_note_length CHECK (note IS NULL OR length(note) <= 2000)
);

CREATE TABLE IF NOT EXISTS media_asset_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  media_asset_id uuid NOT NULL REFERENCES media_assets(id) ON DELETE CASCADE,
  reviewer_id uuid REFERENCES user_accounts(id) ON DELETE SET NULL,
  decision text NOT NULL CHECK (decision IN ('approve', 'reject')),
  note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT media_asset_review_note_length CHECK (note IS NULL OR length(note) <= 2000)
);

CREATE INDEX IF NOT EXISTS oral_tradition_reviews_record_history_idx
  ON oral_tradition_reviews(oral_tradition_id, created_at DESC);
CREATE INDEX IF NOT EXISTS media_asset_reviews_asset_history_idx
  ON media_asset_reviews(media_asset_id, created_at DESC);

ALTER TABLE oral_tradition_reviews ENABLE ROW LEVEL SECURITY;
ALTER TABLE media_asset_reviews ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS oral_tradition_reviews_deny_client_access ON oral_tradition_reviews;
CREATE POLICY oral_tradition_reviews_deny_client_access
  ON oral_tradition_reviews FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);

DROP POLICY IF EXISTS media_asset_reviews_deny_client_access ON media_asset_reviews;
CREATE POLICY media_asset_reviews_deny_client_access
  ON media_asset_reviews FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);