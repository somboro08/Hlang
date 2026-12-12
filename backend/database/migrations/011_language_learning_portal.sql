-- Versioned, language-neutral learning content. No linguistic facts are seeded:
-- Bariba orthography and grammar must be supplied and validated by qualified speakers.
ALTER TABLE orthographies
  ADD COLUMN IF NOT EXISTS publication_status text NOT NULL DEFAULT 'draft'
  CHECK (publication_status IN ('draft', 'under_review', 'published', 'archived'));

CREATE TABLE IF NOT EXISTS language_learning_units (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  language_code text NOT NULL REFERENCES languages(code) ON DELETE CASCADE,
  orthography_id uuid REFERENCES orthographies(id) ON DELETE SET NULL,
  slug text NOT NULL,
  unit_type text NOT NULL CHECK (unit_type IN ('alphabet', 'orthography', 'grammar', 'vocabulary', 'exercise')),
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 2 AND 120),
  summary text NOT NULL DEFAULT '' CHECK (length(summary) <= 500),
  level text NOT NULL DEFAULT 'beginner' CHECK (level IN ('beginner', 'intermediate', 'advanced')),
  estimated_minutes integer NOT NULL DEFAULT 5 CHECK (estimated_minutes BETWEEN 1 AND 240),
  sections jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(sections) = 'array'),
  sort_order integer NOT NULL DEFAULT 0,
  publication_status text NOT NULL DEFAULT 'draft'
    CHECK (publication_status IN ('draft', 'under_review', 'published', 'archived')),
  version integer NOT NULL DEFAULT 1 CHECK (version > 0),
  created_by uuid,
  reviewed_by uuid,
  reviewed_at timestamptz,
  published_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT language_learning_units_slug_version_unique UNIQUE(language_code, slug, version),
  CONSTRAINT language_learning_units_publication_metadata CHECK (
    publication_status <> 'published' OR published_at IS NOT NULL
  )
);

CREATE INDEX IF NOT EXISTS language_learning_units_public_list_idx
  ON language_learning_units(language_code, unit_type, level, sort_order, published_at DESC)
  WHERE publication_status = 'published';

CREATE TABLE IF NOT EXISTS language_graphemes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  orthography_id uuid NOT NULL REFERENCES orthographies(id) ON DELETE CASCADE,
  grapheme text NOT NULL CHECK (length(btrim(grapheme)) BETWEEN 1 AND 16),
  phoneme text,
  display_name text,
  example_text text,
  example_translation text,
  sort_order integer NOT NULL DEFAULT 0,
  publication_status text NOT NULL DEFAULT 'draft'
    CHECK (publication_status IN ('draft', 'under_review', 'published', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(orthography_id, grapheme)
);

CREATE INDEX IF NOT EXISTS language_graphemes_public_order_idx
  ON language_graphemes(orthography_id, sort_order, grapheme)
  WHERE publication_status = 'published';

CREATE TABLE IF NOT EXISTS orthography_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  orthography_id uuid NOT NULL REFERENCES orthographies(id) ON DELETE CASCADE,
  slug text NOT NULL,
  title text NOT NULL CHECK (length(btrim(title)) BETWEEN 2 AND 120),
  explanation text NOT NULL CHECK (length(btrim(explanation)) BETWEEN 1 AND 4000),
  examples jsonb NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(examples) = 'array'),
  sort_order integer NOT NULL DEFAULT 0,
  publication_status text NOT NULL DEFAULT 'draft'
    CHECK (publication_status IN ('draft', 'under_review', 'published', 'archived')),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(orthography_id, slug)
);

CREATE INDEX IF NOT EXISTS orthography_rules_public_order_idx
  ON orthography_rules(orthography_id, sort_order, title)
  WHERE publication_status = 'published';

DROP TRIGGER IF EXISTS language_learning_units_set_updated_at ON language_learning_units;
CREATE TRIGGER language_learning_units_set_updated_at
  BEFORE UPDATE ON language_learning_units
  FOR EACH ROW EXECUTE FUNCTION set_updated_at();

ALTER TABLE language_learning_units ENABLE ROW LEVEL SECURITY;
ALTER TABLE language_graphemes ENABLE ROW LEVEL SECURITY;
ALTER TABLE orthography_rules ENABLE ROW LEVEL SECURITY;
