# Hlang API — Go

The API is an independent Go service. Flutter communicates over versioned HTTP/JSON endpoints. The API owns authorization and business rules; PostgreSQL stores linguistic metadata and workflow state. Audio binaries belong in private object storage, never in PostgreSQL.

## Implemented endpoints

- `GET /healthz`: process liveness; independent of PostgreSQL.
- `GET /readyz`: readiness; returns 503 until PostgreSQL is configured and reachable.
- `GET /v1/meta`: API identity/version and whether authentication is enabled.
- `GET /v1/languages`: active languages from PostgreSQL.
- `GET /v1/items?language_code=fr&q=eau&limit=50`: public corpus entries. `language_code` is required; `limit` is between 1 and 100.
- `GET /v1/items/{id}`: public entry with meanings, accepted translations and examples.
- `GET /v1/me`: authenticated Hlang profile. Available only when Supabase Auth and PostgreSQL are configured. First successful authentication creates the internal account and profile transactionally.
- `GET /v1/me/consents`: authenticated user's latest speaker-consent state for each purpose.
- `PUT /v1/me/consents/{purpose}`: append a versioned consent decision. Supported purposes: `community_playback`, `research`, `model_training`, `public_distribution`. Body: `{"status":"granted|withdrawn","consent_text_version":"v1"}`. Consent changes are append-only; withdrawal does not erase the original grant record.
- `GET /v1/reviews?limit=30`: authenticated review queue; the contributor's own tasks are excluded.
- `POST /v1/reviews/{id}/votes`: submit one `approve`, `reject` or `needs_revision` vote. A reviewer cannot vote on their own work, and the database also enforces this invariant. Duplicate votes are rejected. When the configured approval/rejection threshold is reached, the task and target contribution are updated transactionally.
- `POST /v1/translations`: submit a translation for a public corpus item. The API validates the item, active target language, optional dialect and orthography, then creates the submitted translation, a two-vote review task and an audit event in one transaction. Body fields: `item_id`, `language_code`, `text`, optional `dialect_id`, `orthography_id`, `confidence_note`.
- `POST /v1/audio`: authenticated multipart upload. Include exactly one `item_id` or `translation_id` field and a `file` WAV part. The API revalidates canonical PCM WAV (mono, 16 kHz, 16-bit, 0.5–120 s, <=12 MiB), computes SHA-256 server-side, requires the speaker's latest `community_playback` consent to be granted, uploads to the private Supabase bucket, then transactionally creates the audio contribution, two-vote review task and audit event. If the database transaction fails, the uploaded object is deleted as compensation. The object key is never returned to the client.
- `GET /v1/audio/{id}/playback`: authenticated short-lived signed playback URL (5 minutes). The owner can access their own recording; other users must be eligible to review an open task and the speaker's latest community-playback consent must still be granted. Responses are marked `Cache-Control: no-store`.

## Supabase Auth configuration

Hlang uses Supabase Auth as its identity provider. The current Flutter authentication foundation uses Supabase Auth's e-mail/password endpoints, stores the access/refresh token pair in Android Keystore/iOS Keychain through `flutter_secure_storage`, and sends the Supabase **access token** to the Go API. Magic-link and social OAuth flows are not wired yet; when added, they must use Authorization Code + PKCE and registered native deep links.

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `8080` | HTTP listening port |
| `APP_ENV` | `development` | Environment label |
| `DATABASE_URL` | unset | PostgreSQL connection URL for Hlang's application data |
| `OIDC_ISSUER` | unset | Exact Supabase Auth issuer, e.g. `https://<project-ref>.supabase.co/auth/v1` |
| `OIDC_AUDIENCE` | unset | `authenticated` for non-anonymous Supabase user access tokens |
| `SUPABASE_URL` | unset | Supabase project URL; required to enable audio uploads |
| `SUPABASE_SECRET_KEY` | unset | Server-only Supabase secret/service key used by the Go API for Storage REST calls; never expose to Flutter or logs |
| `SUPABASE_AUDIO_BUCKET` | unset | Private Storage bucket name; Hlang uses `hlang-audio` |

OIDC variables must be configured together. Authentication also requires `DATABASE_URL`. The API obtains public signing keys from `{OIDC_ISSUER}/.well-known/jwks.json`; it does not use a service-role/secret key to verify users. Verification checks the cryptographic signature, issuer, audience, expiration and not-before claims. It additionally requires `role=authenticated` and `is_anonymous=false`. A Supabase project using only legacy symmetric HS256 signing cannot be verified through public JWKS: configure an asymmetric signing key (ES256 or RS256) in Supabase before enabling this integration.

The API resolves identity using the stable `iss + sub` pair; e-mail is not an account key. The display name is profile data only: values from `user_metadata` are never used for authorization.

### Supabase dashboard setup

