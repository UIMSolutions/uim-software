# Manufacturing Execution System (MES) Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native manufacturing execution service modelled on the main process areas of a shop floor MES:

- master data: work centers (with shift capacity and ideal rate) and materials (with shelf life and scrap allowance)
- production orders with release, execution, hold, completion and closing
- operations (routing steps) dispatched to work centers
- production confirmations of yield and scrap, with roll-up to the order
- material consumption from batches, and output batches created at completion
- batch genealogy (where-from and where-used)
- quality inspections with results, tolerance checks and usage decisions
- nonconformances with disposition
- downtime events and OEE (availability × performance × quality) per work center and day

Production supervisors can see at any time which orders can be completed and what stands in the way.

| Part | Technology | Folder |
|------|------------|--------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 (i18n), hexagonal / clean architecture | [`backend/`](backend/) |
| Frontend | SAP Fiori 3 on OpenUI5 1.120 LTS (theme SAP Quartz) | [`frontend/`](frontend/) |
| Server-side web UI | Diet templates, tabler.io, htmx at `/ui` | [`backend/views/`](backend/views/) |
| Entry point on SAP BTP | SAP approuter with XSUAA | [`approuter/`](approuter/) |
| Deployment | Multi-target application, container image, Kubernetes | [`mta.yaml`](mta.yaml), [`Dockerfile`](Dockerfile), [`k8s/`](k8s/) |

Related documents: [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NATO Architecture Framework v4 views).

---

## Features

