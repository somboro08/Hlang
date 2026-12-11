-- Initial Hlang workspace configuration. No lexical sample data is seeded:
-- the corpus must contain community-provided, provenance-aware contributions.

INSERT INTO languages (code, name, endonym)
VALUES
  ('fr', 'Français', 'Français'),
  ('bba', 'Bariba', NULL)
ON CONFLICT (code) DO NOTHING;

INSERT INTO language_workspaces (source_language_code, target_language_code, name)
SELECT 'fr', 'bba', 'Français – Bariba'
WHERE NOT EXISTS (
  SELECT 1 FROM language_workspaces
  WHERE source_language_code = 'fr'
    AND target_language_code = 'bba'
    AND name = 'Français – Bariba'
);

INSERT INTO linguistic_categories (language_code, slug, label, description, sort_order)
SELECT NULL, seed.slug, seed.label, seed.description, seed.sort_order
FROM (VALUES
  ('agriculture', 'Agriculture', 'Cultures, récoltes, sols et pratiques agricoles', 10),
  ('nature', 'Nature', 'Animaux, plantes, paysages et environnement', 20),
  ('daily-life', 'Vie quotidienne', 'Objets, alimentation, maison et activités', 30),
  ('expressions', 'Expressions', 'Proverbes, idiomes et expressions', 40),
  ('knowledge', 'Savoirs', 'Sciences, techniques et connaissances', 50)
) AS seed(slug, label, description, sort_order)
WHERE NOT EXISTS (
  SELECT 1 FROM linguistic_categories existing
  WHERE existing.language_code IS NULL AND existing.slug = seed.slug
);
