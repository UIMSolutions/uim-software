# Extended Warehouse Management (EWM) Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native warehouse management service modelled on the main process areas of SAP Extended Warehouse Management:

- warehouse structure (warehouses, storage types, storage bins) and product master data
- stock at bin level (quants) with batches, stock types and best-before dates
- inbound processing: inbound delivery, goods receipt, putaway with a putaway strategy
- outbound processing: outbound delivery, picking with a FIFO stock removal strategy, packing, loading, goods issue
- warehouse tasks as the single execution document of every stock movement
- handling units, resources (workers, forklifts, RF devices) and queues
- physical inventory with book quantity, count and difference posting

Shift supervisors can see at any time which outbound deliveries are ready for goods issue and what stands in the way.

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
| **Business objects** | Warehouses, storage bins, products, stock items (quants), handling units, inbound deliveries, outbound deliveries, warehouse tasks, resources, physical inventory documents |
| **Fiori 3 UI** | <ul><li>Shell bar with notifications (exceptions such as overdue deliveries, blocked bins, restricted or expiring stock) and user menu</li><li>Launchpad (warehouse monitor): attention strips, outbound deliveries due with picking progress and goods issue gate status, KPI tiles for bin occupancy, confirmed tasks today and stock on hand, and tiles grouped as *Warehouse Structure*, *Inbound and Outbound*, *Execution and Inventory*</li><li>List reports: search, status filter, sorting, CSV export, deep links such as `#/warehouse-tasks?status=open`; quantities with unit, weights in kg, restricted stock in red</li><li>Object pages: display, edit and create, quick status actions (*Arrived at Door*, *Post Goods Receipt*, *Start Picking*, *Confirm*, *Pack*, *Load*, *Post Goods Issue*, *Enter Count*, *Post Difference*, ...), goods issue gate panel with picking progress, related objects, value help for references, field-level validation messages</li><li>Responsive phone layout, SAP Quartz Light / Dark and High Contrast themes</li></ul> |
| **Warehouse processes** | Status changes trigger system postings: <ul><li>**Goods receipt** (inbound delivery → *received*): the received quantity is posted into the door bin, and a putaway task to a bin found by the putaway strategy is created.</li><li>**Putaway completion**: when the last putaway task of a delivery is confirmed, the delivery moves to *putawayCompleted*.</li><li>**Picking start** (outbound delivery → *picking*): picking tasks from the stock removal strategy (FIFO) to the staging bin are created.</li><li>**Task confirmation**: removes stock from the source bin and adds it to the destination bin; picking tasks raise the delivery's picked quantity and set it to *picked* when complete.</li><li>**Goods issue**: the picked quantity leaves the staging bin, and the delivery's handling units are set to *shipped*.</li><li>**Count posting**: the book stock in the bin is set to the counted quantity.</li></ul> |
| **Strategies** | <ul><li>Putaway: rack, bulk and fixed bins that accept putaway, restricted to the product's preferred storage type. Bins that already hold the product come first (consolidation), then empty bins, each in bin code order. Capacity is respected.</li><li>Stock removal: FIFO, meaning unrestricted quants with the oldest goods receipt first. Door and staging bins are skipped.</li></ul> |
| **Goods issue gate** | An outbound delivery can post goods issue only when: <ul><li>all its warehouse tasks are confirmed;</li><li>the requested quantity is picked completely (partial goods issue is configurable);</li><li>all its handling units are packed.</li></ul> A partial pick and a delivery without handling units are reported as warnings. The object page and the launchpad show the gate result, blockers and warnings. |
| **Business rules** | <ul><li>State machines: inbound *planned → arrived → unloading → received → putawayCompleted*; outbound *created → picking → picked → (packed →) loaded → goodsIssued*; tasks *open → inProcess → confirmed*; counts *planned → counted → posted*. Steps can be sent back where this makes sense. Terminal states cannot be reopened.</li><li>Confirmed or cancelled tasks and posted or cancelled counts are sealed and cannot be changed.</li><li>Posting goods issue and posting inventory differences need the *Approve* scope (separation of duties).</li><li>Unique keys: warehouse number (4 characters) per tenant, bin code per warehouse, product number per tenant.</li><li>Bins must belong to the document's warehouse. Blocked bins and unavailable resources are rejected. A confirmation needs enough unrestricted stock in the source bin and room in the destination bin.</li><li>Goods receipt is allowed within the over-delivery tolerance. Batch-managed products need a batch. A handling unit must not exceed its maximum weight.</li><li>Objects of a blocked or closed warehouse are frozen.</li><li>Referential integrity within a tenant.</li><li>Derived values: unit of measure from the product, book quantity of a count. Automatic stamps record who posted goods receipt and goods issue and when, and the same for task confirmations, counts and count postings.</li></ul> |
| **Integrations** | Domain events fire on real status transitions: goods receipt triggers `s4-goods-receipt`, goods issue triggers `s4-goods-issue`, and a posted count triggers `s4-inventory-difference`. The default gateway logs each trigger; plug in an HTTP client for SAP S/4HANA. |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs. XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and are revoked on logout or refresh. A deactivated or locked user loses access immediately. |
| **Identity and access management** | <ul><li>Users, roles (Viewer, Warehouse Clerk, Shift Supervisor, Administrator) and scopes</li><li>PBKDF2-SHA256 password hashing and a password policy</li><li>Lockout after failed sign-ins; unlock and reset</li><li>A security audit log</li><li>Guards against self-lockout and against removing the last administrator</li></ul> |
| **Help** | Bilingual in-app help with 22 topics: getting started, sign-in, launchpad, list report and object page, one topic per business object, lifecycle rules, strategies, goods issue gate, identity management, roles, settings and API. Every page has a context help button that opens its own topic. OpenAPI 3 reference. |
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
EWM_ADMIN_PASSWORD='Admin12345x' EWM_DEMO_PASSWORD='Demo12345xy' dub run
```

Open <http://localhost:8132>. The backend also serves the Fiori app from `../frontend`.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `EWM_ADMIN_PASSWORD` | Administrator |
| `clerk`, `supervisor`, `viewer` | value of `EWM_DEMO_PASSWORD` | Warehouse Clerk, Shift Supervisor, Viewer |

- If you leave out `EWM_ADMIN_PASSWORD`, the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `EWM_DEMO_PASSWORD` is set.
- Demo business data is loaded from `backend/data/seed/demo.json` into empty stores:
  - It holds 49 records across all ten sets: a coffee distributor with warehouses in Hamburg (`1710`), Munich (`1720`) and Rotterdam (`1730`).
  - Outbound delivery `OBD-0001` (Café Hafenblick) is packed and passes the goods issue gate. `OBD-0002` (Bistro Altona) is blocked: a picking task is still open, only 10 of 30 are picked, and a handling unit is not packed.
  - Set `EWM_SEED_DEMO=false` to switch seeding off.

[`examples/seed-data.sh`](examples/seed-data.sh) walks through a complete flow over the REST API: warehouse and bins → inbound delivery → goods receipt → putaway → outbound delivery → picking → gate → goods issue.

```bash
BASE_URL=http://localhost:8132 EWM_PASSWORD='Admin12345x' examples/seed-data.sh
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
docker build -t uim-platform/ewm .            # or: podman build -f Containerfile .
docker run -p 8132:8132 -e EWM_ADMIN_PASSWORD='Admin12345x' -e EWM_JWT_SECRET=$(openssl rand -hex 32) uim-platform/ewm
```

The image uses the `file` store under `/app/backend/data/store`; mount a volume there to keep data. For Kubernetes, see [`k8s/`](k8s/): a ConfigMap holds the settings, and a Secret `ewm-secrets` holds the JWT secret, admin password and MongoDB URL.

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/source/uim/platform/ewm/
├── domain/             entities (with field annotations), types, enumerations,
│                       services (status policy, validator, stock ledger, goods issue gate, lifecycle stamps), exceptions
├── ports/              repositories, storages, services (token, hasher, audit, clock), usecases,
│                       messaging (domain events), gateways (integrations)
├── application/        usecases (generic CRUD, warehouse operations, authentication, IAM, overview),
│                       services, dtos (JSON codec, metadata)
├── persistence/        storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
├── infrastructure/     configuration (config, i18n, clock, seed), security (JWT, PBKDF2, audit),
│                       logging, monitoring, clients (integration gateway), workers (event bus, housekeeping), container
└── presentation/       http (pipeline, controllers, OpenAPI, router), cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("storage-bins")`, `@Range`, `@Code(2)` and `@System`. Compile-time reflection derives the following from them:
  - validation
  - the JSON codec (HTTP and persistence)
  - `/api/v1/ewm/$metadata`
  - the OpenAPI document
  - the Fiori list columns, forms and related-object sections
  - the MongoDB indexes

  Adding a field is a one-line change.
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all ten entity sets. They enforce the following in a single place, in this order:
  - authorization and tenant isolation
  - lifecycle rules (allowed transitions, sealed documents, Approve scope)
  - derivations (unit of measure, book quantity)
  - validation and references
  - automatic stamps and cross-aggregate rules

  Rules that span aggregates plug in through `addRule`: the goods issue gate, stock availability, bin capacity and blocking, the over-delivery tolerance, and warehouse freezing.
