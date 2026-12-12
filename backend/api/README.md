# Hlang API — Go

The API is an independent Go service. Flutter communicates over versioned HTTP/JSON endpoints. The API owns authorization and business rules; PostgreSQL stores linguistic metadata and workflow state. Audio binaries belong in private object storage, never in PostgreSQL.

## Implemented endpoints

- `GET /healthz`: process liveness; independent of PostgreSQL.
- `GET /readyz`: readiness; returns 503 until PostgreSQL is configured and reachable.
- `GET /v1/meta`: API identity/version and whether authentication is enabled.
- `GET /v1/languages`: active languages from PostgreSQL.
- `GET /v1/categories?language_code=bba`: active categories applicable to the requested language, including global categories.
- `GET /v1/learning/units?language_code=bba&type=grammar&level=beginner`: list published learning units for a language, optionally filtered by type (`alphabet`, `orthography`, `grammar`, `vocabulary`, `exercise`) and level (`beginner`, `intermediate`, `advanced`).
- `GET /v1/learning/units/{slug}?language_code=bba`: return one published, versioned learning unit and its structured sections.
- `GET /v1/learning/reference?language_code=bba`: return the published orthography, graphemes and spelling rules. Draft and under-review content is never exposed.

- `GET /v1/items?language_code=fr&q=eau&limit=50`: legacy bounded public corpus list. `language_code` is required; `limit` is between 1 and 100.
- `GET /v1/items/page?language_code=bba&q=eau&category_id=<uuid>&type=proverb&limit=30&cursor=<opaque>`: public corpus search with server-side text, category and item-type filters. Uses stable keyset pagination (`created_at`, `id`) and returns `items`, `has_more` and an opaque `next_cursor`. Omit unused filters; page size is 1–100. Invalid cursors and category IDs are rejected.
- `GET /v1/items/{id}`: public entry with meanings, accepted translations and examples.
- `GET /v1/me`: authenticated Hlang profile. Available only when Supabase Auth and PostgreSQL are configured. First successful authentication creates the internal account and profile transactionally.
- `GET /v1/me/consents`: authenticated user's latest speaker-consent state for each purpose.
- `PUT /v1/me/consents/{purpose}`: append a versioned consent decision. Supported purposes: `community_playback`, `research`, `model_training`, `public_distribution`. Body: `{"status":"granted|withdrawn","consent_text_version":"v1"}`. Consent changes are append-only; withdrawal does not erase the original grant record.
- `GET /v1/reviews?limit=30`: authenticated review queue; the contributor's own tasks are excluded.
- `GET /v1/reviews/{id}/audio`: issue a five-minute signed playback URL only to an eligible non-author reviewer and only while the speaker's latest `community_playback` consent is granted. The URL is a bearer capability; do not log or persist it.
- `POST /v1/reviews/{id}/votes`: submit one `approve`, `reject` or `needs_revision` vote. A reviewer cannot vote on their own work, and the database also enforces this invariant. Duplicate votes are rejected. When the configured approval/rejection threshold is reached, the task and target contribution are updated transactionally.
- `POST /v1/me/audio/uploads`: create an idempotent audio contribution record and issue a short-lived, object-specific Supabase Storage upload URL. The request includes a client-generated UUID, target language, text prompt, WAV metadata and SHA-256.
- `POST /v1/me/audio/uploads/{uploadID}/complete`: verify that the private Storage object exists, then atomically move the contribution to `under_review`, create its community review task and write an audit event.
- `GET /v1/me/audio/{audioID}/playback`: issue a five-minute signed playback URL only to the owner of an eligible recording.
- `GET /v1/me/audio/{audioID}/segments`: list the owner's existing temporal text alignment.
- `PUT /v1/me/audio/{audioID}/segments`: atomically replace the owner's alignment after validating ordered indices, non-overlapping time ranges, audio duration, language and optional corpus-item references.
- `POST /v1/translations`: submit a translation for a public corpus item. The API validates the item, active target language, optional dialect and orthography, then creates the submitted translation, a two-vote review task and an audit event in one transaction. Body fields: `item_id`, `language_code`, `text`, optional `dialect_id`, `orthography_id`, `confidence_note`.
- `GET /v1/editorial/units`: list the authenticated author's own drafts, or the reviewer's pending queue (excluding their own submissions).
- `POST /v1/editorial/units`: create a learning-unit draft. Requires the `language_author` or `language_admin` role.
- `PUT /v1/editorial/units/{id}`: update an author's own draft only; submitted or published units cannot be edited in place.
- `POST /v1/editorial/units/{id}/submit`: submit an owned draft for review.
- `POST /v1/editorial/units/{id}/decision`: approve and publish, or reject back to draft. Requires `language_reviewer` or `language_admin`. Authors cannot review their own units.

