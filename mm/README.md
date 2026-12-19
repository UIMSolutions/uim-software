# Materials Management (MM) Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native materials management service for procurement and inventory:

- organization and master data: plants, storage locations, materials (with reorder point and safety stock), vendors
- purchasing info records with agreed net price, lead time and minimum order quantity per vendor and material
- purchase requisitions with release and conversion into purchase orders
- purchase orders with release, receipt tracking and closing
- goods receipts and returns to vendor, posted into unrestricted, quality-inspection or blocked stock, with reversal
- stock per material and storage location, reorder monitoring and stock value

Buyers and warehouse clerks see at any time which deliveries are overdue, which materials must be reordered and which documents wait for a decision.

| Part | Technology | Folder |
|------|------------|--------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 (i18n), hexagonal / clean architecture | [`backend/`](backend/) |
| Frontend | SAP Fiori 3 on OpenUI5 1.120 LTS (theme SAP Quartz) | [`frontend/`](frontend/) |
| Server-side web UI | Diet templates, tabler.io, htmx at `/ui` | [`backend/views/`](backend/views/) |
| Entry point on SAP BTP | SAP approuter with XSUAA | [`approuter/`](approuter/) |
| Deployment | Multi-target application, container image, Kubernetes | [`mta.yaml`](mta.yaml), [`Dockerfile`](Dockerfile), [`k8s/`](k8s/) |

Related documents: [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NATO Architecture Framework v4 views) · [user guide](backend/docs/user-guide.md) · [administration guide](backend/docs/administration.md).

---

## Features

