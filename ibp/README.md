# Integrated Business Planning (IBP) Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native planning service modelled on the main process areas of SAP Integrated Business Planning:

- planning areas (planning model, time buckets, horizon)
- sales and operations planning (S&OP) cycles with an executive sign-off
- demand planning with statistical, sales and consensus forecast
- supply planning against capacity
- inventory planning with safety and target stock
- order-based response planning (order confirmation)
- what-if scenario simulation
- collaboration with internal teams, suppliers and customers

It shows planners at any time whether a monthly S&OP cycle is ready for sign-off and what stands in the way.

| Part | Technology | Folder |
|------|------------|--------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 (i18n), hexagonal / clean architecture | [`backend/`](backend/) |
| Frontend | SAP Fiori 3 on OpenUI5 1.120 LTS (theme SAP Quartz) | [`frontend/`](frontend/) |
| Entry point on SAP BTP | SAP approuter with XSUAA | [`approuter/`](approuter/) |
| Deployment | Multi-target application, container image, Kubernetes | [`mta.yaml`](mta.yaml), [`Dockerfile`](Dockerfile), [`k8s/`](k8s/) |

Related documents: [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NATO Architecture Framework v4 views).

---

## Features

| Area | What you get |
|------|--------------|
| **Business objects** | Planning areas, S&OP cycles, demand plans, supply plans, inventory plans, order response (response plans), scenarios, collaboration workspaces |
| **Fiori 3 UI** | <ul><li>Shell bar with notifications and user menu</li><li>Launchpad: attention strips, open S&OP cycles with supply coverage and gate status, a forecast-accuracy KPI, and tiles grouped as *Model and S&OP*, *Demand, Supply and Inventory*, *Response and Collaboration*</li><li>List reports: search, status filter, sorting, CSV export, deep links such as `#/demand-plans?status=inReview`; quantities with unit, amounts with currency, stock risks in red</li><li>Object pages: display, edit and create, quick status actions (*Submit*, *Approve*, *Sign Off*, *Confirm in Full*, *Adopt*, ...), consensus gate panel, related objects, value help for references, field-level validation messages</li><li>Responsive phone layout, SAP Quartz Light / Dark and High Contrast themes</li></ul> |
| **Consensus gate** | An S&OP cycle can only be signed off when all of the following hold. The minimum coverage is configurable. <ul><li>It has demand plans.</li><li>All its demand plans are approved or released.</li><li>The supply plans of these demand plans cover at least 95 % of the consensus demand (counted up to the available capacity).</li><li>All its collaboration workspaces have a decision.</li></ul> Capacity overloads and stock below safety stock are reported as warnings. The object page shows the gate result, blockers and warnings. |
| **Supply sign-off gate** | A supply plan can only be approved or released when its demand plan is approved or released. |
| **Business rules** | <ul><li>State machines: S&OP steps advance one at a time (and can be sent back); plans follow Draft → In review → Approved → Released → Archived; scenarios follow Draft → Simulated → Under review → Adopted / Discarded. Terminal states cannot be reopened.</li><li>Approving plans, adopting scenarios and signing off cycles need the *Approve* scope (separation of duties).</li><li>A demand plan needs a consensus quantity to be approved; safety stock must not exceed target stock; order confirmations must match their status (full, partial, none) and never exceed the requested quantity; workspaces need a decision before they are agreed or closed.</li><li>Locked or retired planning areas freeze their plans.</li><li>Referential integrity within a tenant.</li><li>Automatic stamps: approved by/at, signed off by/at, simulated at, adopted by, confirmed by/date, resolved at.</li></ul> |
| **Integrations** | Domain events fire on real status transitions: <ul><li>S&OP sign-off releases the cycle's approved demand and supply plans and triggers `s4-plan-release`.</li><li>A released demand plan triggers `s4-demand-release`.</li><li>Confirmed and partially confirmed orders trigger `s4-order-confirmation`.</li><li>Adopted scenarios trigger `analytics-sync`.</li></ul> The default gateway logs each trigger; plug in an HTTP client for SAP S/4HANA or SAP Analytics Cloud. |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs. XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and are revoked on logout or refresh. A deactivated or locked user loses access immediately. |
| **Identity and access management** | <ul><li>Users, roles (Viewer, Planner, Planning Manager, Administrator) and scopes</li><li>PBKDF2-SHA256 password hashing and a password policy</li><li>Lockout after failed sign-ins; unlock and reset</li><li>A security audit log</li><li>Guards against self-lockout and against removing the last administrator</li></ul> |
| **Help** | Bilingual in-app help with 19 topics (one per business object, plus status rules, consensus gate, roles, API). Every page has a context help button that opens its own topic. OpenAPI 3 reference. |
| **i18n** | English and German throughout: UI texts, number and date formats, help, and backend error messages (chosen by `Accept-Language`). |
| **Storage** | `memory`, `file`, `postgres` (database) or `mongodb`, all behind one storage port. Database stores add a write-through cache. |
| **Operations** | Health and metrics endpoints, a CLI (`--check-config`, `--hash-password`), configuration precedence ending in `VCAP_SERVICES`, container image and Kubernetes manifests. |