## Supabase Auth configuration

Hlang uses Supabase Auth as its identity provider. The current Flutter authentication foundation uses Supabase Auth's e-mail/password endpoints, stores the access/refresh token pair in Android Keystore/iOS Keychain through `flutter_secure_storage`, and sends the Supabase **access token** to the Go API. Magic-link and social OAuth flows are not wired yet; when added, they must use Authorization Code + PKCE and registered native deep links.

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `8080` | HTTP listening port |
| `APP_ENV` | `development` | Environment label |
| `DATABASE_URL` | unset | PostgreSQL connection URL for Hlang's application data |
| `OIDC_ISSUER` | unset | Exact Supabase Auth issuer, e.g. `https://<project-ref>.supabase.co/auth/v1` |
| `OIDC_AUDIENCE` | unset | `authenticated` for non-anonymous Supabase user access tokens |
| `SUPABASE_URL` | unset | Server-only Supabase project URL used by the Go Storage adapter |\n| `SUPABASE_SERVICE_ROLE_KEY` | unset | Server-only key used to issue upload tokens and verify objects; never put it in Flutter |
| `HLANG_AUDIO_BUCKET` | `hlang-audio` | Private Storage bucket name |

OIDC variables must be configured together. Authentication also requires `DATABASE_URL`. The API obtains public signing keys from `{OIDC_ISSUER}/.well-known/jwks.json`; it does not use a service-role/secret key to verify users. Verification checks the cryptographic signature, issuer, audience, expiration and not-before claims. It additionally requires `role=authenticated` and `is_anonymous=false`. A Supabase project using only legacy symmetric HS256 signing cannot be verified through public JWKS: configure an asymmetric signing key (ES256 or RS256) in Supabase before enabling this integration.

The API resolves identity using the stable `iss + sub` pair; e-mail is not an account key. The display name is profile data only: values from `user_metadata` are never used for authorization. Editorial roles are read only from signed `app_metadata` claims (`language_author`, `language_reviewer`, `language_admin`); there is no self-service role assignment.

### Supabase dashboard setup

1. Select the dedicated Supabase project for Hlang.
2. In Authentication settings, configure the sign-in methods Hlang will offer (email/password and/or OTP; social providers can be added later).
3. Configure the app's allowed redirect URLs for the Android and iOS callback schemes once those identifiers are finalized.
4. In JWT Signing Keys, ensure an asymmetric signing key (ES256 or RS256) is active. Keep the previous key during any planned rotation until all old tokens have expired.
5. Set the Go service variables:
   - `OIDC_ISSUER=https://<project-ref>.supabase.co/auth/v1`
   - `OIDC_AUDIENCE=authenticated`
   - `DATABASE_URL` to Hlang's server-side PostgreSQL connection string. The Go API checks at startup that the connected role has `BYPASSRLS`; the current schema has no client-facing RLS policies. Use the Supabase `postgres` database role (or a deliberately provisioned equivalent) and never expose this URL or password to Flutter.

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