| Area | What you get |
|------|--------------|
| **Business objects** | Plants, storage locations, materials, vendors, purchasing info records, purchase requisitions, purchase orders, goods receipts, stock items |
| **Fiori 3 shell** | <ul><li>**Central search** in the shell bar over all objects the user may display, with suggestions while typing and a grouped result page (`#/search/<text>`)</li><li>**Notifications** (bell with counter, refreshed every minute): overdue deliveries, materials below reorder point, orders and requisitions to release, requisitions to order, stock in quality inspection or blocked, expired info records</li><li>**User menu**: name and roles, direct **language switch EN / DE**, *My Profile* (display name, e-mail, language; roles and authorizations read-only), *Settings* (language, theme), *Change Password*, *Users and Roles* (administrators), *Help*, *Sign Out*</li></ul> |
| **Fiori 3 pages** | <ul><li>Launchpad (procurement and inventory monitor): attention strips; KPI tiles for on-time delivery, open purchase orders and their value, today's goods receipts and returns, stock value; deliveries due with receipt progress; materials below reorder point; tiles grouped as *Master Data*, *Procurement* and *Inventory*</li><li>List reports: search, status filter, sorting, CSV export, deep links such as `#/purchase-orders?status=created`; quantities with unit, amounts with currency</li><li>Object pages: display, edit and create; quick actions (*Release*, *Create Purchase Order*, *Post Goods Receipt*, *Reset*, *Close*, *Cancel*, *Reverse*, *Block*, *Unblock*, *Archive*, *Expire*, ...) with a reason dialog where needed; stock overview per storage location for materials; delivery progress for purchase orders; related objects; value help for references</li><li>Sign-in, help (18 topics, context-sensitive), password change and user administration</li><li>Responsive phone layout, SAP Quartz Light / Dark and High Contrast themes</li></ul> |
| **Procurement processes** | <ul><li>**Requisition → order**: a released requisition is converted with one action (`POST purchase-requisitions/{id}/convert`). The vendor comes from the request, the desired vendor or the only valid info record; price, currency, purchasing organization and delivery date are proposed from the info record and the plant; the net value is calculated. The requisition becomes *converted*; cancelling the order releases it again.</li><li>**Goods receipt**: posts into a storage location of the order's plant and a stock type; material, plant and unit come from the order. The order's received quantity and status (*partiallyReceived*, *received*) follow automatically, the stock item is created or updated. Deliveries may exceed the order only within the over-delivery tolerance.</li><li>**Return to vendor** takes stock back out and reduces the received quantity; **reversal** (with reason) undoes a posting as long as the stock is still there.</li><li>**Closing** an order closes its requisition.</li></ul> |
| **Business rules** | <ul><li>State machines: requisitions *open → released → converted → closed* (cancel before ordering); orders *created → released → partiallyReceived → received → closed* (cancel before the first receipt, reset to created before receipt); goods receipts *posted → reversed*. Terminal states are sealed; postings cannot be changed, only reversed.</li><li>Purchasing decisions need the *Approve* scope (separation of duties): releasing requisitions and orders, closing orders, reversing goods receipts, blocking and archiving vendors.</li><li>Unique keys per tenant: plant code, storage location code per plant, material number, vendor number, requisition, order and document numbers; one stock item per material and storage location.</li><li>Blocked or discontinued materials, blocked vendors, inactive plants and blocked storage locations take no new documents; optionally a valid info record is required for ordering.</li><li>Field rules: positive quantities and prices, safety stock ≤ reorder point, posting date ≥ document date, reversal reason required; stock may not become negative.</li><li>Referential integrity within a tenant; automatic stamps record who released or posted and when.</li></ul> |
| **Integrations** | Domain events fire on real status transitions: goods receipt → `erp-material-document`, reversal → `erp-material-document-reversal`, order release → `vendor-order-transmission`. The default gateway logs each trigger; plug in an HTTP client for SAP S/4HANA or a supplier network. |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs. XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and are revoked on logout or refresh. A deactivated or locked user loses access immediately. |
| **Identity and access management** | <ul><li>Users, roles (Viewer, Warehouse Clerk, Buyer, Purchasing Manager, Administrator) and scopes</li><li>Own profile (`/api/v1/auth/profile`): display name, e-mail and language</li><li>PBKDF2-SHA256 password hashing and a password policy</li><li>Lockout after failed sign-ins; unlock and reset</li><li>A security audit log</li><li>Guards against self-lockout and against removing the last administrator</li></ul> |
| **Help** | Bilingual in-app help: getting started, sign-in, launchpad, search, notifications, list report and object page, master data, requisitions, purchase orders, approvals, goods receipts, stock, roles, identity management, profile and language, settings and API. Every page has a context help button that opens its own topic. The web UI has its own help page. OpenAPI 3 reference. |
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
MM_ADMIN_PASSWORD='Admin12345x' MM_DEMO_PASSWORD='Demo12345xy' dub run --compiler=ldc2
```

Open <http://localhost:8150> for the Fiori app, or <http://localhost:8150/ui/> for the server-side web UI.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `MM_ADMIN_PASSWORD` | Administrator |
| `clerk`, `buyer`, `manager`, `viewer` | value of `MM_DEMO_PASSWORD` | Warehouse Clerk, Buyer, Purchasing Manager, Viewer |

- If you leave out `MM_ADMIN_PASSWORD`, the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `MM_DEMO_PASSWORD` is set.
- Demo business data is loaded from `backend/data/seed/demo.json` into empty stores:
  - 46 records: 3 plants, 5 storage locations, 7 materials, 5 vendors, 5 info records, 5 requisitions, 6 purchase orders, 4 goods receipts and 6 stock items.
  - Two orders are overdue (one partially received), steel sheet and electric motors are below their reorder point, requisition `10001001` is released and ready to be ordered (net value 8,950 EUR), one order waits for release, one stock item is in quality inspection and one vendor is blocked.
  - Set `MM_SEED_DEMO=false` to switch seeding off.

[`examples/seed-data.sh`](examples/seed-data.sh) walks through a complete flow over the REST API: plant, storage location, material, vendor and info record → requisition → release → conversion into a purchase order → release → goods receipt → stock.

```bash
BASE_URL=http://localhost:8150 USER_NAME=manager PASSWORD='Demo12345xy' examples/seed-data.sh
```

### Frontend only (UI5 tooling)

```bash
cd frontend && npm install
npm start          # http://localhost:8080, proxies /api to http://localhost:8150
npm run start:mock # no backend: in-browser mock with data from localService/
npm test           # QUnit tests
```

You can also add `?mock=true` to the URL served by the backend to use the mock.

### Container

```bash
docker build -t uim-platform/mm .            # or: podman build -t uim-platform/mm -f Containerfile .
docker run -p 8150:8150 -e MM_ADMIN_PASSWORD='Admin12345x' -e MM_JWT_SECRET=$(openssl rand -hex 32) uim-platform/mm
```

The image uses the `file` store under `/app/backend/data/store`; mount a volume there to keep data. For Kubernetes, see [`k8s/`](k8s/): a ConfigMap holds the settings, a Secret `mm-secrets` holds the JWT secret, admin password and database URLs, and a PersistentVolumeClaim holds the file store.

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/
├── config/default.json   defaults (port, storage, auth, procurement)
├── data/i18n/            backend messages and web UI texts (en, de), compiled in
├── data/seed/demo.json   demo procurement and stock data
├── views/                Diet templates of the web UI (tabler.io, htmx)
├── tests/                use-case tests, test runner, HTTP smoke test
└── source/uim/platform/mm/
    ├── domain/           entities (with field annotations), types, enumerations, exceptions,
    │                     services (status policy, validator, inventory ledger, lifecycle stamps)
    ├── ports/            repositories, storages, services (token, hasher, audit, clock, ids), usecases,
    │                     messaging (domain events), gateways (integrations)
    ├── application/      usecases (generic CRUD, procurement operations, global search, authentication
    │                     and profile, IAM, overview and notifications),
    │                     services (authorization, references, password policy), dtos (JSON codec, metadata)
    ├── persistence/      storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
    ├── infrastructure/   configuration (config, i18n, clock, ids, seed), security (JWT, PBKDF2, audit),
    │                     logging, monitoring, clients (integration gateway), workers (event bus,
    │                     housekeeping), container (composition root)
    └── presentation/     http (pipeline, controllers, OpenAPI, router), web (SSR with tabler.io and htmx),
                          cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("materials")`, `@Range`, `@DateValue`, `@LongText` and `@System`. Compile-time reflection derives the following from them:
  - validation
  - the JSON codec (HTTP and persistence)
  - `/api/v1/mm/$metadata`
  - the OpenAPI document
  - the Fiori list columns, forms and related-object sections, and the web UI forms
  - the MongoDB indexes

  Adding a field is a one-line change.
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all nine entity sets. They enforce the following in a single place, in this order:
  - authorization and tenant isolation
  - lifecycle rules (allowed transitions, sealed objects, Approve scope)
  - derivations (skipped for sealed objects)
  - validation and references
  - automatic stamps and cross-aggregate rules

  Cross-aggregate rules and derivations plug in through `addRule` and `addDerivation`: unique keys, blocked materials and vendors, released orders, the over-delivery tolerance, info record defaults, stock availability.