| Area | What you get |
|------|--------------|
| **Business objects** | Work centers, materials, production orders, operations, production confirmations, material consumptions, batches, quality inspections, nonconformances, downtime events |
| **Fiori 3 UI** | <ul><li>Shell bar with notifications (overdue orders, orders on hold, inspections to decide, open nonconformances, batches on hold, open downtimes, unavailable work centers) and user menu</li><li>Launchpad (shop floor monitor): attention strips; orders due with completion readiness; KPI tiles for today's OEE, confirmations, first pass yield and orders in process; tiles grouped as *Master Data*, *Execution* and *Quality*</li><li>List reports: search, status filter, sorting, CSV export, deep links such as `#/operations?status=active`; quantities with unit, minutes and percentages formatted, scrap highlighted</li><li>Object pages: display, edit and create; quick actions (*Release*, *Start*, *Hold*, *Resume*, *Complete*, *Close*, *Record Result*, *Accept*, *Reject*, *Review*, *Reverse*, *End Downtime*, *Block*, *Unblock*, ...) with a reason dialog where needed; completion gate panel; genealogy panel for batches; related objects; value help for references; date-time pickers; field-level validation messages</li><li>Help, sign-in, password change and user administration views</li><li>Responsive phone layout, SAP Quartz Light / Dark and High Contrast themes</li></ul> |
| **Production processes** | Status changes trigger system postings: <ul><li>**Release** (order → *released*): a default operation `0010` is created on the order's work center if the order has none.</li><li>**Operation start**: the order moves to *inProcess* and gets its actual start.</li><li>**Confirmation**: yield and scrap roll up to the operation and the order. The order's confirmed quantity is the yield of its last operation; scrap is summed over all operations. A final confirmation completes the operation.</li><li>**Consumption**: the quantity is taken from the batch; a batch at zero becomes *consumed*. Reversals give it back.</li><li>**Completion**: an output batch is created on *qualityHold* with the order number as batch number and an expiry date from the material's shelf life.</li><li>**Rejected inspection**: the batch is blocked and a major nonconformance is opened.</li><li>**Downtime end**: the duration in minutes is derived from start and end.</li></ul> |
| **Completion gate** | An order can be completed only when: <ul><li>it has operations and all of them are completed or cancelled;</li><li>yield is confirmed, and at least the planned quantity minus the under-delivery tolerance;</li><li>no inspection is waiting for a usage decision;</li><li>no major or critical nonconformance is open.</li></ul> Partial delivery within the tolerance, scrap above the material's allowance, rejected inspections, open minor nonconformances and a missing final inspection are reported as warnings. The object page and the launchpad show the gate result, blockers and warnings. |
| **OEE** | Per work center and day: planned minutes from shifts × hours, downtime from downtime events, ideal rate from the work center, yield and scrap from posted confirmations. Availability, performance, quality and OEE are returned per work center and in total. |
| **Batch genealogy** | Where-from (which input batches went into an output batch, through consumptions of its order) and where-used (which orders consumed a batch and which output batches came out), across several levels. |
| **Business rules** | <ul><li>State machines: orders *created → released → inProcess ⇄ onHold → completed → closed*; operations *queued → active ⇄ onHold → completed*; inspections *planned → inInspection → recorded → accepted / rejected*; nonconformances *open → underReview → dispositioned → closed*; confirmations and consumptions *posted → reversed*; downtimes *open → closed*. Terminal states cannot be reopened.</li><li>Sealed objects (closed orders, completed operations, reversed postings, decided inspections) cannot be changed, and derived values are not recomputed.</li><li>Supervisor decisions need the *Approve* scope (separation of duties): releasing and closing orders, usage decisions, batch release, dispositions and reversals.</li><li>Unique keys per tenant: work center code, material number, order number; operation number per order; batch number per material.</li><li>Blocked or discontinued materials cannot be released. Operations start only on a released order and an active work center. Confirmations need an active operation and stay within the over-confirmation tolerance. Consumptions need a released, unexpired batch with enough quantity, and an order cannot consume its own output.</li><li>Referential integrity within a tenant.</li><li>Derived values: unit of measure from the material, work center from the operation, material of an inspection, within-tolerance flag, downtime duration. Automatic stamps record who released, posted, decided or dispositioned something and when.</li></ul> |
| **Integrations** | Domain events fire on real status transitions: confirmation → `s4-production-confirmation`, consumption → `s4-goods-issue`, completion → `s4-goods-receipt`, rejected inspection → `s4-quality-notification`. The default gateway logs each trigger; plug in an HTTP client for SAP S/4HANA. |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs. XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and are revoked on logout or refresh. A deactivated or locked user loses access immediately. |
| **Identity and access management** | <ul><li>Users, roles (Viewer, Production Operator, Production Supervisor, Administrator) and scopes</li><li>PBKDF2-SHA256 password hashing and a password policy</li><li>Lockout after failed sign-ins; unlock and reset</li><li>A security audit log</li><li>Guards against self-lockout and against removing the last administrator</li></ul> |
| **Help** | Bilingual in-app help with 23 topics: getting started, sign-in, launchpad, list report and object page, one topic per business object, lifecycle rules, completion gate, genealogy, OEE, identity management, roles, settings and API. Every page has a context help button that opens its own topic. The web UI has its own help page. OpenAPI 3 reference. |
| **i18n** | English and German throughout: Fiori texts, web UI texts, number and date formats, help, and backend error messages (chosen by `Accept-Language`, `?lang=` or the user's language setting). |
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
MES_ADMIN_PASSWORD='Admin12345x' MES_DEMO_PASSWORD='Demo12345xy' dub run
```

Open <http://localhost:8132> for the Fiori app, or <http://localhost:8132/ui/> for the server-side web UI.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `MES_ADMIN_PASSWORD` | Administrator |
| `operator`, `supervisor`, `viewer` | value of `MES_DEMO_PASSWORD` | Production Operator, Production Supervisor, Viewer |

- If you leave out `MES_ADMIN_PASSWORD`, the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `MES_DEMO_PASSWORD` is set.
- Demo business data is loaded from `backend/data/seed/demo.json` into empty stores:
  - It holds 45 records across all ten sets: a pump plant with an assembly line, a CNC machining center, a paint shop (in maintenance), a test bench and a packaging station, making the centrifugal pump CP-50 and its machined housing.
  - Order `1000100` (housings) is completed; its output batch `BAT-H100` traces back to the cast blank batch `C-2611-01`. Order `1000101` (pumps) is in process and blocked by the completion gate: three operations are open, nothing is confirmed and an inspection waits for its usage decision. Order `1000103` is on hold; `1000104` waits for release.
  - Set `MES_SEED_DEMO=false` to switch seeding off.

[`examples/seed-data.sh`](examples/seed-data.sh) walks through a complete flow over the REST API: work center and material → order → release (default operation) → start → final confirmation → completion (output batch) → readiness.

```bash
BASE_URL=http://localhost:8132 USER_NAME=supervisor PASSWORD='Demo12345xy' examples/seed-data.sh
```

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
docker build -t uim-platform/mes .            # or: podman build -t uim-platform/mes -f Containerfile .
docker run -p 8132:8132 -e MES_ADMIN_PASSWORD='Admin12345x' -e MES_JWT_SECRET=$(openssl rand -hex 32) uim-platform/mes
```

The image uses the `file` store under `/app/backend/data/store`; mount a volume there to keep data. For Kubernetes, see [`k8s/`](k8s/): a ConfigMap holds the settings, a Secret `mes-secrets` holds the JWT secret, admin password and database URLs, and a PersistentVolumeClaim holds the file store.

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/
├── config/default.json   defaults (port, storage, auth, operations)
├── data/i18n/            backend messages and web UI texts (en, de), compiled in
├── data/seed/demo.json   demo pump plant
├── views/                Diet templates of the web UI (tabler.io, htmx)
├── tests/                use-case tests, test runner, HTTP smoke test
└── source/uim/platform/mes/
    ├── domain/           entities (with field annotations), types, enumerations, exceptions,
    │                     services (status policy, validator, completion gate, production ledger,
    │                     genealogy, lifecycle stamps)
    ├── ports/            repositories, storages, services (token, hasher, audit, clock, ids), usecases,
    │                     messaging (domain events), gateways (integrations)
    ├── application/      usecases (generic CRUD, production operations, authentication, IAM, overview),
    │                     services (authorization, references, password policy), dtos (JSON codec, metadata)
    ├── persistence/      storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
    ├── infrastructure/   configuration (config, i18n, clock, ids, seed), security (JWT, PBKDF2, audit),
    │                     logging, monitoring, clients (integration gateway), workers (event bus,
    │                     housekeeping), container (composition root)
    └── presentation/     http (pipeline, controllers, OpenAPI, router), web (SSR with tabler.io and htmx),
                          cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("work-centers")`, `@Range`, `@DateValue`, `@LongText` and `@System`. Compile-time reflection derives the following from them:
  - validation
  - the JSON codec (HTTP and persistence)
  - `/api/v1/mes/$metadata`
  - the OpenAPI document
  - the Fiori list columns, forms and related-object sections, and the web UI forms
  - the MongoDB indexes

  Adding a field is a one-line change.
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all ten entity sets. They enforce the following in a single place, in this order:
  - authorization and tenant isolation
  - lifecycle rules (allowed transitions, sealed objects, Approve scope)
  - derivations (skipped for sealed objects)
  - validation and references
  - automatic stamps and cross-aggregate rules

  Cross-aggregate rules and derivations plug in through `addRule` and `addDerivation`: the completion gate, material blocking, work center availability, the over-confirmation tolerance, batch availability, unique keys.
- **Production logic lives in pure domain services.** `ProductionLedger` rolls up confirmations, checks over-confirmation and computes OEE. `Genealogy` walks where-from and where-used. `CompletionGate` evaluates an order. `ProductionOperationsUseCase` loads the data and calls them for three things:
  - the rules and derivations
  - the readiness, genealogy and performance endpoints and the launchpad
  - the system postings, which run on domain events after a change is saved (default operation, order in process, roll-up, batch quantities, output batch, rejection handling)
- **Storage is a document port** (`IDocumentStore`). Repositories map entities to JSON documents, so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys.** The HTTP pipeline maps them to status codes. It returns localized messages with field details in an OData-like error body.
- **Two UIs on the same ports.** The Fiori app uses the REST API; the `/ui` web UI calls the same use cases in-process. Neither contains business rules.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `MES_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-mes-platform-service --check-config`; secrets are masked. Create a password hash for a seed file with `--hash-password`.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `MES_HOST` / `MES_PORT` (`PORT` on CF) | `0.0.0.0` / `8132` | Bind address and port |
| `MES_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `MES_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `MES_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `MES_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `MES_STORAGE_PATH` | `data/store` | Directory of the file store |
| `MES_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `MES_MONGO_URL` (`MONGODB_URI`) / `MES_MONGO_DB` | `mongodb://localhost:27017` / `mes` | MongoDB connection and database |
| `MES_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `MES_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `MES_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production, otherwise tokens become invalid after a restart |
| `MES_JWT_ISSUER` | `uim-mes` | `iss` / `aud` of local tokens |
| `MES_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `MES_PASSWORD_ITERATIONS` | `100000` | PBKDF2 iterations for new hashes |
| `MES_ADMIN_USER` / `MES_ADMIN_PASSWORD` | `admin` / generated | Bootstrap administrator, created when there are no users yet |
| `MES_DEMO_PASSWORD` | – | Creates the demo users `operator`, `supervisor` and `viewer` |
| `MES_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |
| `MES_UNDERDELIVERY_TOLERANCE` | `0` | Accepted shortfall at completion, in percent (`operations.underdeliveryTolerance`) |
| `MES_OVERCONFIRMATION_TOLERANCE` | `10` | Accepted yield above plan per operation, in percent (`operations.overconfirmationTolerance`) |
| `MES_AUTO_OPERATIONS` | `true` | Create a default operation when an order without operations is released (`operations.autoCreateOperations`) |
| `MES_OUTPUT_BATCH` | `true` | Create an output batch on quality hold at order completion (`operations.createOutputBatch`) |
| `MES_AUTO_NONCONFORMANCE` | `true` | Block the batch and open a nonconformance when an inspection is rejected (`operations.autoNonconformance`) |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite (temp file, then rename) |
| `postgres` | Production with a SQL database | One JSONB table `mes_documents (collection, id, tenant_id, doc)`, created automatically. Uses `psql`; credentials are passed as libpq environment variables, never on the command line |
| `mongodb` | Production with documents | Native vibe.d MongoDB driver over a connection pool. One collection per entity (`mes_production_orders`, `mes_operations`, ...), `_id` = business key. Indexes on `tenantId` are derived from the entity list; `username` has a unique index |

The database stores read each collection once and then serve reads from the cache. Keep `storage.cache=true` for a single instance and set it to `false` when you scale out. If the store is unreachable, `GET /api/v1/health` returns `503`.

---

## Security, sign-in and identity management

- **Local mode:**
  - `POST /api/v1/auth/login` returns an HS256 JWT (`access_token`) with the claims `sub`, `user_name`, `zid` (tenant), `roles`, `scope`, `jti`, `exp`, `iss` and `aud`.
  - The Fiori app keeps the token in `sessionStorage` and refreshes it two minutes before it expires.
  - Logout revokes the token's `jti`; a refresh revokes the old token.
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
  - CSRF tokens are used behind the approuter and in the web UI.

| Role | Scopes | Typical user | Role collection on BTP |
|------|--------|--------------|------------------------|
| Viewer | Display | Planning, controlling, management | `MES_Viewer` |
| Production Operator | Display, Edit | Machine operators, line workers, quality inspectors | `MES_Operator` |
| Production Supervisor | Display, Edit, Approve | Shift leaders, production and quality supervisors | `MES_Supervisor` |
| Administrator | Display, Edit, Approve, Admin | Platform administrators | `MES_Administrator` |

---

## Web UI (tabler.io)

Besides the Fiori 3 / OpenUI5 frontend, the backend serves a server-side rendered UI at
**`http://localhost:8132/ui/`**: [tabler.io](https://tabler.io) styling, [htmx](https://htmx.org) for
live search, sorting and paging, and vibe.d Diet templates from `backend/views/`.

| Page | Route |
|---|---|
| Sign in / sign out | `GET,POST /ui/login`, `POST /ui/logout` |
| Dashboard (alerts, OEE per work center, KPI tiles, orders due with readiness) | `GET /ui/` |
| Help | `GET /ui/help` |
| List report per entity set (search, status filter, sort, pager) | `GET /ui/<entity-set>` |
| Create | `GET,POST /ui/<entity-set>/new` |
| Object page / change | `GET,POST /ui/<entity-set>/<id>` |
| Delete | `POST /ui/<entity-set>/<id>/delete` |

- **Adapter only:** `presentation/web/` calls the same use cases as the REST API; forms are generated
  from the entity metadata, so new entity fields appear without template changes.
- **Language:** English or German, from the user's setting, the browser's `Accept-Language`, or the
  switch in the user menu (`?lang=en|de`, kept in the session).
- **Security:** the JWT stays in a server-side session (HttpOnly, SameSite=Strict cookie `mes.session`),
  is renewed 10 minutes before expiry, and every POST carries a per-session CSRF token. Scopes are
  enforced by the use cases (Viewer: read-only; Edit for create, change and delete; Approve for decisions).
- **Assets** (Tabler Core 1.0.0, Tabler Icons 3.19.0, HTMX 2.0.4) are embedded from `backend/public/vendor/` and served by the backend on `/ui/assets/`. The Diet web UI needs no CDN, and the CSP only permits same-origin scripts and styles.
- Sessions are in memory: run one instance, or use sticky sessions, when scaling out.

---

## REST API

The OpenAPI 3 description is at `/api/v1/openapi.json`. Send `Authorization: Bearer <token>` with every call, and `Accept-Language: de` (or `?lang=de`) to get German messages.

| Method | Path | Scope |
|--------|------|-------|
| GET | `/api/v1/health`, `/health` | public |
| GET | `/api/v1/auth/config` | public |
| POST | `/api/v1/auth/login` | public |
| POST | `/api/v1/auth/refresh`, `/api/v1/auth/logout`, `/api/v1/auth/password` | authenticated |
| GET | `/api/v1/auth/me` | authenticated |
| GET | `/api/v1/mes/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/mes/overview` (alias `/api/v1/mes/summary`) | Display |
| GET | `/api/v1/mes/production-orders/{id}/readiness` | Display |
| GET | `/api/v1/mes/batches/{id}/genealogy` | Display |
| GET | `/api/v1/mes/performance?day=YYYY-MM-DD` | Display |
| GET | `/api/v1/mes/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET | `/api/v1/mes/{set}/{id}` | Display |
| POST | `/api/v1/mes/{set}` | Edit |
| PUT / PATCH | `/api/v1/mes/{set}/{id}` | Edit (Approve for supervisor decisions; a user with Approve only may change the status) |
| DELETE | `/api/v1/mes/{set}/{id}` | Edit |
| GET / POST | `/api/v1/iam/users` | Admin |
| GET / PUT / PATCH / DELETE | `/api/v1/iam/users/{id}` | Admin |
| GET | `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |

`{set}` is one of `work-centers`, `materials`, `production-orders`, `operations`, `production-confirmations`, `material-consumptions`, `batches`, `quality-inspections`, `nonconformances`, `downtime-events`.

The readiness endpoint returns the gate result (here for the demo order `1000101`):

```json
{ "ready": false, "planned": 50, "confirmed": 0, "confirmedPercent": 0, "underdeliveryTolerance": 0,
  "operations": 3, "openOperations": 3, "scrap": 1, "scrapPercent": 1.96, "scrapAllowance": 2,
  "inspections": 1, "openInspections": 1, "rejectedInspections": 0, "finalInspection": false,
  "openNonconformances": 0, "minorNonconformances": 1,
  "blockers": ["gate.openOperations", "gate.notConfirmed", "gate.openInspections"],
  "warnings": ["gate.minorNonconformances", "gate.noFinalInspection"] }
```

Errors use one shape. A rejected completion, for example:

```json
{ "error": { "code": "conflict", "status": 409, "messageKey": "error.completionGate",
             "message": "Production order 1000101 cannot be completed yet: the completion gate is not passed.",
             "details": [ { "field": "status", "messageKey": "gate.openOperations",
                            "message": "3 operation(s) of the order are not completed yet." },
                          { "field": "status", "messageKey": "gate.notConfirmed",
                            "message": "No yield has been confirmed for the order yet." },
                          { "field": "status", "messageKey": "gate.openInspections",
                            "message": "1 inspection(s) of the order have no usage decision yet." } ] } }
```

The genealogy of the demo housing batch returns `whereFrom: [{ "batchId": "BAT-CAST1", "batchNumber": "C-2611-01", "materialId": "MAT-CAST", "quantity": 102, "level": 1, ... }]`. The performance endpoint returns `availability`, `performance`, `quality` and `oee` (in percent) with planned minutes, downtime, yield and scrap, per work center and in total.

> **Migration note:** this version replaces the earlier prototype API, which had an `X-Tenant-Id` header, string-typed fields, a `work-center-assignments` set and `/integrations/...` trigger stubs. The tenant now comes from the JWT (`zid` claim). Work centers are assigned through the order's and operation's `workCenterId`. Integrations run on status events instead of manual triggers.

---

## Internationalization

| Layer | Files |
|-------|-------|
| Fiori texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_de.properties` (non-ASCII is `\u`-escaped; all three have the same 441 keys) |
| Web UI texts and help | `backend/data/i18n/ui.properties`, `ui_de.properties` |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_de.properties` |

Backend files are embedded at compile time and parsed with `uim-framework:i18n`; the web UI catalog falls back to the message catalog and then to English.

In the Fiori app, users choose the language and theme under **Settings** in the user menu (or on the sign-in page). The themes are SAP Quartz Light or Dark, and High Contrast Black or White. The language is also sent to the backend as `Accept-Language`. A user's stored language is empty by default, which means "use the browser language".

---

## Testing

```bash
cd backend
dub test --config=defaultTest      # unit and use-case tests (25 modules)
./build/uim-mes-platform-service & # then, against a fresh start with demo data:
BASE=http://localhost:8132 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 58 HTTP checks
```

The smoke test changes the demo data; restart the service (memory store) before running it again.

The unit tests cover:

- validation (operation numbers, quantities, tolerances, dates), the status state machines, sealed objects, the Approve scope, lifecycle stamps
- the production ledger (roll-ups, over-confirmation, OEE), genealogy and the completion gate
- the end-to-end processes: release with default operation, start, confirmation and roll-up, consumption, completion with output batch, rejection with nonconformance, downtime and OEE
- the JSON codec and metadata
- the memory, file and cache stores, PostgreSQL URL parsing and quoting
- JWT (HS256 vectors, `alg:none`, malformed tokens, expiry), PBKDF2 (RFC vectors)
- configuration precedence, i18n
- use cases: authorization, tenant isolation, references, unique keys, lockout, IAM guards, password change, seed consistency

Frontend QUnit tests are in `frontend/test/unit/`.

---

## Deployment on SAP BTP (Cloud Foundry)

```bash
mbt build          # builds the backend (ldc2, release) and copies the Fiori app into approuter/resources
cf deploy mta_archives/uim-mes_1.0.0.mtar
```

- The backend runs with the binary buildpack. Build it on a system compatible with `cflinuxfs4` (Ubuntu 22.04, OpenSSL 3).
- The bound services `xsuaa` and `postgresql-db` (or a MongoDB service) are picked up from `VCAP_SERVICES`.
- Assign the role collections `MES_Viewer`, `MES_Operator`, `MES_Supervisor` and `MES_Administrator` in the BTP cockpit.
- To run the approuter locally:
  1. Fill `approuter/default-env.json` with the values from a service key. The file is git-ignored and never deployed.
  2. Run `npm install && npm run start:local` in `approuter/`.
  3. Open <http://localhost:5000>.

---

## Reference

Based on the publicly documented capabilities of manufacturing execution systems (ISA-95 level 3 production, quality and performance management). This is an independent implementation and is not affiliated with SAP.
