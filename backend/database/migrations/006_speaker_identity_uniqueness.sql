-- Hlang speaker identity uniqueness for authenticated consent management.
-- Apply after migration 004 and migration 002 have been installed.

CREATE UNIQUE INDEX IF NOT EXISTS speaker_profiles_user_id_unique
  ON speaker_profiles(user_id)
  WHERE user_id IS NOT NULL;
