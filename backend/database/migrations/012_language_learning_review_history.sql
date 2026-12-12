-- Immutable editorial review history. The Go API is the only database access path.
CREATE TABLE IF NOT EXISTS language_learning_reviews (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  unit_id uuid NOT NULL REFERENCES language_learning_units(id) ON DELETE RESTRICT,
  reviewer_id uuid NOT NULL REFERENCES user_profiles(user_id) ON DELETE RESTRICT,
  decision text NOT NULL CHECK (decision IN ('approved', 'changes_requested')),
  note text NOT NULL DEFAULT '' CHECK (length(note) <= 4000),
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT language_learning_reviews_rejection_note_required
    CHECK (decision <> 'changes_requested' OR length(btrim(note)) > 0)
);

CREATE INDEX IF NOT EXISTS language_learning_reviews_unit_history_idx
  ON language_learning_reviews(unit_id, created_at DESC, id DESC);

CREATE INDEX IF NOT EXISTS language_learning_reviews_reviewer_history_idx
  ON language_learning_reviews(reviewer_id, created_at DESC);

ALTER TABLE language_learning_reviews ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE language_learning_reviews FROM anon, authenticated;

CREATE OR REPLACE FUNCTION prevent_language_learning_review_mutation()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'language learning review history is append-only'
    USING ERRCODE = '55000';
END;
$$;

DROP TRIGGER IF EXISTS language_learning_reviews_immutable ON language_learning_reviews;
CREATE TRIGGER language_learning_reviews_immutable
  BEFORE UPDATE OR DELETE ON language_learning_reviews
  FOR EACH ROW EXECUTE FUNCTION prevent_language_learning_review_mutation();
