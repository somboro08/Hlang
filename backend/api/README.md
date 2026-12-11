# Hlang API — Go

The API is an independent Go service. Flutter communicates over versioned HTTP/JSON endpoints. The API owns authorization and business rules; PostgreSQL stores linguistic metadata and workflow state. Audio binaries belong in private object storage, never in PostgreSQL.

## Implemented endpoints

- `GET /healthz`: process liveness; independent of PostgreSQL.
- `GET /readyz`: readiness; returns 503 until PostgreSQL is configured and reachable.
- `GET /v1/meta`: API identity/version and whether authentication is enabled.
- `GET /v1/languages`: active languages from PostgreSQL.
- `GET /v1/items?language_code=fr&q=eau&limit=50`: public corpus entries. `language_code` is required; `limit` is between 1 and 100.
- `GET /v1/items/{id}`: public entry with meanings, accepted translations and examples.
- `GET /v1/me`: authenticated Hlang profile. Available only when OIDC and PostgreSQL are configured. First successful authentication creates the internal account and profile transactionally.

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `8080` | HTTP listening port |
| `APP_ENV` | `development` | Environment label |
| `DATABASE_URL` | unset | PostgreSQL connection URL |
| `OIDC_ISSUER` | unset | Exact HTTPS issuer URL from the identity provider |
| `OIDC_AUDIENCE` | unset | Audience/client identifier expected by the API |

OIDC variables must be configured together. If configured, the API discovers provider metadata at startup and fails closed if discovery fails. OIDC also requires `DATABASE_URL`. The verifier checks signature, issuer, audience and token validity using provider JWKS. The API resolves identity using the stable `iss + sub` pair; e-mail is not an account key.

The mobile app must use Authorization Code + PKCE with the system browser. Never embed a client secret in Flutter. Store tokens only in Android Keystore/iOS Keychain; never put them in Continuum drafts, logs or ordinary preferences.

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

Apply migrations explicitly and in order through a reviewed deployment process. The API never auto-runs migrations at startup. No remote database has been migrated by this implementation.

## Security invariants

- The client cannot choose its internal user UUID, issuer, subject or role.
- Only verified bearer tokens can reach `/v1/me`.
- Missing, malformed, expired, wrong-issuer and wrong-audience tokens are rejected.
- Suspended/deleted accounts cannot load a profile.
- Email is optional and never used as the stable identity key.
- Authorization headers and tokens are not written to request logs.
- Public corpus read routes remain available without authentication.

## Remaining before production

The OIDC provider and its mobile redirect configuration must be selected and configured. Flutter's native Android/iOS project scaffolding and Authorization Code + PKCE browser flow must then be wired to the provider. Profile editing, rate limiting, refresh-token rotation/revocation, account deletion, RLS/policies, object storage, write endpoints, monitoring and production migration execution remain separate tasks.

The current service is a tested foundation, not a complete production deployment.