- **Warehouse logic lives in pure domain services.** `StockLedger` computes the stock movements of a task, availability and capacity, and the putaway and FIFO removal strategies. `GoodsIssueGate` evaluates a delivery. `WarehouseOperationsUseCase` loads the data and calls them for three things:
  - the rules
  - the readiness endpoint and the launchpad
  - the system postings, which run on domain events after a change is saved (goods receipt, picking tasks, confirmations, goods issue, count posting)
- **Storage is a document port** (`IDocumentStore`). Repositories map entities to JSON documents, so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys.** The HTTP pipeline maps them to status codes. It returns localized messages with field details in an OData-like error body.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `EWM_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-ewm-platform-service --check-config`; secrets are masked.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `EWM_HOST` / `EWM_PORT` (`PORT` on CF) | `0.0.0.0` / `8132` | Bind address and port |
| `EWM_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `EWM_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `EWM_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `EWM_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `EWM_STORAGE_PATH` | `data/store` | Directory of the file store |
| `EWM_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `EWM_MONGO_URL` (`MONGODB_URI`) / `EWM_MONGO_DB` | `mongodb://localhost:27017` / `ewm` | MongoDB connection and database |
| `EWM_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `EWM_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `EWM_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production, otherwise tokens become invalid after a restart |
| `EWM_JWT_ISSUER` | `uim-ewm` | `iss` / `aud` of local tokens |
| `EWM_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `EWM_PASSWORD_ITERATIONS` | `100000` | PBKDF2 iterations for new hashes |
| `EWM_ADMIN_USER` / `EWM_ADMIN_PASSWORD` | `admin` / generated | Bootstrap administrator, created when there are no users yet |
| `EWM_DEMO_PASSWORD` | – | Creates the demo users `clerk`, `supervisor` and `viewer` |
| `EWM_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |
| `EWM_OVERDELIVERY_TOLERANCE` | `10` | Accepted over-delivery at goods receipt, in percent (`operations.overdeliveryTolerance`) |
| `EWM_PARTIAL_GOODS_ISSUE` | `false` | Allow goods issue of partly picked deliveries (`operations.allowPartialGoodsIssue`) |
| `EWM_AUTO_TASKS` | `true` | Create putaway tasks on goods receipt and picking tasks on picking start (`operations.autoCreateTasks`) |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite (temp file, then rename) |
| `postgres` | Production with a SQL database | One JSONB table `ewm_documents (collection, id, tenant_id, doc)`, created automatically. Uses `psql`; credentials are passed as libpq environment variables, never on the command line |
| `mongodb` | Production with documents | Native vibe.d MongoDB driver over a connection pool. One collection per entity (`ewm_storage_bins`, `ewm_warehouse_tasks`, ...), `_id` = business key. Indexes on `tenantId` are derived from the entity list; `username` has a unique index |

The database stores read each collection once and then serve reads from the cache. Keep `storage.cache=true` for a single instance and set it to `false` when you scale out. If the store is unreachable, `GET /api/v1/health` returns `503`.

---

## Security, sign-in and identity management

- **Local mode:**
  - `POST /api/v1/auth/login` returns an HS256 JWT (`access_token`) with the claims `sub`, `user_name`, `zid` (tenant), `roles`, `scope`, `jti`, `exp`, `iss` and `aud`.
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
| Viewer | Display | Sales, customer service, controlling |
| Warehouse Clerk | Display, Edit | Warehouse workers, receiving and shipping clerks, inventory counters |
| Shift Supervisor | Display, Edit, Approve | Shift and warehouse supervisors (goods issue, inventory differences) |
| Administrator | Display, Edit, Approve, Admin | Platform administrators |

---

## Web UI (tabler.io)

Besides the Fiori 3 / OpenUI5 frontend, the backend serves a server-side rendered UI at
**`http://localhost:8132/ui/`**: [tabler.io](https://tabler.io) styling, [htmx](https://htmx.org) for
live search / sorting / paging, and vibe.d Diet templates from `backend/views/`.