1. Select the dedicated Supabase project for Hlang.
2. In Authentication settings, configure the sign-in methods Hlang will offer (email/password and/or OTP; social providers can be added later).
3. Configure the app's allowed redirect URLs for the Android and iOS callback schemes once those identifiers are finalized.
4. In JWT Signing Keys, ensure an asymmetric signing key (ES256 or RS256) is active. Keep the previous key during any planned rotation until all old tokens have expired.
5. Set the Go service variables:
   - `OIDC_ISSUER=https://<project-ref>.supabase.co/auth/v1`
   - `OIDC_AUDIENCE=authenticated`
   - `DATABASE_URL` to Hlang's server-side PostgreSQL connection string. The Go API checks at startup that the connected role has `BYPASSRLS`; the current schema has no client-facing RLS policies. Use the Supabase `postgres` database role (or a deliberately provisioned equivalent) and never expose this URL or password to Flutter.
   - `SUPABASE_URL=https://<project-ref>.supabase.co`, `SUPABASE_SECRET_KEY` from the Supabase project API keys page, and `SUPABASE_AUDIO_BUCKET=hlang-audio`. The bucket must be private; the API sends the secret key only to the Supabase Storage API. Create the bucket with a 12 MiB object limit and `audio/wav` as the allowed MIME type.

Use the Supabase **publishable** key in the Flutter client. Never ship a Supabase secret/service-role key in the app. The publishable key identifies the project; it is not a user credential. The user's access token is sent as the Bearer token. Keep the Supabase database service-role/secret key out of the mobile app and out of logs.

For the current e-mail/password flow, keep the publishable key as a build-time public configuration value and store tokens only in Android Keystore/iOS Keychain through `AuthTokenStore`; never put them in Continuum drafts, logs or ordinary preferences. Future magic-link/social OAuth flows must use Authorization Code + PKCE with the system browser and registered native deep links.

Run locally:

```sh
cd backend/api
go mod tidy
go test -race ./...
go vet ./...
go run ./cmd/api
```

## Identity data model

Migration `004_user_identity_profiles.sql` adds:

- `user_accounts`: internal Hlang account and status.
- `user_identities`: unique external `issuer + subject` mapping.
- `user_profiles`: public profile fields, separate from authentication.

Apply migrations explicitly and in order through a reviewed deployment process. The API never auto-runs migrations at startup. Migrations `001`–`005` have been applied to the dedicated Hlang Supabase project. Migration `006_speaker_identity_uniqueness.sql` adds a database-level partial unique index ensuring one speaker profile per authenticated Hlang account. The API also serializes profile creation with account-scoped PostgreSQL advisory locks, so consent and audio submission do not depend on that migration being applied first; apply it through the reviewed migration process to enforce the invariant for any other database writer. Migration `007_private_audio_storage_bucket.sql` idempotently provisions the private `hlang-audio` bucket; that bucket is already created and verified in the current project. Migration `005_enable_public_schema_rls.sql` enables RLS on every table in the `public` schema.

## Security invariants

- The client cannot choose its internal user UUID, issuer, subject or role.
- Only verified non-anonymous Supabase access tokens can reach `/v1/me`.
- Missing, malformed, expired, wrong-issuer, wrong-audience and invalid-signature tokens are rejected.
- Suspended/deleted accounts cannot load a profile.
- Email is optional and never used as the stable identity key.
- User-editable `user_metadata` is used only as a display-name fallback, never for authorization.
- Authorization headers and tokens are not written to request logs.
- Public corpus read routes remain available without authentication through the Go API.
- Flutter must never access application tables through the Supabase Data API. All application-data access goes through the Go API.
- RLS is enabled on every current `public` table. No `anon` or `authenticated` policies are created; the Go API uses a trusted server-side PostgreSQL connection. The Supabase `postgres` role was verified as `BYPASSRLS`; `anon` and `authenticated` do not bypass RLS. The API refuses to start if its actual `DATABASE_URL` role does not have `BYPASSRLS`.

## Remaining before production

The dedicated Hlang Supabase project and migrations `001`–`005` are configured. Flutter's native Android/iOS project scaffolding, sign-in/sign-up screens, email-provider settings and the asymmetric JWT signing-key rotation must still be completed. Magic-link/social OAuth PKCE can be added after native callback configuration. Profile editing, refresh-token lifecycle, account deletion, mobile contribution-screen wiring for choosing an existing corpus item and sending the resulting recording, additional contribution types, alignment write endpoints, rate limiting, monitoring and production deployment remain separate tasks. The Go API supports private Supabase Storage upload, consent-gated review-task creation and short-lived reviewer playback links. A Flutter authenticated upload client is also available. Translation submission and community review voting are implemented. Consent read/write endpoints require migration 006 before deployment. Community review queue and voting use the existing review tables and no new migration.

The current service is a tested foundation, not a complete production deployment.
