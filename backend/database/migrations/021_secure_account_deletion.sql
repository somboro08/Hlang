-- Durable, explicitly confirmed account-deletion workflow.
ALTER TABLE privacy_requests
  ALTER COLUMN user_id DROP NOT NULL;

ALTER TABLE privacy_requests
  DROP CONSTRAINT IF EXISTS privacy_requests_user_id_fkey;

ALTER TABLE privacy_requests
  ADD CONSTRAINT privacy_requests_user_id_fkey
  FOREIGN KEY (user_id) REFERENCES user_accounts(id) ON DELETE SET NULL;

ALTER TABLE privacy_requests
  ADD COLUMN IF NOT EXISTS processing_started_at timestamptz,
  ADD COLUMN IF NOT EXISTS attempt_count integer NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS last_error text;

ALTER TABLE privacy_requests
  ADD CONSTRAINT privacy_requests_attempt_count_nonnegative
  CHECK (attempt_count >= 0);

CREATE INDEX IF NOT EXISTS privacy_requests_deletion_worker_idx
  ON privacy_requests(status, processing_started_at, requested_at)
  WHERE request_type = 'deletion' AND status = 'processing';

-- Review history stays immutable to normal application operations. A narrowly
-- scoped transaction-local flag allows the server's account-erasure workflow
-- to remove reviewer-linked personal data before deleting the account.
CREATE OR REPLACE FUNCTION prevent_language_learning_review_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF TG_OP = 'DELETE'
     AND current_setting('hlang.privacy_deletion', true) = 'on' THEN
    RETURN OLD;
  END IF;

  RAISE EXCEPTION 'language learning review history is append-only'
    USING ERRCODE = '55000';
END;
$$;
