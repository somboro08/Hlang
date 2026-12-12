-- A review quorum may request a correction without treating the work as rejected.
ALTER TABLE review_tasks DROP CONSTRAINT IF EXISTS review_tasks_status_check;
ALTER TABLE review_tasks
  ADD CONSTRAINT review_tasks_status_check
  CHECK (status IN ('open', 'in_progress', 'accepted', 'rejected', 'needs_revision', 'cancelled', 'expired'));
