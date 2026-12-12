-- Audio uploads are created as idempotent server-side records before a
-- short-lived Supabase Storage upload URL is issued. Text metadata is retained
-- with the contribution so recordings can be reviewed even before corpus
-- vocabulary is normalized into a linguistic_items row.

alter table audio_contributions
  add column if not exists upload_id uuid,
  add column if not exists language_code text references languages(code) on delete set null,
  add column if not exists source_text text,
  add column if not exists target_text text,
  add column if not exists context_note text,
  add column if not exists upload_expires_at timestamptz;

update audio_contributions
set upload_id = gen_random_uuid()
where upload_id is null;

alter table audio_contributions
  alter column upload_id set default gen_random_uuid(),
  alter column upload_id set not null;

create unique index if not exists audio_contributions_upload_id_uidx
  on audio_contributions(upload_id);

alter table audio_contributions
  drop constraint if exists audio_has_prompt;

alter table audio_contributions
  add constraint audio_has_prompt check (
    item_id is not null
    or translation_id is not null
    or nullif(btrim(source_text), '') is not null
    or nullif(btrim(target_text), '') is not null
  );

create index if not exists audio_contributions_contributor_status_idx
  on audio_contributions(contributor_id, status, created_at desc);