- **Inventory logic lives in pure domain services.** `InventoryLedger` derives received quantities and receipt states, stock deltas per movement and stock type, availability and open order quantities. `ProcurementOperationsUseCase` loads the data and uses it for three things:
  - the rules and derivations (defaults from info records and plants, net value, unit and plant from the order)
  - the conversion, stock and launchpad endpoints
  - the system postings, which run on domain events after a change is saved (stock booking, order receipt status, requisition status on order cancellation and closing)
- **One search over all entity sets.** `GlobalSearchUseCase` runs the entity use cases' search for every set the user may display and labels hits from the metadata (number · name).
- **Storage is a document port** (`IDocumentStore`). Repositories map entities to JSON documents, so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys.** The HTTP pipeline maps them to status codes. It returns localized messages with field details in an OData-like error body.
- **Two UIs on the same ports.** The Fiori app uses the REST API; the `/ui` web UI calls the same use cases in-process. Neither contains business rules.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `MM_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-mm-platform-service --check-config`; secrets are masked. Create a password hash for a seed file with `--hash-password`.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `MM_HOST` / `MM_PORT` (`PORT` on CF) | `0.0.0.0` / `8150` | Bind address and port |
| `MM_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `MM_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `MM_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `MM_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `MM_STORAGE_PATH` | `data/store` | Directory of the file store |
| `MM_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `MM_MONGO_URL` (`MONGODB_URI`) / `MM_MONGO_DB` | `mongodb://localhost:27017` / `mm` | MongoDB connection and database |
| `MM_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `MM_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `MM_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production, otherwise tokens become invalid after a restart |
| `MM_JWT_ISSUER` | `uim-mm` | `iss` / `aud` of local tokens |
| `MM_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `MM_PASSWORD_ITERATIONS` | `100000` | PBKDF2 iterations for new hashes |
| `MM_ADMIN_USER` / `MM_ADMIN_PASSWORD` | `admin` / generated | Bootstrap administrator, created when there are no users yet |
| `MM_DEMO_PASSWORD` | – | Creates the demo users `clerk`, `buyer`, `manager` and `viewer` |
| `MM_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |
| `MM_OVERDELIVERY_TOLERANCE` | `10` | Accepted receipt above the ordered quantity, in percent (`procurement.overdeliveryTolerance`) |
| `MM_REQUIRE_RELEASED_REQUISITION` | `true` | Only released requisitions can be converted (`procurement.requireReleasedRequisition`) |
| `MM_REQUIRE_INFO_RECORD` | `false` | A purchase order needs a valid info record for vendor and material (`procurement.requireInfoRecord`) |
| `MM_CLOSE_REQUISITION_WITH_ORDER` | `true` | Closing an order closes its requisition (`procurement.closeRequisitionWithOrder`) |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite (temp file, then rename) |
| `postgres` | Production with a SQL database | One JSONB table `mm_documents (collection, id, tenant_id, doc)`, created automatically. Uses `psql`; credentials are passed as libpq environment variables, never on the command line |
| `mongodb` | Production with documents | Native vibe.d MongoDB driver over a connection pool. One collection per entity (`mm_purchase_orders`, `mm_goods_receipts`, ...), `_id` = business key. Indexes on `tenantId` are derived from the entity list; `username` has a unique index |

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
| Viewer | Display | Controlling, management, auditors | `MM_Viewer` |
| Warehouse Clerk | Display, Edit | Goods receipt, stock keeping | `MM_WarehouseClerk` |
| Buyer | Display, Edit | Operational purchasing | `MM_Buyer` |
| Purchasing Manager | Display, Edit, Approve | Purchasing and warehouse leads | `MM_PurchasingManager` |
| Administrator | Display, Edit, Approve, Admin | Platform administrators | `MM_Administrator` |

---

## Web UI (tabler.io)

Besides the Fiori 3 / OpenUI5 frontend, the backend serves a server-side rendered UI at
**`http://localhost:8150/ui/`**: [tabler.io](https://tabler.io) styling, [htmx](https://htmx.org) for
live search, sorting and paging, and vibe.d Diet templates from `backend/views/`.

