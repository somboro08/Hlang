-- Hlang linguistic core — PostgreSQL
-- Apply only after reviewing the deployment environment. This migration is
-- intentionally not executed against any remote database by the mobile CI.

create extension if not exists pgcrypto;

create table if not exists languages (
  code text primary key,
  name text not null,
  endonym text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint languages_code_format check (code ~ '^[a-z0-9][a-z0-9-]{1,15}$')
);

create table if not exists language_workspaces (
  id uuid primary key default gen_random_uuid(),
  source_language_code text not null references languages(code),
  target_language_code text not null references languages(code),
  name text not null,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  constraint workspace_distinct_languages check (source_language_code <> target_language_code),
  constraint workspace_unique_pair unique (source_language_code, target_language_code, name)
);

create table if not exists dialects (
  id uuid primary key default gen_random_uuid(),
  language_code text not null references languages(code) on delete cascade,
  code text not null,
  name text not null,
  region text,
  description text,
  created_at timestamptz not null default now(),
  unique (language_code, code)
);

create table if not exists orthographies (
  id uuid primary key default gen_random_uuid(),
  language_code text not null references languages(code) on delete cascade,
  name text not null,
  version text not null,
  is_default boolean not null default false,
  notes text,
  created_at timestamptz not null default now(),
  unique (language_code, name, version)
);

create unique index if not exists orthographies_one_default_per_language
  on orthographies(language_code) where is_default;

create table if not exists linguistic_categories (
  id uuid primary key default gen_random_uuid(),
  language_code text references languages(code) on delete cascade,
  parent_id uuid references linguistic_categories(id) on delete set null,
  slug text not null,
  label text not null,
  description text,
  sort_order integer not null default 0,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (language_code, parent_id, slug)
);

create table if not exists source_references (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  creator text,
  source_url text,
  publisher text,
  publication_year integer,
  license_code text,
  rights_holder text,
  permission_status text not null default 'unknown'
    check (permission_status in ('unknown', 'pending', 'permitted', 'restricted', 'public_domain')),
  attribution text,
  notes text,
  created_at timestamptz not null default now()
);

create table if not exists linguistic_items (
  id uuid primary key default gen_random_uuid(),
  language_code text not null references languages(code),
  category_id uuid references linguistic_categories(id) on delete set null,
  parent_item_id uuid references linguistic_items(id) on delete set null,
  source_reference_id uuid references source_references(id) on delete set null,
  item_type text not null check (item_type in (
    'lexical_entry', 'phrase', 'sentence', 'passage', 'document',
    'proverb', 'idiom', 'song', 'concept', 'image_prompt'
  )),
  text text not null,
  description text,
  created_by uuid,
  visibility text not null default 'public'
    check (visibility in ('public', 'unlisted', 'private')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists linguistic_items_language_text_idx
  on linguistic_items(language_code, lower(text));
create index if not exists linguistic_items_category_idx
  on linguistic_items(category_id);
create index if not exists linguistic_items_parent_idx
  on linguistic_items(parent_item_id);

create table if not exists linguistic_senses (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references linguistic_items(id) on delete cascade,
  definition text not null,
  part_of_speech text,
  usage_note text,
  dialect_id uuid references dialects(id) on delete set null,
  sort_order integer not null default 0,
  created_by uuid,
  created_at timestamptz not null default now()
);

create index if not exists linguistic_senses_item_order_idx
  on linguistic_senses(item_id, sort_order);

create table if not exists translations (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references linguistic_items(id) on delete cascade,
  sense_id uuid references linguistic_senses(id) on delete set null,
  language_code text not null references languages(code),
  dialect_id uuid references dialects(id) on delete set null,
  orthography_id uuid references orthographies(id) on delete set null,
  text text not null,
  status text not null default 'draft'
    check (status in ('draft', 'submitted', 'under_review', 'accepted', 'rejected', 'needs_revision')),
  contributor_id uuid,
  confidence_note text,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists translations_item_language_idx
  on translations(item_id, language_code);
create index if not exists translations_review_queue_idx
  on translations(status, created_at);

create table if not exists linguistic_examples (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references linguistic_items(id) on delete cascade,
  sense_id uuid references linguistic_senses(id) on delete set null,
  source_language_code text references languages(code),
  source_text text,
  target_language_code text references languages(code),
  target_text text,
  context text,
  dialect_id uuid references dialects(id) on delete set null,
  contributor_id uuid,
  created_at timestamptz not null default now(),
  constraint examples_have_text check (
    nullif(btrim(source_text), '') is not null
    or nullif(btrim(target_text), '') is not null
  )
);

create index if not exists linguistic_examples_item_idx
  on linguistic_examples(item_id);

create table if not exists linguistic_relations (
  id uuid primary key default gen_random_uuid(),
  from_item_id uuid not null references linguistic_items(id) on delete cascade,
  to_item_id uuid not null references linguistic_items(id) on delete cascade,
  relation_kind text not null check (relation_kind in (
    'refers_to', 'part_of', 'synonym_of', 'antonym_of',
    'derived_from', 'related_to', 'used_in', 'variant_of'
  )),
  note text,
  created_by uuid,
  created_at timestamptz not null default now(),
  constraint linguistic_relations_distinct_items check (from_item_id <> to_item_id),
  unique (from_item_id, to_item_id, relation_kind)
);

create index if not exists linguistic_relations_to_item_idx
  on linguistic_relations(to_item_id, relation_kind);

create table if not exists linguistic_variants (
  id uuid primary key default gen_random_uuid(),
  item_id uuid not null references linguistic_items(id) on delete cascade,
  form text not null,
  variant_kind text not null default 'spelling'
    check (variant_kind in ('spelling', 'pronunciation', 'regional', 'historical', 'other')),
  dialect_id uuid references dialects(id) on delete set null,
  orthography_id uuid references orthographies(id) on delete set null,
  note text,
  contributor_id uuid,
  created_at timestamptz not null default now(),
  unique (item_id, form, dialect_id, variant_kind)
);

create index if not exists linguistic_variants_item_idx
  on linguistic_variants(item_id);

create or replace function set_updated_at()
returns trigger language plpgsql as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists linguistic_items_set_updated_at on linguistic_items;
create trigger linguistic_items_set_updated_at
  before update on linguistic_items
  for each row execute function set_updated_at();

drop trigger if exists translations_set_updated_at on translations;
create trigger translations_set_updated_at
  before update on translations
  for each row execute function set_updated_at();