| Page | Route |
|---|---|
| Sign in / sign out | `GET,POST /ui/login`, `POST /ui/logout` |
| Overview (alerts, utilization, KPI tiles, deliveries due for goods issue) | `GET /ui/` |
| List report per entity set (search, status filter, sort, pager) | `GET /ui/<entity-set>` |
| Create | `GET,POST /ui/<entity-set>/new` |
| Object page / change | `GET,POST /ui/<entity-set>/<id>` |
| Delete | `POST /ui/<entity-set>/<id>/delete` |

- **Adapter only:** `presentation/web/` calls the same use cases as the REST API; forms are generated
  from the entity metadata, so new entity fields appear without template changes.
- **Security:** the JWT stays in a server-side session (HttpOnly, SameSite=Strict cookie `ewm.session`),
  is renewed 10 minutes before expiry, and every POST carries a per-session CSRF token. Scopes are
  enforced by the use cases (Viewer: read-only; Edit for create/change/delete).
- **Assets** (Tabler Core 1.0.0, Tabler Icons 3.19.0, HTMX 2.0.4) are embedded from `backend/public/vendor/` and served by the backend on `/ui/assets/`. The Diet web UI needs no CDN, and the CSP only permits same-origin scripts and styles.
- Sessions are in memory: run one instance, or use sticky sessions, when scaling out.

