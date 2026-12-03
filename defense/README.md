# Defense & Security Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native Defense & Security application modelled on SAP S/4HANA Defense & Security concepts. You can use it to plan and run operations and exercises from the domestic base, relocate contingents, track readiness, and start follow-up processes such as maintenance, purchasing and budgeting. It keeps working even when connectivity is limited.

| Part | Technology | Folder |
|------|------------|--------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 (i18n), hexagonal / clean architecture | [`backend/`](backend/) |
| Frontend | SAP Fiori 3 on OpenUI5 1.120 LTS (theme SAP Quartz) | [`frontend/`](frontend/) |
| Entry point on SAP BTP | SAP approuter with XSUAA | [`approuter/`](approuter/) |
| Deployment | Multi-target application | [`mta.yaml`](mta.yaml) |

Related documents: [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NATO Architecture Framework v4 views).

---

## Features

| Area | What you get |
|------|--------------|
| **Business objects** | Mission plans, exercises, contingents, readiness profiles, redeployment orders, maintenance tasks, budget triggers, offline sync records |
| **Fiori 3 UI** | Shell bar with alerts, a launchpad with KPI tiles, list reports (search, status filter, sorting, CSV export), object pages (display / edit / create, field-level validation messages), value help for references, responsive phone layout |
| **Business rules** | Mission lifecycle state machine; terminal states cannot be reopened; approval statuses need the *Approve* scope (separation of duties); referential integrity between objects of the same tenant; readiness level derived from the weakest dimension; client-supplied keys for offline capture |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs. XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and can be revoked on logout. A deactivated or locked user loses access immediately |
| **Identity and access management** | Users, roles (Viewer, Planner, Approver, Administrator) and scopes; PBKDF2-SHA256 password hashing; password policy; lockout after failed sign-ins; unlock and reset; a security audit log; guards against self-lockout and against removing the last administrator |
| **Help** | Bilingual in-app help with 18 topics. Every page has a context help button that opens its own topic. OpenAPI 3 reference |
| **i18n** | English and German throughout: UI texts, number and date formats, help, and backend error messages (chosen by `Accept-Language`) |
| **Storage** | `memory`, `file`, `postgres` or `mongodb`, all behind one storage port. Database stores add a write-through cache |
| **Operations** | Health and metrics endpoints, a CLI (`--check-config`, `--hash-password`), configuration precedence ending in `VCAP_SERVICES` |

---

## Quick start (local)

Prerequisites: `dmd` or `ldc2`, `dub`. Optional: `psql`, `mongosh` and Node.js 20+ (needed only for the approuter and UI5 tooling).

```bash
cd backend
DEFENSE_ADMIN_PASSWORD='Admin12345x' DEFENSE_DEMO_PASSWORD='Demo12345xy' dub run
```

Open <http://localhost:8130>. The backend also serves the Fiori app from `../frontend`.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `DEFENSE_ADMIN_PASSWORD` | Administrator |
| `planner`, `approver`, `viewer` | value of `DEFENSE_DEMO_PASSWORD` | Planner, Approver, Viewer |

- If you leave out `DEFENSE_ADMIN_PASSWORD`, the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `DEFENSE_DEMO_PASSWORD` is set.
- Demo business data is loaded from `backend/data/seed/demo.json` into empty stores. Set `DEFENSE_SEED_DEMO=false` to switch this off.

### Web UI (tabler.io, server-rendered)

Besides the Fiori app, the backend serves a server-rendered web UI at <http://localhost:8130/ui/> (vibe.d Diet templates in `backend/views/`, tabler.io + htmx, code in `presentation/web/`). It calls the same use cases as the REST API; the JWT stays in a server-side session (HttpOnly cookie, CSRF token on every form).

- **English and German**: language switch in the top bar, on the sign-in page and in the side panel; remembered in the `ui.lang` cookie. Without a choice the browser language applies.
- **Collapsible left navigation** (full width ↔ icon rail) and **collapsible right side panel** (help for the current page, alerts, session data). Their states are kept in the `ui.left` / `ui.right` cookies, so the server renders them without flicker. Below 1200 px the side panel opens as an overlay.
- **Help** at `/ui/help`, with topics for every business area and a topic filter; the `?` button opens the topic of the current page.
- **Change password** at `/ui/password` (user menu → *Change password*), with the configured password policy. Hidden in XSUAA mode.
- Overview, list reports (search, status filter, sorting, paging via htmx) and object pages for all business entities; read-only for users without the *Edit* scope.

