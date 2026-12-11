# Hlang API — Go

The API is an independent Go service. Flutter communicates with it over versioned HTTP/JSON endpoints; the API owns authorization and business rules. PostgreSQL stores linguistic metadata and workflow state. Audio binaries belong in private object storage, never in PostgreSQL.

## Current foundation

- Go HTTP server with bounded timeouts and graceful shutdown.
- `GET /healthz`: process liveness; does not depend on PostgreSQL.
- `GET /readyz`: readiness; returns 503 until PostgreSQL is configured and reachable.
- `GET /v1/meta`: API identity/version endpoint.
- `GET /v1/languages`: active languages from PostgreSQL.
- `GET /v1/items?language_code=fr&q=eau&limit=50`: public corpus entries, optionally filtered by text, description or category. `language_code` is required; `limit` is between 1 and 100.
- `GET /v1/items/{id}`: one public entry with its meanings, accepted translations and examples. Unaccepted translation proposals are never exposed by this public route.
- Structured JSON request logs and baseline security headers.
- Optional PostgreSQL connection via `DATABASE_URL`; startup fails if a supplied URL cannot connect.

## Configuration

| Variable | Default | Description |
| --- | --- | --- |
| `PORT` | `8080` | HTTP listening port |
| `APP_ENV` | `development` | Environment label |
| `DATABASE_URL` | unset | PostgreSQL connection URL |

Run locally:

```sh
cd backend/api
go mod tidy
go test ./...
go run ./cmd/api
```

## Target module boundaries

- `identity`: authentication principal, profiles and authorization policies.
- `languages`: language workspaces, dialects, orthographies and categories.
- `corpus`: items, senses, translations, examples, relations and variants.
- `contributions`: contribution lifecycle, consent and provenance.
- `review`: task assignment, anti-self-review and transactional quorum decisions.
- `media`: signed upload/download workflows and object metadata.
- `alignment`: audio segments and temporal validation.
- `exports`: consent-filtered, reproducible corpus snapshots.

These are logical modules in one deployable service initially, not separate microservices.

## Persistence and security decisions

- PostgreSQL is the source of truth. The SQL migrations in `../database/migrations` remain the schema contract.
- Use parameterized SQL and explicit transactions for multi-step workflows.
- Derive reviewer/contributor identity from verified authentication context, never request payload fields.
- Enforce no-self-review and unique votes in both service logic and database constraints.
- Never expose object-storage keys as public URLs. Issue short-lived signed URLs after authorization.
- Consent must be checked for each purpose at the time an export is generated; withdrawal must affect future exports.
- Apply migrations explicitly through a reviewed deployment process. The API does not auto-run migrations at startup.

## Not implemented yet

Authentication/JWT verification, write endpoints, migration runner, RLS/policies, object-storage integration, upload validation, background jobs, rate limits and production observability. The initial language catalog migration `003_initial_language_catalog.sql` must be applied after migrations 001 and 002. The current service is a runnable foundation, not a production-ready API.
