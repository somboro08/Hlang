-- Community-proposed linguistic relations with independent moderation.
CREATE TABLE IF NOT EXISTS linguistic_relation_proposals (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  from_item_id uuid NOT NULL REFERENCES linguistic_items(id) ON DELETE CASCADE,
  to_item_id uuid NOT NULL REFERENCES linguistic_items(id) ON DELETE CASCADE,
  relation_kind text NOT NULL CHECK (relation_kind IN (
    'refers_to', 'part_of', 'synonym_of', 'antonym_of',
    'derived_from', 'related_to', 'used_in', 'variant_of'
  )),
  note text,
  created_by uuid NOT NULL REFERENCES user_accounts(id) ON DELETE CASCADE,
  status text NOT NULL DEFAULT 'pending'
    CHECK (status IN ('pending', 'approved', 'rejected')),
  reviewer_id uuid REFERENCES user_accounts(id) ON DELETE RESTRICT,
  review_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  reviewed_at timestamptz,
  CONSTRAINT relation_proposal_distinct_items CHECK (from_item_id <> to_item_id),
  CONSTRAINT relation_proposal_note_length CHECK (note IS NULL OR length(note) <= 1000),
  CONSTRAINT relation_proposal_review_note_length CHECK (review_note IS NULL OR length(review_note) <= 2000),
  CONSTRAINT relation_proposal_review_state CHECK (
    (status = 'pending' AND reviewer_id IS NULL AND reviewed_at IS NULL)
    OR (status <> 'pending' AND reviewer_id IS NOT NULL AND reviewed_at IS NOT NULL)
  )
);

CREATE UNIQUE INDEX IF NOT EXISTS linguistic_relation_one_pending_proposal_idx
  ON linguistic_relation_proposals(from_item_id, to_item_id, relation_kind)
  WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS linguistic_relation_review_queue_idx
  ON linguistic_relation_proposals(created_at, id)
  WHERE status = 'pending';

CREATE INDEX IF NOT EXISTS linguistic_relation_author_history_idx
  ON linguistic_relation_proposals(created_by, created_at DESC);

ALTER TABLE linguistic_relation_proposals ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS linguistic_relation_proposals_deny_client_access
  ON linguistic_relation_proposals;
CREATE POLICY linguistic_relation_proposals_deny_client_access
  ON linguistic_relation_proposals FOR ALL TO anon, authenticated
  USING (false) WITH CHECK (false);