### Frontend only (UI5 tooling)

```bash
cd frontend && npm install
npm start          # http://localhost:8080, proxies /api to http://localhost:8130
npm run start:mock # no backend: in-browser mock with data from localService/
npm test           # QUnit tests
```

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/source/uim/platform/defense/
├── domain/             entities (with field annotations), types, enumerations, services, exceptions
├── ports/              repositories, storages, services (token, hasher, audit, clock), usecases, messaging, gateways
├── application/        usecases (generic CRUD, authentication, IAM, overview), services, dtos (JSON codec, metadata)
├── persistence/        storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
├── infrastructure/     configuration (config, i18n, clock, seed), security (JWT, PBKDF2, audit),
│                       logging, monitoring, clients (downstream), workers (event bus, housekeeping), container
└── presentation/       http (pipeline, controllers, OpenAPI, router), cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("missions")`, `@Range` and `@Code(3)`. Compile-time reflection derives the following from them:
  - validation
  - the JSON codec (HTTP and persistence)
  - `/api/v1/defense/$metadata`
  - the OpenAPI document
  - the Fiori list columns and forms

  Adding a field is a one-line change.
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all eight entity sets. They enforce authorization, tenant isolation, validation, references and lifecycle rules in a single place.
- **Storage is a document port** (`IDocumentStore`). Repositories map entities to JSON documents, so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys.** The HTTP pipeline maps them to status codes and returns localized messages with field details in an OData-like error body.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `DEFENSE_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-defense-platform-service --check-config`; secrets are masked.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `DEFENSE_HOST` / `DEFENSE_PORT` (`PORT` on CF) | `0.0.0.0` / `8130` | Bind address and port (legacy `defense_HOST` and `defense_PORT` still work) |
| `DEFENSE_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `DEFENSE_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `DEFENSE_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `DEFENSE_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `DEFENSE_STORAGE_PATH` | `data/store` | Directory of the file store |
| `DEFENSE_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `DEFENSE_MONGO_URL` (`MONGODB_URI`) / `DEFENSE_MONGO_DB` | `mongodb://localhost:27017` / `defense` | MongoDB connection and database |
| `DEFENSE_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `DEFENSE_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `DEFENSE_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production, otherwise tokens become invalid after a restart |
| `DEFENSE_JWT_ISSUER` | `uim-defense` | `iss` / `aud` of local tokens |
| `DEFENSE_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `DEFENSE_PASSWORD_ITERATIONS` | `100000` | PBKDF2 iterations for new hashes |
| `DEFENSE_ADMIN_USER` / `DEFENSE_ADMIN_PASSWORD` | `admin` / generated | Bootstrap administrator, created when there are no users yet |
| `DEFENSE_DEMO_PASSWORD` | – | Creates the demo users `planner`, `approver` and `viewer` |
| `DEFENSE_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single-node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite (temp file, then rename) |
| `postgres` | Production with SQL | One JSONB table `defense_documents (collection, id, tenant_id, doc)`, created automatically. Uses `psql`; credentials are passed as libpq environment variables, never on the command line |
| `mongodb` | Production with documents | One collection per entity, `_id` = business key, indexes on `tenantId` and unique `username`. Uses `mongosh` with a private temporary script, so the URL never appears on the command line |

The database stores read each collection once and then serve reads from the cache. Keep `storage.cache=true` for a single instance and set it to `false` when you scale out. If the store is unreachable, `GET /api/v1/health` returns `503`.

---

## Security, sign-in and identity management

- **Local mode:**
  - `POST /api/v1/auth/login` returns an HS256 JWT with the claims `sub`, `user_name`, `zid` (tenant), `roles`, `scope`, `jti`, `exp`, `iss` and `aud`.
  - The frontend keeps the token in `sessionStorage` and refreshes it two minutes before it expires.
  - Logout revokes the token's `jti`.
  - Every request also checks that the user still exists and is active and not locked.
- **XSUAA mode (SAP BTP):**
  - The approuter signs the user in and forwards the JWT.
  - The backend verifies the RS256 signature with the XSUAA `verificationkey` through OpenSSL and maps the scopes `<xsappname>.Display|Edit|Approve|Admin`.
  - Local sign-in and user administration are switched off; role collections are assigned in the BTP cockpit.
- **Hardening:**
  - The expected algorithm is fixed, so `alg: none` and algorithm confusion are rejected.
  - Malformed base64 is validated before decoding.
  - Signatures are compared in constant time.
  - Unknown users take the same time to reject as wrong passwords, so the response time reveals nothing.
  - Accounts lock after 5 failed attempts for 15 minutes.
  - Security headers (`nosniff`, `SAMEORIGIN`, CSP on the API, `no-store`) are set; request bodies are limited to 1 MiB.
  - CSRF tokens are used behind the approuter.

| Role | Scopes |
|------|--------|
| Viewer | Display |
| Planner | Display, Edit |
| Approver | Display, Approve |
| Administrator | Display, Edit, Approve, Admin |

---

## REST API

The OpenAPI 3 description is at `/api/v1/openapi.json`. Send `Authorization: Bearer <token>` with every call, and `Accept-Language: de` to get German messages.

| Method | Path | Scope |
|--------|------|-------|
| GET | `/api/v1/health`, `/health` | public |
| GET | `/api/v1/auth/config` | public |
| POST | `/api/v1/auth/login` | public |
| POST | `/api/v1/auth/refresh`, `/api/v1/auth/logout`, `/api/v1/auth/password` | authenticated |
| GET | `/api/v1/auth/me` | authenticated |
| GET | `/api/v1/defense/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/defense/overview` | Display |
| GET | `/api/v1/defense/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET | `/api/v1/defense/{set}/{id}` | Display |
| POST | `/api/v1/defense/{set}` | Edit |
| PUT / PATCH | `/api/v1/defense/{set}/{id}` | Edit (Approve for approval statuses) |
| DELETE | `/api/v1/defense/{set}/{id}` | Edit |
| GET / POST | `/api/v1/iam/users` | Admin |
| GET / PUT / DELETE | `/api/v1/iam/users/{id}` | Admin |
| GET | `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |

`{set}` is one of `missions`, `exercises`, `contingents`, `readiness`, `redeployment-orders`, `maintenance-tasks`, `budget-triggers` or `offline-sync-records`.

Errors use one shape:

```json
{ "error": { "code": "validation", "status": 400, "messageKey": "error.validation",
             "message": "Die Daten sind ungültig. Bitte prüfen Sie die markierten Felder.",
             "details": [ { "field": "name", "messageKey": "validation.required", "message": "Geben Sie einen Wert ein." } ] } }
