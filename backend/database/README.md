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
- Les métadonnées vivent dans PostgreSQL. Les fichiers audio et images seront stockés dans un stockage objet ; la base conservera leurs clés et métadonnées dans une migration dédiée.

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

L'ordre d'application est strict : `001_linguistic_core.sql` à `011_language_learning_portal.sql`. Les migrations `004` à `008` ajoutent l'identité, RLS, l'unicité des locuteurs, le pipeline d'envoi audio et la sécurisation des fonctions SQL. La migration `009` ajoute `translations.client_request_id` et son index unique partiel pour rendre les soumissions lexicales idempotentes par contributeur. La migration `010` ajoute l'état `needs_revision` aux tâches de revue afin de distinguer une demande de correction d'un rejet définitif. La migration `011` ajoute le portail pédagogique versionné : leçons structurées, inventaire des graphèmes et règles orthographiques.

## Portail pédagogique (migration 011)\n\n- `language_learning_units` contient les leçons par langue, type, niveau et version. Les sections structurées portent un titre, un texte et des exemples. Seules les unités `published` sont exposées par l'API publique.\n- `orthographies.publication_status` contrôle la publication d'une version d'orthographe. Une seule orthographe publiée par langue est sélectionnée en priorité via `is_default`.\n- `language_graphemes` documente les graphèmes, phonèmes et exemples associés à une orthographe.\n- `orthography_rules` documente les règles et leurs exemples. Les lignes non publiées ne sont jamais servies par les routes publiques.\n- Les nouvelles tables ont RLS activé sans politiques client : lecture exclusivement via l'API Go, comme pour le reste du modèle.\n- Aucun alphabet ni aucune règle Bariba ne sont préremplis. Les locuteurs et spécialistes doivent fournir puis valider ces données avant publication.\n\nL'API expose `GET /v1/learning/units`, `GET /v1/learning/units/{slug}` et `GET /v1/learning/reference`.\n\n## Exemple de parcours

1. Créer les langues `fr` et `bba`, puis un espace Français → Bariba.
2. Créer une entrée française `eau` de type `lexical_entry`.
3. Ajouter autant de sens que nécessaire.
4. Ajouter une ou plusieurs propositions Bariba, avec leur dialecte et leur orthographe quand ces informations sont connues.
5. Ajouter des exemples français, Bariba, ou les deux.

## Soumission lexicale depuis l'application

L'API `POST /v1/contributions/lexical` crée en transaction une entrée source `unlisted`, une proposition de traduction `submitted`, un éventuel exemple bilingue, une tâche de revue à deux votes et un événement d'audit. L'entrée reste invisible dans le corpus public jusqu'à l'atteinte du quorum d'approbation ; un rejet la laisse non publiée. Le mobile conserve un UUID de requête dans le brouillon Continuum et l'API l'associe au contributeur pour qu'une répétition réseau ne crée pas une seconde contribution. L'application n'accède pas directement aux tables Supabase : toutes les écritures passent par l'API Go.

La revue peut se conclure par `accepted`, `rejected` ou `needs_revision`. Une demande de correction exige un commentaire du réviseur. L'auteur retrouve ses contributions via `GET /v1/me/contributions`, consulte les retours et peut modifier uniquement sa propre traduction en attente de correction via `PATCH /v1/me/contributions/{id}/correction`. La correction et la création d'une nouvelle tâche de revue sont transactionnelles ; les votes et événements de la tâche précédente sont conservés.
6. Ajouter des variantes et des relations sans dupliquer l'entrée initiale.

## Limites assumées de cette première migration

Les tables de contributions audio, profils de locuteurs et consentements, votes de revue, tâches de validation et alignements temporels sont créées dans les migrations `002` et `007`. L'API expose désormais la lecture et le remplacement transactionnel des segments pour l'auteur d'un audio vérifié ; les segments sont ordonnés, sans chevauchement, bornés à la durée du fichier et liés à sa langue. L'éditeur mobile permet d'écouter l'enregistrement, de marquer les bornes temporelles et d'associer le texte prononcé. Les imports/exports versionnés et la segmentation de documents restent à implémenter.

## Application

Les migrations `001` à `011` sont appliquées sur le projet Supabase Hlang. Les tables publiques conservent RLS activé sans politique d'accès direct pour les rôles `anon` et `authenticated` : l'application mobile doit passer par l'API Go, qui utilise sa connexion serveur. Ne pas ajouter de politiques RLS larges ni exposer la clé `service_role` au client. Les règles de modération, de conservation et de suppression des médias restent à compléter.