---

## Quick start (local)

Prerequisites: `dmd` or `ldc2`, and `dub`. Optional extras:

- `psql`, for PostgreSQL storage
- a reachable MongoDB, for MongoDB storage
- Node.js 20+, needed only for the approuter and the UI5 tooling

```bash
cd backend
IBP_ADMIN_PASSWORD='Admin12345x' IBP_DEMO_PASSWORD='Demo12345xy' dub run
```

Open <http://localhost:8132>. The backend also serves the Fiori app from `../frontend`.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `IBP_ADMIN_PASSWORD` | Administrator |
| `planner`, `manager`, `viewer` | value of `IBP_DEMO_PASSWORD` | Planner, Planning Manager, Viewer |

- If you leave out `IBP_ADMIN_PASSWORD`, the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `IBP_DEMO_PASSWORD` is set.
- Demo business data is loaded from `backend/data/seed/demo.json` into empty stores:
  - It holds 30 records across all eight sets (a coffee and beverages company in Europe and North America).
  - S&OP cycle `SOP-0001` (December, Europe) is blocked by the consensus gate: one demand plan is still in review, supply covers only 89 % and a co-packer topic is undecided. `SOP-0004` (December, North America) is ready for sign-off.
  - Set `IBP_SEED_DEMO=false` to switch seeding off.

[`examples/seed-data.sh`](examples/seed-data.sh) creates a small planning scenario through the REST API.

### Frontend only (UI5 tooling)

```bash
cd frontend && npm install
npm start          # http://localhost:8080, proxies /api to http://localhost:8132
npm run start:mock # no backend: in-browser mock with data from localService/
npm test           # QUnit tests
```

You can also add `?mock=true` to the URL served by the backend to use the mock.

### Container

```bash
docker build -t uim-platform/ibp .            # or: podman build -f Containerfile .
docker run -p 8132:8132 -e IBP_ADMIN_PASSWORD='Admin12345x' -e IBP_JWT_SECRET=$(openssl rand -hex 32) uim-platform/ibp
```