```

---

## Internationalization

| Layer | Files |
|-------|-------|
| Frontend texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_de.properties` (non-ASCII is `\u`-escaped) |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_de.properties`, embedded at compile time and parsed with `uim-framework:i18n` |
| Web UI texts and help | `backend/data/i18n/ui.properties`, `ui_de.properties` (entity, field and enum texts mirror `frontend/i18n`; keep both in sync), merged into the backend catalogs |

Users choose the language and theme (SAP Quartz Light or Dark, High Contrast Black or White) under **Settings** in the user menu. The language is also sent to the backend as `Accept-Language`.

---

## Testing

```bash
cd backend
dub test --config=defaultTest          # unit and use-case tests (22 modules)
./build/uim-defense-platform-service & # then:
BASE=http://localhost:8130 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 25 HTTP checks
```

The unit tests cover:

- validation, lifecycle and approval rules, readiness derivation
- the JSON codec and metadata
- the memory, file and cache stores, PostgreSQL URL parsing and quoting
- JWT (HS256 vectors, `alg:none`, malformed tokens, expiry), PBKDF2 (RFC vectors)
- configuration precedence, i18n
- use cases: authorization, tenant isolation, references, lockout, IAM guards, password change

Frontend QUnit tests are in `frontend/test/unit/`.

---

## Deployment on SAP BTP (Cloud Foundry)

```bash
mbt build          # builds the backend (ldc2, release) and copies the Fiori app into approuter/resources
cf deploy mta_archives/uim-defense_1.0.0.mtar
```

- The backend runs with the binary buildpack. Build it on a system compatible with `cflinuxfs4` (Ubuntu 22.04, OpenSSL 3).
- The bound services `xsuaa` and `postgresql-db` (or a MongoDB service) are picked up from `VCAP_SERVICES`.
- Assign the role collections `Defense_Viewer`, `Defense_Planner`, `Defense_Approver` and `Defense_Administrator` in the BTP cockpit.
- To run the approuter locally:
  1. Fill `approuter/default-env.json` with the values from a service key. The file is git-ignored.
  2. Run `npm install && npm run start:local` in `approuter/`.
  3. Open <http://localhost:5000>.

---

## Reference

Based on the SAP Help Portal description of SAP S/4HANA Defense & Security. This is an independent implementation and is not affiliated with SAP.