| Page | Route |
|---|---|
| Sign in / sign out | `GET,POST /ui/login`, `POST /ui/logout` |
| Dashboard (alerts, procurement KPIs, deliveries due, materials to reorder) | `GET /ui/` |
| Search, notifications, profile (with password change) and settings | `GET /ui/search`, `GET /ui/notifications`, `GET,POST /ui/profile`, `POST /ui/profile/password`, `GET,POST /ui/settings` |
| Help | `GET /ui/help` |
| List report per entity set (search, status filter, sort, pager) | `GET /ui/<entity-set>` |
| Create | `GET,POST /ui/<entity-set>/new` |
| Object page / change | `GET,POST /ui/<entity-set>/<id>` |
| Delete | `POST /ui/<entity-set>/<id>/delete` |

- **Adapter only:** `presentation/web/` calls the same use cases as the REST API; forms are generated
  from the entity metadata, so new entity fields appear without template changes.
- **Language:** English or German, from the user's setting, the browser's `Accept-Language`, or the
  switch in the user menu (`?lang=en|de`, kept in the session).
- **Security:** the JWT stays in a server-side session (HttpOnly, SameSite=Strict cookie `mm.session`),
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
| GET / PUT / PATCH | `/api/v1/auth/profile` (`displayName`, `email`, `language`; PATCH keeps omitted fields) | authenticated (local users) |
| GET | `/api/v1/mm/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/mm/overview` (alias `/api/v1/mm/summary`) | Display |
| GET | `/api/v1/mm/notifications` | Display |
| GET | `/api/v1/mm/search?q=&top=` | Display (per entity set) |
| GET | `/api/v1/mm/materials/{id}/stock` | Display |
| POST | `/api/v1/mm/purchase-requisitions/{id}/convert` (optional body: `vendorId`, `netPrice`, `deliveryDate`, ...) | Edit |
| GET | `/api/v1/mm/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET | `/api/v1/mm/{set}/{id}` | Display |
| POST | `/api/v1/mm/{set}` | Edit |
| PUT / PATCH | `/api/v1/mm/{set}/{id}` | Edit (Approve for purchasing decisions) |
| DELETE | `/api/v1/mm/{set}/{id}` | Edit |
| GET / POST | `/api/v1/iam/users` | Admin |
| GET / PUT / PATCH / DELETE | `/api/v1/iam/users/{id}` | Admin |
| GET | `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |

`{set}` is one of `plants`, `storage-locations`, `materials`, `vendors`, `purchasing-info-records`, `purchase-requisitions`, `purchase-orders`, `goods-receipts`, `stock-items`.

