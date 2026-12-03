# Application Lifecycle Management (ALM) Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native application lifecycle management service modelled on the main areas of SAP Cloud ALM:

- solution governance
- project and task tracking
- test management
- release orchestration with a quality gate
- deployments, environments and operations alerts

It shows teams at any time whether a release is ready to go live and what stands in the way.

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
| **Business objects** | Solutions, projects, tasks, test plans, test cases, defects, releases, deployments, environments, alerts |
| **Fiori 3 UI** | <ul><li>Shell bar with notifications</li><li>Launchpad: attention strips, upcoming releases with their readiness, a pass-rate KPI, and tiles grouped as *Plan and Build*, *Test and Quality*, *Release and Operate*</li><li>List reports: search, status filter, sorting, CSV export, deep links such as `#/defects?status=open`</li><li>Object pages: display, edit and create, quick status actions, related objects, value help for references, field-level validation messages</li><li>Responsive phone layout</li></ul> |
| **Quality gate** | A release can only be approved when all of the following hold. The minimum pass rate is configurable. <ul><li>It has test cases.</li><li>No test case has failed.</li><li>The pass rate reaches the minimum (default 95 %).</li><li>No open high or critical defect remains.</li></ul> The object page shows the gate result and its blockers. |
| **Deployment gate** | Deployments are rejected when: <ul><li>the release is a draft, rolled back or archived;</li><li>a production target gets a release that is not approved;</li><li>the target environment is down or decommissioned.</li></ul> |
| **Business rules** | <ul><li>State machines for solution stage, release and deployment status; terminal states cannot be reopened.</li><li>Approving and rolling back releases, and reverting deployments, need the *Approve* scope (separation of duties).</li><li>Referential integrity within a tenant.</li><li>Automatic stamps: approved by, actual go-live, executed by/at, started/finished, raised/acknowledged/resolved.</li></ul> |
| **Integrations** | Domain events trigger the CI/CD pipeline when a release is approved. They raise an ITSM incident for failed deployments and new critical alerts. A successful production deployment marks its release as deployed. Events fire only on real status transitions. |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs. XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and can be revoked on logout. A deactivated or locked user loses access immediately. |
| **Identity and access management** | <ul><li>Users, roles (Viewer, Contributor, Release Manager, Administrator) and scopes</li><li>PBKDF2-SHA256 password hashing and a password policy</li><li>Lockout after failed sign-ins; unlock and reset</li><li>A security audit log</li><li>Guards against self-lockout and against removing the last administrator</li></ul> |
| **Help** | Bilingual in-app help with 21 topics. Every page has a context help button that opens its own topic. OpenAPI 3 reference. |
| **i18n** | English and German throughout: UI texts, number and date formats, help, and backend error messages (chosen by `Accept-Language`). |
| **Storage** | `memory`, `file`, `postgres` or `mongodb`, all behind one storage port. Database stores add a write-through cache. |
| **Operations** | Health and metrics endpoints, a CLI (`--check-config`, `--hash-password`), configuration precedence ending in `VCAP_SERVICES`. |

---

## Quick start (local)

Prerequisites: `dmd` or `ldc2`, and `dub`. Optional extras:

- `psql`, for PostgreSQL storage
- a reachable MongoDB, for MongoDB storage
- Node.js 20+, needed only for the approuter and the UI5 tooling

```bash
cd backend
ALM_ADMIN_PASSWORD='Admin12345x' ALM_DEMO_PASSWORD='Demo12345xy' dub run
```

Open <http://localhost:8160>. The backend also serves the Fiori app from `../frontend`.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `ALM_ADMIN_PASSWORD` | Administrator |
| `contributor`, `releasemanager`, `viewer` | value of `ALM_DEMO_PASSWORD` | Contributor, Release Manager, Viewer |

- If you leave out `ALM_ADMIN_PASSWORD`, the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `ALM_DEMO_PASSWORD` is set.
- Demo business data is loaded from `backend/data/seed/demo.json` into empty stores:
  - It holds 44 records across all ten sets.
  - Release `REL-0001` is blocked by the quality gate; `REL-0004` is approved and ready.
  - Set `ALM_SEED_DEMO=false` to switch seeding off.