## REST API

The OpenAPI 3 description is at `/api/v1/openapi.json`. Send `Authorization: Bearer <token>` with every call, and `Accept-Language: de` to get German messages.

| Method | Path | Scope |
|--------|------|-------|
| GET | `/api/v1/health`, `/health` | public |
| GET | `/api/v1/auth/config` | public |
| POST | `/api/v1/auth/login` | public |
| POST | `/api/v1/auth/refresh`, `/api/v1/auth/logout`, `/api/v1/auth/password` | authenticated |
| GET | `/api/v1/auth/me` | authenticated |
| GET | `/api/v1/ewm/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/ewm/overview` (alias `/api/v1/ewm/summary`) | Display |
| GET | `/api/v1/ewm/outbound-deliveries/{id}/readiness` | Display |
| GET | `/api/v1/ewm/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET | `/api/v1/ewm/{set}/{id}` | Display |
| POST | `/api/v1/ewm/{set}` | Edit |
| PUT / PATCH | `/api/v1/ewm/{set}/{id}` | Edit (Approve to post goods issue or an inventory count) |
| DELETE | `/api/v1/ewm/{set}/{id}` | Edit |
| GET / POST | `/api/v1/iam/users` | Admin |
| GET / PUT / DELETE | `/api/v1/iam/users/{id}` | Admin |
| GET | `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |

`{set}` is one of `warehouses`, `storage-bins`, `products`, `stock-items`, `handling-units`, `inbound-deliveries`, `outbound-deliveries`, `warehouse-tasks`, `resources`, `physical-inventories`.

The readiness endpoint returns the gate result (here for the demo delivery `OBD-0002`):

```json
{ "ready": false, "allowPartial": false,
  "requested": 30, "picked": 10, "pickedPercent": 33.33,
  "tasks": 2, "openTasks": 1, "handlingUnits": 1, "unpackedHandlingUnits": 1,
  "blockers": ["gate.openTasks", "gate.underPicked", "gate.unpackedHandlingUnits"],
  "warnings": [] }
```

Errors use one shape. A rejected goods issue, for example:

```json
{ "error": { "code": "conflict", "status": 409, "messageKey": "error.goodsIssueGate",
             "message": "Goods issue for delivery 80001240 is not possible yet: the goods issue gate is not passed.",
             "details": [ { "field": "status", "messageKey": "gate.underPicked",
                            "message": "Only 10 of 30 have been picked; partial goods issue is not allowed." } ] } }
```

> **Migration note:** this version replaces the earlier prototype API, which had an `X-Tenant-Id` header, string-typed fields, a `resource-queues` set and `/integrations/...` trigger stubs. The tenant now comes from the JWT (`zid` claim). Resources are the `resources` set, with the queue as a field. Integrations run on status events instead of manual triggers.

---

## Internationalization

| Layer | Files |
|-------|-------|
| Frontend texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_de.properties` (non-ASCII is `\u`-escaped; all three have the same 407 keys) |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_de.properties`, embedded at compile time and parsed with `uim-framework:i18n` |

Users choose the language and theme under **Settings** in the user menu (or on the sign-in page). The themes are SAP Quartz Light or Dark, and High Contrast Black or White. The language is also sent to the backend as `Accept-Language`.

---

## Testing

```bash
cd backend
dub test --config=defaultTest      # unit and use-case tests (23 modules)
./build/uim-ewm-platform-service & # then:
BASE=http://localhost:8132 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 48 HTTP checks
```

The unit tests cover:

- validation (warehouse numbers, weights, quantities, task bins, over-confirmation, reasons), the status state machines, sealed documents, the Approve scope, lifecycle stamps
- the stock ledger (movements, availability, capacity, putaway and FIFO removal strategies) and the goods issue gate
- the end-to-end processes: goods receipt with putaway, picking with FIFO tasks, goods issue, physical inventory with difference posting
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
cf deploy mta_archives/uim-ewm_1.0.0.mtar
```

- The backend runs with the binary buildpack. Build it on a system compatible with `cflinuxfs4` (Ubuntu 22.04, OpenSSL 3).
- The bound services `xsuaa` and `postgresql-db` (or a MongoDB service) are picked up from `VCAP_SERVICES`.
- Assign the role collections `EWM_Viewer`, `EWM_WarehouseClerk`, `EWM_ShiftSupervisor` and `EWM_Administrator` in the BTP cockpit.
- To run the approuter locally:
  1. Fill `approuter/default-env.json` with the values from a service key. The file is git-ignored.
  2. Run `npm install && npm run start:local` in `approuter/`.
  3. Open <http://localhost:5000>.

---

## Reference

Based on the publicly documented capabilities of SAP Extended Warehouse Management. This is an independent implementation and is not affiliated with SAP.