The search groups hits by entity set:

```json
{ "query": "motor", "total": 7,
  "groups": [ { "entitySet": "materials", "icon": "sap-icon://product", "total": 1,
                "items": [ { "id": "MAT-MOTOR", "title": "TG-2000 · Electric motor 1.5 kW", "status": "active" } ] },
              { "entitySet": "vendors", "icon": "sap-icon://supplier", "total": 1,
                "items": [ { "id": "VEN-ELMO", "title": "100004 · ElektroMotoren AG", "status": "active" } ] } ] }
```

Notifications list the exceptions with counts, most severe first:

```json
{ "total": 11, "items": [ { "key": "overdueDeliveries", "count": 2, "severity": "Error", "icon": "sap-icon://lateness",
                            "entitySet": "purchase-orders", "status": "" }, ... ] }
```

Errors use one shape. A receipt above the over-delivery tolerance, for example:

```json
{ "error": { "code": "validation", "status": 400, "messageKey": "error.validation",
             "message": "The data is not valid.",
             "details": [ { "field": "quantity", "messageKey": "validation.overdelivery",
                            "message": "The quantity exceeds the open order quantity plus the over-delivery tolerance (...)." } ] } }
```

---

## Internationalization

| Layer | Files |
|-------|-------|
| Fiori texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_de.properties` (non-ASCII is `\u`-escaped; all three have the same 399 keys) |
| Web UI texts and help | `backend/data/i18n/ui.properties`, `ui_de.properties` |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_de.properties` |

Backend files are embedded at compile time and parsed with `uim-framework:i18n`; the web UI catalog falls back to the message catalog and then to English.

In the Fiori app, users switch the language directly in the user menu (EN / DE; stored in the browser and in the profile) or under **Settings**, and on the sign-in page. The themes are SAP Quartz Light or Dark, and High Contrast Black or White. The language is also sent to the backend as `Accept-Language`. A user's stored language is empty by default, which means "use the browser language".

---

## Testing

```bash
cd backend
dub test --compiler=ldc2          # unit and use-case tests (23 modules)
./build/uim-mm-platform-service & # then, against a fresh start with demo data:
BASE=http://localhost:8150 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 55 HTTP checks
```

The smoke test changes the demo data; restart the service (memory store) before running it again.

The unit tests cover:

- validation (quantities, prices, reorder point and safety stock, dates, reversal reason), the status state machines, sealed postings, the Approve scope, lifecycle stamps
- the inventory ledger (receipt states, stock deltas, availability, open quantities)
- the end-to-end processes: requisition release and conversion with info record defaults, order release, goods receipt and stock booking, over-delivery, return, reversal, order cancellation and closing
- global search, profile changes, notifications and the seed consistency (alerts, conversion values)
- the JSON codec and metadata (object labels)
- the memory, file and cache stores, PostgreSQL URL parsing and quoting
- JWT (HS256 vectors, `alg:none`, malformed tokens, expiry), PBKDF2 (RFC vectors)
- configuration precedence, i18n
- use cases: authorization, tenant isolation, references, unique keys, lockout, IAM guards, password change

Frontend QUnit tests are in `frontend/test/unit/` (formatter and attention catalog). `frontend/localService/` holds the metadata and mock data exported from the demo seed for `?mock=true`.

---

## Deployment on SAP BTP (Cloud Foundry)

```bash
mbt build          # builds the backend (ldc2, release) and copies the Fiori app into approuter/resources
cf deploy mta_archives/uim-mm_1.0.0.mtar
```

- The backend runs with the binary buildpack. Build it on a system compatible with `cflinuxfs4` (Ubuntu 22.04, OpenSSL 3).
- The bound services `xsuaa` and `postgresql-db` (or a MongoDB service) are picked up from `VCAP_SERVICES`.
- Assign the role collections `MM_Viewer`, `MM_WarehouseClerk`, `MM_Buyer`, `MM_PurchasingManager` and `MM_Administrator` in the BTP cockpit.
- To run the approuter locally:
  1. Fill `approuter/default-env.json` with the values from a service key. The file is git-ignored and never deployed.
  2. Run `npm install && npm run start:local` in `approuter/`.
  3. Open <http://localhost:5000>.

---

## Reference

Based on the publicly documented capabilities of materials management systems (procure-to-pay up to the goods receipt, inventory management). This is an independent implementation and is not affiliated with SAP.