### Frontend only (UI5 tooling)

```bash
cd frontend && npm install
npm start          # http://localhost:8080, proxies /api to http://localhost:8160
npm run start:mock # no backend: in-browser mock with data from localService/
npm test           # QUnit tests
```

You can also add `?mock=true` to the URL served by the backend to use the mock.

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/source/uim/platform/alm/
├── domain/             entities (with field annotations), types, enumerations,
│                       services (status policy, validator, quality gate, lifecycle stamps), exceptions
├── ports/              repositories, storages, services (token, hasher, audit, clock), usecases,
│                       messaging (domain events), gateways (integrations)
├── application/        usecases (generic CRUD, release readiness, authentication, IAM, overview),
│                       services, dtos (JSON codec, metadata)
├── persistence/        storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
├── infrastructure/     configuration (config, i18n, clock, seed), security (JWT, PBKDF2, audit),
│                       logging, monitoring, clients (integration gateway), workers (event bus, housekeeping), container
└── presentation/       http (pipeline, controllers, OpenAPI, router), cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("releases")`, `@Range` and `@Code(3)`. Compile-time reflection derives the following from them:
  - validation
  - the JSON codec (HTTP and persistence)
  - `/api/v1/alm/$metadata`
  - the OpenAPI document
  - the Fiori list columns, forms and related-object sections
  - the MongoDB indexes

  Adding a field is a one-line change.
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all ten entity sets. They enforce the following in a single place:
  - authorization and tenant isolation
  - validation and references
  - lifecycle rules and automatic stamps

  Rules that span aggregates, such as the quality gate and the deployment gate, plug in through `addRule`.
- **The quality gate is a pure domain service** (`QualityGate`). `ReleaseReadinessUseCase` collects test cases and defects and asks the gate. Three places use the same result:
  - the approval rule
  - the readiness endpoint
  - the launchpad
- **Storage is a document port** (`IDocumentStore`). Repositories map entities to JSON documents, so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys.** The HTTP pipeline maps them to status codes. It returns localized messages with field details in an OData-like error body.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `ALM_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-alm-platform-service --check-config`; secrets are masked.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `ALM_HOST` / `ALM_PORT` (`PORT` on CF) | `0.0.0.0` / `8160` | Bind address and port |
| `ALM_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `ALM_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `ALM_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `ALM_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `ALM_STORAGE_PATH` | `data/store` | Directory of the file store |
| `ALM_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `ALM_MONGO_URL` (`MONGODB_URI`) / `ALM_MONGO_DB` | `mongodb://localhost:27017` / `alm` | MongoDB connection and database |
| `ALM_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `ALM_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `ALM_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production, otherwise tokens become invalid after a restart |
| `ALM_JWT_ISSUER` | `uim-alm` | `iss` / `aud` of local tokens |
| `ALM_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `ALM_PASSWORD_ITERATIONS` | `100000` | PBKDF2 iterations for new hashes |
| `ALM_ADMIN_USER` / `ALM_ADMIN_PASSWORD` | `admin` / generated | Bootstrap administrator, created when there are no users yet |
| `ALM_DEMO_PASSWORD` | – | Creates the demo users `contributor`, `releasemanager` and `viewer` |
| `ALM_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |
| `ALM_MIN_PASS_RATE` | `95` | Minimum test pass rate (percent) of the release quality gate (`quality.minPassRate`) |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single-node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite (temp file, then rename) |
| `postgres` | Production with SQL | One JSONB table `alm_documents (collection, id, tenant_id, doc)`, created automatically. Uses `psql`; credentials are passed as libpq environment variables, never on the command line |
| `mongodb` | Production with documents | Native vibe.d MongoDB driver over a connection pool. One collection per entity, `_id` = business key. Indexes on `tenantId` are derived from the entity list; `username` has a unique index |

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

| Role | Scopes | Typical user |
|------|--------|--------------|
| Viewer | Display | Stakeholders, auditors |
| Contributor | Display, Edit | Developers, testers, operators |
| Release Manager | Display, Edit, Approve | Release and change managers |
| Administrator | Display, Edit, Approve, Admin | Platform administrators |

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
| GET | `/api/v1/alm/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/alm/overview` (alias `/api/v1/alm/summary`) | Display |
| GET | `/api/v1/alm/releases/{id}/readiness` | Display |
| GET | `/api/v1/alm/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET | `/api/v1/alm/{set}/{id}` | Display |
| POST | `/api/v1/alm/{set}` | Edit |
| PUT / PATCH | `/api/v1/alm/{set}/{id}` | Edit (Approve to approve or roll back a release, or to revert a deployment) |
| DELETE | `/api/v1/alm/{set}/{id}` | Edit |
| GET / POST | `/api/v1/iam/users` | Admin |
| GET / PUT / DELETE | `/api/v1/iam/users/{id}` | Admin |
| GET | `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |

`{set}` is one of the following:

- `solutions`, `projects`, `tasks`
- `test-plans`, `test-cases`, `defects`
- `releases`, `deployments`, `environments`, `alerts`

The readiness endpoint returns the gate result:

```json
{ "ready": false, "testCases": 4, "passed": 2, "failed": 1, "notExecuted": 1,
  "passRate": 50, "blockingDefects": 1,
  "blockers": ["gate.failedTests", "gate.passRate", "gate.blockingDefects"] }