Apply migrations explicitly and in order through a reviewed deployment process. The API never auto-runs migrations at startup. Migrations `001`–`012` have been applied to the dedicated Hlang Supabase project. Migration `006_speaker_identity_uniqueness.sql` enforces one speaker profile per authenticated Hlang account. Migration `007_audio_upload_pipeline.sql` adds the idempotent audio-upload metadata. Migration `008_pin_trigger_search_paths.sql` hardens trigger-function search paths. Migration `005_enable_public_schema_rls.sql` enables RLS on every table in the `public` schema.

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

The Hlang Supabase project has migrations `001`–`012` applied. Native Android/iOS scaffolding, sign-in/sign-up screens, consent synchronization, audio upload preparation, private reviewer playback authorization, community-review task creation, author-managed audio/text alignment and the read-only published learning portal are implemented. The API now has role-protected draft, submission, reviewer-queue and publish/reject endpoints for learning units. Role provisioning must be performed by a trusted Supabase administrator through server-side `app_metadata`, then users must refresh their access tokens. Each editorial decision is now stored in an append-only review-history table. Rejections require actionable feedback, authors and reviewers can read the decision history, and the unit status change plus audit event are committed in one database transaction. The mobile editorial interface still needs to consume and present this history before the workflow is ready for everyday use. Before end-to-end use, verify that the existing private `hlang-audio` bucket and its 12 MiB `audio/wav` limit match the Go/Flutter validators; confirm the Go service's server-only Storage credentials on Render, the Email provider and asymmetric JWT signing key, deploy the current Go API, and run a real authenticated upload test. Magic-link/social OAuth PKCE, background upload scheduling, account deletion, rate limiting, monitoring and production release signing remain separate tasks.

The current service is a tested foundation, not a complete production deployment.

## Private audio storage and upload lifecycle

The API uses Supabase Storage's signed-upload endpoint. Flutter receives only a single-object, short-lived upload URL; the service-role key remains on the Go server. The API never proxies audio bytes through PostgreSQL and never returns a service-role credential.

Configure these Render environment variables on the Go API:
- `SUPABASE_URL=https://<project-ref>.supabase.co`
- `SUPABASE_SERVICE_ROLE_KEY=<server-only service role key>`
- `HLANG_AUDIO_BUCKET=hlang-audio`

In Supabase Storage, use the existing bucket `hlang-audio` as **private**, with a 12 MiB file-size limit and `audio/wav` as the only allowed MIME type. Do not add public read policies. The API uses the service-role key only server-side to create signed upload URLs and verify object existence. Rotate the key if it is ever exposed; never add it to GitHub Actions mobile secrets or Flutter `--dart-define` values.

Apply migration `007_audio_upload_pipeline.sql` after migrations `001`–`006`. It adds a stable upload UUID, prompt metadata and the pending-upload fields required for resumable contribution submissions. The API does not apply migrations automatically.

The client stores the local WAV file in app-private storage and checkpoints the upload UUID and stage in Continuum. If the network drops during transfer or the app is restarted after Storage accepted the bytes, the same upload UUID is reused. The API detects an existing object and validates the WAV header, PCM format, duration, size and SHA-256 before completing the contribution. Successful completion creates a two-vote community review task; the database trigger prevents the contributor from reviewing their own recording.

Consent changes are synchronized immediately through the existing versioned consent endpoints. If offline, an ordered queue is persisted in the Continuum contribution draft and retried when the contribution screen is reopened or a consent is changed. Consent records are append-only; a withdrawal creates a new state and does not erase a prior grant.

Upload signed URLs are issued by Supabase Storage. Reviewer playback URLs are issued only after the Go API checks task ownership and the speaker's latest community-playback consent; they expire after five minutes. Treat every signed URL as a bearer capability: do not log it, persist it in Continuum, or expose it in analytics. The mobile app keeps only the upload UUID and state checkpoint.