The image uses the `file` store under `/app/backend/data/store`; mount a volume there to keep data. For Kubernetes, see [`k8s/`](k8s/) (ConfigMap for settings, a Secret `ibp-secrets` for the JWT secret, admin password and MongoDB URL).

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/source/uim/platform/ibp/
├── domain/             entities (with field annotations), types, enumerations,
│                       services (status policy, validator, consensus gate, lifecycle stamps), exceptions
├── ports/              repositories, storages, services (token, hasher, audit, clock), usecases,
│                       messaging (domain events), gateways (integrations)
├── application/        usecases (generic CRUD, S&OP readiness, authentication, IAM, overview),
│                       services, dtos (JSON codec, metadata)
├── persistence/        storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
├── infrastructure/     configuration (config, i18n, clock, seed), security (JWT, PBKDF2, audit),
│                       logging, monitoring, clients (integration gateway), workers (event bus, housekeeping), container
└── presentation/       http (pipeline, controllers, OpenAPI, router), cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("planning-areas")`, `@Range` and `@Code(3)`. Compile-time reflection derives the following from them:
  - validation
  - the JSON codec (HTTP and persistence)
  - `/api/v1/ibp/$metadata`
  - the OpenAPI document
  - the Fiori list columns, forms and related-object sections
  - the MongoDB indexes

  Adding a field is a one-line change.
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all eight entity sets. They enforce the following in a single place, in this order:
  - authorization and tenant isolation
  - lifecycle rules (allowed transitions, Approve scope)
  - validation and references
  - automatic stamps and cross-aggregate rules

  Rules that span aggregates, such as the consensus gate, the supply sign-off gate and the planning-area lock, plug in through `addRule`.
- **The consensus gate is a pure domain service** (`ConsensusGate`). `SopReadinessUseCase` collects the demand plans of a cycle, their supply plans, the inventory plans of the planning area and the cycle's workspaces, and asks the gate. Three places use the same result:
  - the sign-off rule
  - the readiness endpoint
  - the launchpad
- **Storage is a document port** (`IDocumentStore`). Repositories map entities to JSON documents, so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys.** The HTTP pipeline maps them to status codes. It returns localized messages with field details in an OData-like error body.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `IBP_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-ibp-platform-service --check-config`; secrets are masked.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `IBP_HOST` / `IBP_PORT` (`PORT` on CF) | `0.0.0.0` / `8132` | Bind address and port |
| `IBP_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `IBP_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `IBP_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `IBP_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `IBP_STORAGE_PATH` | `data/store` | Directory of the file store |
| `IBP_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `IBP_MONGO_URL` (`MONGODB_URI`) / `IBP_MONGO_DB` | `mongodb://localhost:27017` / `ibp` | MongoDB connection and database |
| `IBP_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `IBP_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `IBP_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production, otherwise tokens become invalid after a restart |
| `IBP_JWT_ISSUER` | `uim-ibp` | `iss` / `aud` of local tokens |
| `IBP_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `IBP_PASSWORD_ITERATIONS` | `100000` | PBKDF2 iterations for new hashes |
| `IBP_ADMIN_USER` / `IBP_ADMIN_PASSWORD` | `admin` / generated | Bootstrap administrator, created when there are no users yet |
| `IBP_DEMO_PASSWORD` | – | Creates the demo users `planner`, `manager` and `viewer` |
| `IBP_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |
| `IBP_MIN_SUPPLY_COVERAGE` | `95` | Minimum supply coverage (percent) of the S&OP consensus gate (`planning.minSupplyCoverage`) |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite (temp file, then rename) |
| `postgres` | Production with a SQL database | One JSONB table `ibp_documents (collection, id, tenant_id, doc)`, created automatically. Uses `psql`; credentials are passed as libpq environment variables, never on the command line |
| `mongodb` | Production with documents | Native vibe.d MongoDB driver over a connection pool. One collection per entity (`ibp_demand_plans`, ...), `_id` = business key. Indexes on `tenantId` are derived from the entity list; `username` has a unique index |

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
| Viewer | Display | Sales, finance and executive stakeholders |
| Planner | Display, Edit | Demand, supply and inventory planners, order desk |
| Planning Manager | Display, Edit, Approve | S&OP process owner, head of supply chain |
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
| GET | `/api/v1/ibp/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/ibp/overview` (alias `/api/v1/ibp/summary`) | Display |
| GET | `/api/v1/ibp/sop-cycles/{id}/readiness` | Display |
| GET | `/api/v1/ibp/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET | `/api/v1/ibp/{set}/{id}` | Display |
| POST | `/api/v1/ibp/{set}` | Edit |
| PUT / PATCH | `/api/v1/ibp/{set}/{id}` | Edit (Approve to approve a plan, adopt a scenario or sign off a cycle) |
| DELETE | `/api/v1/ibp/{set}/{id}` | Edit |
| GET / POST | `/api/v1/iam/users` | Admin |
| GET / PUT / DELETE | `/api/v1/iam/users/{id}` | Admin |
| GET | `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |

`{set}` is one of `planning-areas`, `sop-cycles`, `demand-plans`, `supply-plans`, `inventory-plans`, `response-plans`, `scenarios`, `workspaces`.

The readiness endpoint returns the gate result:

```json
{ "ready": false, "demandPlans": 2, "approvedDemandPlans": 1,
  "totalDemand": 21000, "totalSupply": 18700, "supplyCoverage": 89.05, "minCoverage": 95,
  "capacityOverloads": 1, "stockRisks": 1, "openWorkspaces": 1,
  "blockers": ["gate.unapprovedDemand", "gate.supplyCoverage", "gate.openWorkspaces"],
  "warnings": ["gate.capacityOverloads", "gate.stockRisks"] }