```

Errors use one shape. A rejected approval, for example:

```json
{ "error": { "code": "conflict", "status": 409, "messageKey": "error.qualityGate",
             "message": "Release 2026.12 cannot be approved: the quality gate is not passed.",
             "details": [ { "field": "status", "messageKey": "gate.passRate",
                            "message": "The pass rate of 50 % is below the required 95 %." } ] } }
```

---

## Internationalization

| Layer | Files |
|-------|-------|
| Frontend texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_de.properties` (non-ASCII is `\u`-escaped) |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_de.properties`, embedded at compile time and parsed with `uim-framework:i18n` |

Users choose the language and theme under **Settings** in the user menu. The themes are SAP Quartz Light or Dark, and High Contrast Black or White. The language is also sent to the backend as `Accept-Language`.

---

## Testing

```bash
cd backend
dub test --config=defaultTest      # unit and use-case tests (22 modules)
./build/uim-alm-platform-service & # then:
BASE=http://localhost:8160 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 36 HTTP checks
```

The unit tests cover:

- validation, the status state machines, the approval scope, lifecycle stamps
- the quality gate and the deployment gate, integration events on status transitions
- the JSON codec and metadata
- the memory, file and cache stores, PostgreSQL URL parsing and quoting
- JWT (HS256 vectors, `alg:none`, malformed tokens, expiry), PBKDF2 (RFC vectors)
- configuration precedence, i18n
- use cases: authorization, tenant isolation, references, lockout, IAM guards, password change, seed consistency

The smoke test passes against the `memory`, `file` and `mongodb` stores. Frontend QUnit tests are in `frontend/test/unit/`.

---

## Deployment on SAP BTP (Cloud Foundry)

```bash
mbt build          # builds the backend (ldc2, release) and copies the Fiori app into approuter/resources
cf deploy mta_archives/uim-alm_1.0.0.mtar
```

- The backend runs with the binary buildpack. Build it on a system compatible with `cflinuxfs4` (Ubuntu 22.04, OpenSSL 3).
- The bound services `xsuaa` and `postgresql-db` (or a MongoDB service) are picked up from `VCAP_SERVICES`.
- Assign the role collections `ALM_Viewer`, `ALM_Contributor`, `ALM_ReleaseManager` and `ALM_Administrator` in the BTP cockpit.
- To run the approuter locally:
  1. Fill `approuter/default-env.json` with the values from a service key. The file is git-ignored.
  2. Run `npm install && npm run start:local` in `approuter/`.
  3. Open <http://localhost:5000>.

---

## Reference

Based on the publicly documented capabilities of SAP Cloud ALM. This is an independent implementation and is not affiliated with SAP.
