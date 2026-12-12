# Hlang — modèle linguistique initial

Cette tranche introduit le noyau relationnel du corpus. Elle est indépendante de l'application mobile et de toute langue particulière : Bariba (`bba`) est une configuration de départ, pas une règle du modèle.

## Principes

- Une entrée (`linguistic_items`) représente un élément à documenter : mot, expression, phrase, passage, document, proverbe, chant ou concept.
- Une entrée peut porter plusieurs sens (`linguistic_senses`).
- Une traduction est une proposition indépendante, associée à une langue, éventuellement à un sens, un dialecte et une orthographe. Son statut distingue brouillon, soumission, revue et acceptation.
- Un exemple peut être monolingue au départ : les colonnes source et cible sont indépendantes. Cela permet de conserver une phrase connue dans la langue cible sans inventer son équivalent français.
- Les variantes et relations sont des tables séparées. Un mot peut ainsi être relié à plusieurs objets, concepts, synonymes, contextes ou formes régionales.
- Les catégories sont hiérarchiques et extensibles.
- Les références de sources portent les informations de provenance et de droits. Un contenu dont les droits sont inconnus ne doit pas être considéré comme librement réutilisable.
- Les métadonnées vivent dans PostgreSQL. Les fichiers audio sont stockés dans le bucket Supabase Storage privé `hlang-audio` ; la base conserve uniquement leurs clés et métadonnées.

## Schéma

La migration `001_linguistic_core.sql` crée les tables :

| Domaine | Tables |
| --- | --- |
| Configuration | `languages`, `language_workspaces`, `dialects`, `orthographies` |
| Organisation | `linguistic_categories`, `source_references` |
| Contenu | `linguistic_items`, `linguistic_senses`, `translations`, `linguistic_examples` |
| Relations | `linguistic_relations`, `linguistic_variants` |

Les identifiants contributeur sont des UUID sans clé étrangère pour ne pas coupler le noyau au fournisseur d'authentification. Une future migration d'intégration pourra les relier à Supabase Auth ou à un autre fournisseur.


## Catalogue initial

La migration `003_initial_language_catalog.sql` ajoute les langues de départ Français (`fr`) et Bariba (`bba`), l'espace Français → Bariba et des catégories générales (agriculture, nature, vie quotidienne, expressions et savoirs). Elle ne crée aucun mot ou traduction fictive : le corpus lexical doit provenir de contributions documentées.

L'ordre d'application est strict : `001_linguistic_core.sql`, `002_audio_review_alignment.sql`, `003_initial_language_catalog.sql`, `004_user_identity_profiles.sql`, `005_enable_public_schema_rls.sql`, `006_speaker_identity_uniqueness.sql`, puis `007_private_audio_storage_bucket.sql`.

## Exemple de parcours

1. Créer les langues `fr` et `bba`, puis un espace Français → Bariba.
2. Créer une entrée française `eau` de type `lexical_entry`.
3. Ajouter autant de sens que nécessaire.
4. Ajouter une ou plusieurs propositions Bariba, avec leur dialecte et leur orthographe quand ces informations sont connues.
5. Ajouter des exemples français, Bariba, ou les deux.
6. Ajouter des variantes et des relations sans dupliquer l'entrée initiale.

## Limites assumées de cette première migration

Les migrations `002` et suivantes créent les contributions audio, profils de locuteurs et consentements, votes de revue, tâches de validation, alignements temporels et événements d'audit. Le stockage binaire reste hors PostgreSQL. La génération des datasets versionnés et l'export ML restent à implémenter.

## Application

Sur le projet Supabase Hlang, les migrations `001` à `005` ont déjà été appliquées. La migration `006` est versionnée mais reste à appliquer ; `007` provisionne de façon idempotente le bucket privé `hlang-audio`, qui a déjà été créé et vérifié sur le projet distant. Les écritures sur les tables applicatives passent par l'API Go ; le bucket n'est pas public et aucun secret Storage n'est embarqué dans Flutter.