```

Errors use one shape. A rejected sign-off, for example:

```json
{ "error": { "code": "conflict", "status": 409, "messageKey": "error.consensusGate",
             "message": "The S&OP cycle December 2026 S&OP Europe cannot be closed: the consensus gate is not passed.",
             "details": [ { "field": "status", "messageKey": "gate.supplyCoverage",
                            "message": "Supply covers 89 % of the consensus demand; at least 95 % are required." } ] } }
```

> **Migration note:** this version replaces the earlier prototype API (`X-Tenant-Id` header, string-typed fields, `/integrations/...` trigger endpoints). The tenant now comes from the JWT (`zid` claim), and integrations run on status events instead of manual triggers.

---

## Internationalization

| Layer | Files |
|-------|-------|
| Frontend texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_de.properties` (non-ASCII is `\u`-escaped; all three have the same keys) |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_de.properties`, embedded at compile time and parsed with `uim-framework:i18n` |

Users choose the language and theme under **Settings** in the user menu (or on the sign-in page). The themes are SAP Quartz Light or Dark, and High Contrast Black or White. The language is also sent to the backend as `Accept-Language`.

---

## Testing

```bash
cd backend
dub test --config=defaultTest      # unit and use-case tests (22 modules)
./build/uim-ibp-platform-service & # then:
BASE=http://localhost:8132 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 40 HTTP checks
```

The unit tests cover:

- validation (periods, confirmations, stock targets, decisions), the status state machines, the Approve scope, lifecycle stamps
- the consensus gate, the supply sign-off gate, the planning-area lock, plan release on sign-off
- the JSON codec and metadata
- the memory, file and cache stores, PostgreSQL URL parsing and quoting
- JWT (HS256 vectors, `alg:none`, malformed tokens, expiry), PBKDF2 (RFC vectors)
- configuration precedence, i18n
- use cases: authorization, tenant isolation, references, lockout, IAM guards, password change, seed consistency

Frontend QUnit tests are in `frontend/test/unit/`.

---

## Deployment on SAP BTP (Cloud Foundry)

```bash
mbt build          # builds the backend (ldc2, release) and copies the Fiori app into approuter/resources
cf deploy mta_archives/uim-ibp_1.0.0.mtar
```

- The backend runs with the binary buildpack. Build it on a system compatible with `cflinuxfs4` (Ubuntu 22.04, OpenSSL 3).
- The bound services `xsuaa` and `postgresql-db` (or a MongoDB service) are picked up from `VCAP_SERVICES`.
- Assign the role collections `IBP_Viewer`, `IBP_Planner`, `IBP_PlanningManager` and `IBP_Administrator` in the BTP cockpit.
- To run the approuter locally:
  1. Fill `approuter/default-env.json` with the values from a service key. The file is git-ignored.
  2. Run `npm install && npm run start:local` in `approuter/`.
  3. Open <http://localhost:5000>.

---

## Reference

Based on the publicly documented capabilities of SAP Integrated Business Planning for Supply Chain. This is an independent implementation and is not affiliated with SAP.
