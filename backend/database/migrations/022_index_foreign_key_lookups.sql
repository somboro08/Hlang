-- Cover the remaining foreign-key lookups reported by the Supabase
-- performance advisor. These indexes also make deletes and moderation joins
-- cheaper as the linguistic corpus grows.
CREATE INDEX IF NOT EXISTS audio_contributions_language_code_idx
  ON audio_contributions(language_code);
CREATE INDEX IF NOT EXISTS audio_contributions_translation_id_idx
  ON audio_contributions(translation_id);
CREATE INDEX IF NOT EXISTS audio_segments_item_id_idx
  ON audio_segments(item_id);
CREATE INDEX IF NOT EXISTS audio_segments_language_code_idx
  ON audio_segments(language_code);
CREATE INDEX IF NOT EXISTS language_learning_units_orthography_id_idx
  ON language_learning_units(orthography_id);
CREATE INDEX IF NOT EXISTS language_workspaces_target_language_code_idx
  ON language_workspaces(target_language_code);
CREATE INDEX IF NOT EXISTS linguistic_categories_parent_id_idx
  ON linguistic_categories(parent_id);
CREATE INDEX IF NOT EXISTS linguistic_examples_dialect_id_idx
  ON linguistic_examples(dialect_id);
CREATE INDEX IF NOT EXISTS linguistic_examples_sense_id_idx
  ON linguistic_examples(sense_id);
CREATE INDEX IF NOT EXISTS linguistic_examples_source_language_code_idx
  ON linguistic_examples(source_language_code);
CREATE INDEX IF NOT EXISTS linguistic_examples_target_language_code_idx
  ON linguistic_examples(target_language_code);
CREATE INDEX IF NOT EXISTS linguistic_items_source_reference_id_idx
  ON linguistic_items(source_reference_id);
CREATE INDEX IF NOT EXISTS linguistic_relation_proposals_reviewer_id_idx
  ON linguistic_relation_proposals(reviewer_id);
CREATE INDEX IF NOT EXISTS linguistic_relation_proposals_to_item_id_idx
  ON linguistic_relation_proposals(to_item_id);
CREATE INDEX IF NOT EXISTS linguistic_senses_dialect_id_idx
  ON linguistic_senses(dialect_id);
CREATE INDEX IF NOT EXISTS linguistic_variants_dialect_id_idx
  ON linguistic_variants(dialect_id);
CREATE INDEX IF NOT EXISTS linguistic_variants_orthography_id_idx
  ON linguistic_variants(orthography_id);
CREATE INDEX IF NOT EXISTS media_asset_reviews_reviewer_id_idx
  ON media_asset_reviews(reviewer_id);
CREATE INDEX IF NOT EXISTS media_assets_speaker_id_idx
  ON media_assets(speaker_id);
CREATE INDEX IF NOT EXISTS oral_tradition_records_audio_contribution_id_idx
  ON oral_tradition_records(audio_contribution_id);
CREATE INDEX IF NOT EXISTS oral_tradition_records_dialect_id_idx
  ON oral_tradition_records(dialect_id);
CREATE INDEX IF NOT EXISTS oral_tradition_records_reviewed_by_idx
  ON oral_tradition_records(reviewed_by);
CREATE INDEX IF NOT EXISTS oral_tradition_records_source_reference_id_idx
  ON oral_tradition_records(source_reference_id);
CREATE INDEX IF NOT EXISTS oral_tradition_records_speaker_id_idx
  ON oral_tradition_records(speaker_id);
CREATE INDEX IF NOT EXISTS oral_tradition_reviews_reviewer_id_idx
  ON oral_tradition_reviews(reviewer_id);
CREATE INDEX IF NOT EXISTS review_tasks_audio_contribution_id_idx
  ON review_tasks(audio_contribution_id);
CREATE INDEX IF NOT EXISTS review_tasks_translation_id_idx
  ON review_tasks(translation_id);
CREATE INDEX IF NOT EXISTS speaker_profiles_preferred_language_code_idx
  ON speaker_profiles(preferred_language_code);
CREATE INDEX IF NOT EXISTS translations_dialect_id_idx
  ON translations(dialect_id);
CREATE INDEX IF NOT EXISTS translations_language_code_idx
  ON translations(language_code);
CREATE INDEX IF NOT EXISTS translations_orthography_id_idx
  ON translations(orthography_id);
CREATE INDEX IF NOT EXISTS translations_sense_id_idx
  ON translations(sense_id);
