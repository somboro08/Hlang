-- Idempotent client submissions for lexical contributions.
-- The client request ID is generated once and persisted in the Continuum draft.
ALTER TABLE translations
  ADD COLUMN IF NOT EXISTS client_request_id uuid;

CREATE UNIQUE INDEX IF NOT EXISTS translations_contributor_request_id_idx
  ON translations (contributor_id, client_request_id)
  WHERE client_request_id IS NOT NULL;
