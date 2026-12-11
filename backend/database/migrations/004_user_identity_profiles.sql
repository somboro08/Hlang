-- Hlang identity and profile foundation.
-- Identity is owned by an external OIDC provider; Hlang stores only the
-- stable issuer + subject pair and application profile data.
-- Apply after 001-003, after reviewing the target database.

create table if not exists user_accounts (
  id uuid primary key default gen_random_uuid(),
  status text not null default 'active'
    check (status in ('active', 'suspended', 'deleted')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists user_identities (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references user_accounts(id) on delete cascade,
  issuer text not null,
  subject text not null,
  email text,
  email_verified boolean not null default false,
  linked_at timestamptz not null default now(),
  last_authenticated_at timestamptz,
  constraint user_identities_issuer_not_blank check (length(btrim(issuer)) > 0),
  constraint user_identities_subject_not_blank check (length(btrim(subject)) > 0),
  constraint user_identities_issuer_subject_unique unique (issuer, subject),
  constraint user_identities_email_verified_requires_email
    check (email_verified = false or email is not null)
);

create index if not exists user_identities_user_id_idx
  on user_identities(user_id);

create table if not exists user_profiles (
  user_id uuid primary key references user_accounts(id) on delete cascade,
  display_name text not null,
  bio text,
  avatar_url text,
  preferred_locale text not null default 'fr',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint user_profiles_display_name_length
    check (length(btrim(display_name)) between 1 and 80),
  constraint user_profiles_bio_length
    check (bio is null or length(bio) <= 500),
  constraint user_profiles_locale_format
    check (preferred_locale ~ '^[a-z]{2,3}(-[a-z0-9]{2,8})*$')
);

create index if not exists user_accounts_status_created_idx
  on user_accounts(status, created_at desc);

drop trigger if exists user_accounts_set_updated_at on user_accounts;
create trigger user_accounts_set_updated_at
  before update on user_accounts
  for each row execute function set_updated_at();

drop trigger if exists user_profiles_set_updated_at on user_profiles;
create trigger user_profiles_set_updated_at
  before update on user_profiles
  for each row execute function set_updated_at();
