-- Hlang audio contributions, consent, review workflow and temporal alignment.
-- Metadata only: binary audio stays in the private Supabase Storage bucket; it is never stored in PostgreSQL.

create table if not exists speaker_profiles (
  id uuid primary key default gen_random_uuid(),
  user_id uuid,
  display_name text,
  preferred_language_code text references languages(code) on delete set null,
  region text,
  metadata jsonb not null default '{}'::jsonb,
  is_public boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists speaker_consents (
  id uuid primary key default gen_random_uuid(),
  speaker_id uuid not null references speaker_profiles(id) on delete cascade,
  purpose text not null check (purpose in (
    'community_playback', 'research', 'model_training', 'public_distribution'
  )),
  status text not null check (status in ('granted', 'withdrawn', 'pending')),
  consent_text_version text not null,
  granted_at timestamptz,
  withdrawn_at timestamptz,
  evidence_reference text,
  created_at timestamptz not null default now(),
  constraint consent_dates_consistent check (
    (status = 'granted' and granted_at is not null and withdrawn_at is null)
    or (status = 'withdrawn' and withdrawn_at is not null)
    or status = 'pending'
  )
);

create index if not exists speaker_consents_active_idx
  on speaker_consents(speaker_id, purpose, status);

create table if not exists audio_contributions (
  id uuid primary key default gen_random_uuid(),
  item_id uuid references linguistic_items(id) on delete cascade,
  translation_id uuid references translations(id) on delete set null,
  speaker_id uuid not null references speaker_profiles(id) on delete restrict,
  contributor_id uuid,
  object_key text not null unique,
  mime_type text not null,
  file_size_bytes bigint not null check (file_size_bytes > 0),
  duration_ms integer not null check (duration_ms > 0),
  sample_rate_hz integer,
  channels smallint,
  checksum_sha256 text,
  status text not null default 'uploaded' check (status in (
    'pending_upload', 'uploaded', 'under_review', 'community_verified',
    'alignment_pending', 'text_aligned', 'ready_for_export',
    'rejected', 'needs_rerecording', 'quarantined'
  )),
  captured_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint audio_has_prompt check (item_id is not null or translation_id is not null),
  constraint audio_channels_valid check (channels is null or channels between 1 and 8),
  constraint audio_sample_rate_valid check (sample_rate_hz is null or sample_rate_hz between 8000 and 192000)
);

create index if not exists audio_contributions_item_status_idx
  on audio_contributions(item_id, status, created_at);
create index if not exists audio_contributions_speaker_idx
  on audio_contributions(speaker_id, created_at);

create table if not exists review_tasks (
  id uuid primary key default gen_random_uuid(),
  translation_id uuid references translations(id) on delete cascade,
  audio_contribution_id uuid references audio_contributions(id) on delete cascade,
  contributor_id uuid not null,
  status text not null default 'open'
    check (status in ('open', 'in_progress', 'accepted', 'rejected', 'cancelled', 'expired')),
  required_votes smallint not null default 2 check (required_votes between 1 and 20),
  due_at timestamptz,
  created_at timestamptz not null default now(),
  completed_at timestamptz,
  constraint review_task_exactly_one_target check (
    (translation_id is not null and audio_contribution_id is null)
    or (translation_id is null and audio_contribution_id is not null)
  )
);

create index if not exists review_tasks_queue_idx
  on review_tasks(status, due_at, created_at);

create table if not exists review_votes (
  id uuid primary key default gen_random_uuid(),
  task_id uuid not null references review_tasks(id) on delete cascade,
  reviewer_id uuid not null,
  decision text not null check (decision in ('approve', 'reject', 'needs_revision')),
  comment text,
  created_at timestamptz not null default now(),
  unique (task_id, reviewer_id)
);

create index if not exists review_votes_task_decision_idx
  on review_votes(task_id, decision);

-- Derive the task author from the target row; callers cannot nominate another author.
create or replace function set_review_task_author()
returns trigger language plpgsql as $
declare
  target_author uuid;
begin
  if new.translation_id is not null then
    select contributor_id into target_author
    from translations where id = new.translation_id;
  else
    select contributor_id into target_author
    from audio_contributions where id = new.audio_contribution_id;
  end if;

  if not found then
    raise exception 'Review target does not exist';
  end if;

  if target_author is null then
    raise exception 'Review target must have a contributor before it can be reviewed';
  end if;

  if new.contributor_id is not null and new.contributor_id <> target_author then
    raise exception 'Review task author must match the contribution author';
  end if;

  new.contributor_id := target_author;
  return new;
end;
$;

drop trigger if exists review_tasks_set_author on review_tasks;
create trigger review_tasks_set_author
  before insert or update of translation_id, audio_contribution_id, contributor_id
  on review_tasks
  for each row execute function set_review_task_author();

-- Keep the author on the task and enforce the no-self-review rule at the DB boundary.
create or replace function prevent_self_review_vote()
returns trigger language plpgsql as $$
declare
  task_author uuid;
begin
  select contributor_id into task_author
  from review_tasks
  where id = new.task_id
  for update;

  if not found then
    raise exception 'Review task % does not exist', new.task_id;
  end if;

  if task_author is not null and new.reviewer_id = task_author then
    raise exception 'Contributors cannot review their own contribution';
  end if;

  return new;
end;
$$;

drop trigger if exists review_votes_no_self_review on review_votes;
create trigger review_votes_no_self_review
  before insert or update of reviewer_id, task_id on review_votes
  for each row execute function prevent_self_review_vote();

create table if not exists audio_segments (
  id uuid primary key default gen_random_uuid(),
  audio_contribution_id uuid not null references audio_contributions(id) on delete cascade,
  item_id uuid references linguistic_items(id) on delete set null,
  segment_index integer not null check (segment_index >= 0),
  start_ms integer not null check (start_ms >= 0),
  end_ms integer not null check (end_ms > start_ms),
  text text,
  language_code text references languages(code) on delete set null,
  alignment_status text not null default 'pending'
    check (alignment_status in ('pending', 'aligned', 'needs_review', 'rejected')),
  created_at timestamptz not null default now(),
  unique (audio_contribution_id, segment_index)
);

create index if not exists audio_segments_timeline_idx
  on audio_segments(audio_contribution_id, start_ms, end_ms);

create table if not exists contribution_events (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check (entity_type in (
    'translation', 'audio', 'review_task', 'audio_segment'
  )),
  entity_id uuid not null,
  actor_id uuid,
  event_type text not null,
  previous_state jsonb,
  next_state jsonb,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists contribution_events_entity_idx
  on contribution_events(entity_type, entity_id, created_at);

drop trigger if exists audio_contributions_set_updated_at on audio_contributions;
create trigger audio_contributions_set_updated_at
  before update on audio_contributions
  for each row execute function set_updated_at();
