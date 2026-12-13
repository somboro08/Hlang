# 07 — Architecture et données

## 1. Vue d'ensemble

Architecture de référence :

    Flutter Android/iOS
      ├── Supabase Auth : identité et sessions
      └── API HTTP Go : règles métier et autorisation
            ├── PostgreSQL : corpus, métadonnées, comptes et workflows
            └── Supabase Storage privé : audio et images

Flutter n'accède pas directement aux tables métier via la Data API Supabase. L'API Go est l'autorité métier. Supabase Auth fournit l'identité. La clé service-role est exclusivement serveur.

## 2. Organisation du dépôt

- apps/mobile/ : application Flutter.
- backend/api/ : service HTTP Go et modules métier.
- backend/database/migrations/ : migrations SQL versionnées.
- docs/ : documentation et procédures.
- .github/workflows/ : CI Flutter et Go.
- api/ et database/ : éléments historiques ; vérifier leur usage avant suppression ou fusion.

## 3. Responsabilités API

L'API authentifie les requêtes, applique les règles métier, vérifie la propriété des ressources, valide les entrées et fichiers, gère transactions/idempotence, interagit avec PostgreSQL et Storage et expose des contrats JSON versionnés.

Endpoints connus dans le README backend, à revérifier dans le routeur courant :
- santé et disponibilité : GET /healthz, GET /readyz, GET /v1/meta ;
- langues et catégories : GET /v1/languages, GET /v1/categories ;
- corpus : GET /v1/items/page, GET /v1/items/{id} ;
- compte : GET /v1/me ;
- consentements : GET /v1/me/consents et PUT /v1/me/consents/{purpose} ;
- audio : création upload, finalisation, playback et segments ;
- revue : file, playback et votes ;
- traduction : POST /v1/translations ;
- apprentissage : unités et référence orthographique ;
- éditorial : création, modification, soumission et décision ;
- confidentialité : export JSON, archive médias et suppression.

Les handlers et tests sont la source de vérité. Ne pas inventer une route à partir de ce résumé.

## 4. PostgreSQL et migrations

Les migrations sont versionnées dans backend/database/migrations/. Elles couvrent progressivement noyau linguistique, revue/alignement audio, catalogue de langues, identité/profils, RLS, unicité locuteur, pipeline upload, idempotence, états de revue, portail pédagogique, historique de revue, confidentialité/médias, consentements, états upload, modération, relations proposées, suppression sécurisée et index.

La migration la plus récente observée au HEAD de référence est 022_index_foreign_key_lookups.sql. Vérifier l'historique distant avant toute conclusion sur son application. L'API ne doit pas lancer les migrations au démarrage. Toute migration doit être relue et appliquée explicitement au bon environnement.

## 5. Auth et autorisation

Supabase Auth fournit les jetons. Go vérifie signature via JWKS public, issuer, audience, expiration, not-before et claims requis. L'identité interne repose sur issuer + subject, jamais sur l'e-mail.

Les rôles éditoriaux connus sont language_author, language_reviewer et language_admin, portés par les claims signés app_metadata. Ne jamais accepter un rôle envoyé par Flutter ou utiliser user_metadata modifiable pour autoriser une action.

## 6. Stockage

Les fichiers binaires restent dans un stockage objet privé. PostgreSQL conserve les métadonnées. L'API émet des accès signés limités. Les buckets, tailles et MIME doivent correspondre à la configuration réelle.

La documentation historique contenait des noms de bucket contradictoires. La référence la plus récente décrit hlang-audio privé, audio/wav, limite 12 MiB. Vérifier la configuration Supabase réelle avant de modifier ou créer un bucket.

## 7. Variables

Mobile :
- HLANG_API_BASE_URL
- HLANG_SUPABASE_URL
- HLANG_SUPABASE_PUBLISHABLE_KEY

Backend, selon modules :
- PORT
- APP_ENV
- DATABASE_URL
- OIDC_ISSUER
- OIDC_AUDIENCE
- SUPABASE_URL
- SUPABASE_SERVICE_ROLE_KEY
- noms des buckets

La publishable key peut être fournie au client. La service-role/secret ne doit jamais être dans Flutter, Git ou les logs. DATABASE_URL est une URL PostgreSQL, pas l'URL HTTPS du projet Supabase.

## 8. Déploiement

Le backend est prévu pour Render avec root directory backend/api/. Les endpoints health/readiness doivent être configurés. Un nom d'URL dans un README ne prouve pas que le service est actuellement déployé ou opérationnel. Vérifier variables, build, logs, base, OIDC et Storage.

## 9. Règles d'évolution

Chaque changement de schéma requiert une migration versionnée, tests Go/Flutter pertinents, contrat API explicite, gestion de compatibilité mobile/backend, logs non sensibles et mise à jour documentaire.
