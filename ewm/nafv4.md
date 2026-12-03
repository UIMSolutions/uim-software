# Extended Warehouse Management Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

This document describes the Extended Warehouse Management (EWM) service using the NAFv4 grid. It covers concept viewpoints (C), service specification (S), logical specification (L), physical resource specification (P) and architecture meta-data (A).

The architecture follows the main process areas of SAP Extended Warehouse Management:

- maintain the warehouse structure (warehouses, storage types, storage bins), product master data and resources
- receive goods: inbound delivery, unloading, goods receipt, putaway
- ship goods: outbound delivery, picking, packing, loading, goods issue
- execute every stock movement as a warehouse task
- keep stock at bin level (quants) with batches, stock types and best-before dates
- count stock (physical inventory) and post differences

Technical detail is in [README.md](README.md); UML models are in [uml.md](uml.md).

---

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture name | UIM Extended Warehouse Management Service |
| Version | 1.0.0 (Fiori 3 redesign, warehouse processes with putaway and FIFO strategies, goods issue gate, identity and access management, JWT, multi-storage) |
| Status (A5) | Implemented. Unit and use-case tests (23 modules), the HTTP smoke test (48 checks, memory store) and the REST walkthrough pass. The PostgreSQL and MongoDB adapters are shared with sibling services and have not been integration-tested in this service |
| Scope | Warehouse structure, product master, bin-level stock, handling units, inbound and outbound processing, warehouse tasks, resources, physical inventory, identity and access management |
| Framework | NAFv4. UML 2 (Mermaid) for L/P detail |
| Owner | UIM Platform |
| Classification | Unclassified reference implementation. Contains demo data only |

### A4 Methodology used

- Clean / hexagonal architecture: the domain stays independent of transport, storage and deployment.
- Single source of truth: annotated entities drive the following:
  - validation and persistence
  - metadata and the OpenAPI document
  - the UI, including its related-object sections
- Business rules as pure domain services: the status policy, the validator, the stock ledger (stock movements and strategies), the goods issue gate and the lifecycle stamps. Rules that span aggregates plug into the generic use case. System postings run on domain events.
- SAP Fiori 3 design guidelines: launchpad, list report, object page, semantic colors, units with quantities, responsiveness, accessibility themes.

### A8 Standards

| Standard | Version | Application |
|----------|---------|-------------|
| HTTP / REST | RFC 9110 | Service interface style |
| JSON | RFC 8259 | Payload and storage document format |
| JSON Web Token / JWS | RFC 7519 / 7515 | Access tokens (HS256 local, RS256 XSUAA) |
| OAuth 2.0 | RFC 6749 | XSUAA sign-in through the SAP approuter |
| PBKDF2 | RFC 8018 | Password hashing (HMAC-SHA256, 100,000 iterations by default) |
| OpenAPI | 3.0.3 | Published API contract (`/api/v1/openapi.json`) |
| BCP 47 / Accept-Language | RFC 5646 / 9110 | Language negotiation (en, de) |
| ISO 8601 / ISO 3166-1 | – | Dates and timestamps / country codes |
| SAP Fiori design (Quartz, Fiori 3) | OpenUI5 1.120 LTS | User interface |
| SAP BTP MTA | 3.2 | Deployment descriptor |
| OCI image / Kubernetes | – | Container deployment (`Dockerfile`, `k8s/`) |
| WCAG | 2.1 AA (target) | High-contrast themes, keyboard operation, semantic status icons |

---

## C - Concept viewpoints

### C1 Capability taxonomy

| Capability | Sub-capability | Realized by |
|------------|----------------|-------------|
| Warehouse Structure | Warehouses | Warehouses with a 4-character warehouse number, plant, address, manager and status (blocked or closed warehouses are frozen) |
| Warehouse Structure | Storage bins | Bins with storage type, section, aisle / stack / level, category (rack, bulk, fixed bin, staging, door), capacity and blocking |
| Master Data | Products | Products with base unit, weight, batch management, shelf life and the preferred putaway storage type |
| Master Data | Resources | Workers, forklifts, reach trucks, picking carts and conveyors with queue, qualification and availability |
| Inventory Management | Bin-level stock | Quants per bin, product and batch with stock type (unrestricted, quality inspection, blocked, in transit) and best-before date |
| Inventory Management | Handling units | Handling units with packaging material, weight and lifecycle (created → packed → stored → loaded → shipped) |
| Inbound Processing | Goods receipt | Inbound deliveries: arrival at the door, unloading, goods receipt within the over-delivery tolerance |
| Inbound Processing | Putaway | Putaway tasks from the door to a bin found by the putaway strategy (storage type, consolidation, capacity) |
| Outbound Processing | Picking | FIFO picking tasks to the staging bin; picking progress on the delivery |
| Outbound Processing | Goods issue gate | Confirmed tasks, complete pick and packed handling units decide the goods issue |
| Warehouse Execution | Warehouse tasks | Putaway, picking, replenishment and internal moves; confirmation posts the stock movement |
| Physical Inventory | Counting | Count documents with book quantity snapshot, count, recount and approved difference posting |
| Situational awareness | Warehouse monitor | Launchpad attention strips (open tasks, overdue deliveries, blocked bins, restricted and expiring stock, counts to post, unavailable resources), bin occupancy, task throughput, outbound deliveries due with gate status |
| Integration | ERP hand-over | Domain events: goods receipt, goods issue and inventory differences to SAP S/4HANA |
| Identity & Access Management | Authentication | Local sign-in (JWT HS256) or SAP XSUAA (JWT RS256) |
| Identity & Access Management | Authorization | Roles → scopes (Display, Edit, Approve, Admin), tenant isolation |
| Identity & Access Management | Accountability | Security audit log, audit trail on every business object, lifecycle stamps |
| User Assistance | Help | Bilingual context-sensitive help (22 topics) and API reference |

### C2 Enterprise vision

The service gives receiving, storage, shipping and inventory teams one consistent view of the warehouse. It shows at any time:

- which stock lies in which bin, in which stock type, and when it expires
- which deliveries are due, overdue or blocked
- which tasks are open and which resources can execute them
- which outbound deliveries are ready for goods issue and what stands in the way

Every stock movement is executed as a confirmed warehouse task, so the book stock follows the physical flow. Hand-over to SAP S/4HANA starts automatically.

| Goal | Measure in this architecture |
|------|------------------------------|
| Accurate stock | Stock changes only through task confirmations, goods receipt, goods issue and posted counts; confirmations need available stock and room in the destination bin |
| Efficient storage | Putaway strategy (preferred storage type, consolidation, capacity); bin occupancy KPI with thresholds |
| First in, first out | Stock removal strategy proposes the oldest unrestricted quants first; expiring stock is flagged |
| Correct shipping | The goods issue gate blocks goods issue while tasks are open, the pick is incomplete or handling units are unpacked |
| Transparency | Launchpad shows open tasks, overdue inbound and outbound deliveries, blocked bins, restricted and expiring stock, counts to post and unavailable resources |
| Process automation | Goods receipt creates putaway tasks, picking start creates picking tasks, confirmations advance the deliveries, goods issue ships the handling units |
| Trust and accountability | Separation of duties (Warehouse Clerk ≠ Shift Supervisor for goods issue and inventory differences); sealed completed documents; stamps for who received, issued, confirmed, counted and posted; lockout, revocable tokens, audit log |
| Usability for international teams | Fiori 3 UI, English and German, high-contrast themes |
| Integration readiness | REST + OpenAPI, XSUAA, VCAP_SERVICES, pluggable storage and integration gateway |

### C3 Capability dependencies

```
Identity & Access Management ──► all capabilities (authentication, scopes, tenant)

Warehouse Structure (warehouse, storage bins) + Master Data (products, resources)
    ├──► Inbound Processing ──► Goods receipt ──► Putaway (strategy) ──┐
    │                                                                   ▼
    ├──► Warehouse Execution (warehouse tasks) ──► Inventory Management (quants, HUs)
    │                                                                   ▲
    ├──► Outbound Processing ──► Picking (FIFO) ──► Goods issue gate ──┘ (goods issue)
    └──► Physical Inventory ──► difference posting ──► Inventory Management
Goods receipt / goods issue / inventory difference ──► Integration (SAP S/4HANA)
```

### C4 Standard processes

| Process | Steps | Roles |
|---------|-------|-------|
| Set up a warehouse | Create warehouse (number, plant, address) → create storage bins (door, staging, rack / bulk with capacity) → create products and resources → activate | Warehouse Clerk, Administrator |
| Receive goods | Inbound delivery planned → arrived at door → unloading → post goods receipt with received quantity (goodsReceiptBy stamped, stock in door bin, putaway task created, S/4HANA trigger) → confirm putaway task → delivery putawayCompleted | Warehouse Clerk |
| Ship goods | Outbound delivery created → start picking (FIFO picking tasks) → confirm picking tasks (delivery picked) → pack handling units → load → post goods issue with passed gate (Approve, goodsIssueBy stamped, stock leaves staging, HUs shipped, S/4HANA trigger) | Warehouse Clerk, Shift Supervisor |
| Move stock | Create internal move or replenishment task between two bins → confirm (stock moved) | Warehouse Clerk |
| Count stock | Create count document (book quantity snapshot) → enter count (countedBy stamped) → recount or post difference with reason (Approve, postedBy stamped, book stock corrected, S/4HANA trigger) | Warehouse Clerk, Shift Supervisor |
| Block a bin | Set bin to blocked for putaway, removal or both with a reason → tasks to or from the bin are rejected → unblock | Warehouse Clerk |
| Onboard a user | Administrator creates user with roles → user signs in → audit event | Administrator |

### C7 Performance parameters

| Parameter | Target / value |
|-----------|----------------|
| Over-delivery tolerance at goods receipt | 10 % (configurable: `operations.overdeliveryTolerance`, `EWM_OVERDELIVERY_TOLERANCE`) |
| Partial goods issue | Off (configurable: `operations.allowPartialGoodsIssue`, `EWM_PARTIAL_GOODS_ISSUE`) |
| Automatic task creation | On (configurable: `operations.autoCreateTasks`, `EWM_AUTO_TASKS`) |
| Bin occupancy on the launchpad | Green below 85 %, orange from 85 %, red from 95 % |
| Expiring stock alert | Best-before date within 30 days |
| Access token lifetime | 60 min (configurable), silent refresh 2 min before expiry |
| Account lockout | 5 failed sign-ins → 15 min (configurable) |
| List page size | Up to 1,000 rows per request; UI table grows by 25 |
| Request body limit | 1 MiB |
| API latency (memory, file, cached database store) | Single-digit milliseconds for reads on a single node; system postings run synchronously within the request |
| Sign-in latency | Dominated by PBKDF2, which is slow on purpose. Tune it with `EWM_PASSWORD_ITERATIONS` |

### C8 Planning assumptions and constraints

| Item | Type | Description |
|------|------|-------------|
| Single service instance per tenant group | Operational | The write-through cache and the in-process event bus assume one writer; disable the cache (`storage.cache=false`) and use an external broker to scale out |
| Database access | Technical | MongoDB through the native vibe.d driver. PostgreSQL through `psql`, which a native driver can replace behind the same port |
| Tenant isolation | Security | Every business object carries `tenantId`; all reads and writes are tenant-scoped |
| Separation of duties | Security | Posting goods issue and inventory differences needs the Approve scope, which the Warehouse Clerk role does not grant |
| Document granularity | Functional | One product per delivery and per count document; multi-item deliveries are modelled as several deliveries |
| Units | Functional | Quantities are kept in one unit per document (default from the product's base unit); no unit-of-measure conversion |
| Strategies | Functional | One putaway strategy (preferred storage type, consolidation, empty bin) and FIFO removal; wave management, slotting, yard management, labor management and value-added services are out of scope |
| Stock types | Functional | Picking and putaway use unrestricted stock only; quality inspection and blocked stock are changed manually |
| Vocabulary | Functional | Terms aligned with SAP EWM concepts |
| External systems | Integration | The integration gateway records triggers. Connecting a real SAP S/4HANA destination is a planned extension |

---

## S - Service specification

### S1 Service taxonomy

| Service | Endpoint prefix | Consumers |
|---------|-----------------|-----------|
| Warehouse Structure | `/api/v1/ewm/warehouses`, `/api/v1/ewm/storage-bins` | Warehouse administrators |
| Product Master | `/api/v1/ewm/products` | Master data team, warehouse clerks |
| Stock | `/api/v1/ewm/stock-items` | Warehouse clerks, inventory controllers, customer service |
| Handling Units | `/api/v1/ewm/handling-units` | Packing and shipping clerks |
| Inbound Processing | `/api/v1/ewm/inbound-deliveries` | Receiving clerks |
| Outbound Processing | `/api/v1/ewm/outbound-deliveries` | Shipping clerks, shift supervisors |
| Goods Issue Readiness | `/api/v1/ewm/outbound-deliveries/{id}/readiness` | Shift supervisors, object page, launchpad |
| Warehouse Execution | `/api/v1/ewm/warehouse-tasks` | Warehouse workers (RF / desktop) |
| Resources | `/api/v1/ewm/resources` | Shift supervisors |
| Physical Inventory | `/api/v1/ewm/physical-inventories` | Inventory counters, shift supervisors |
| Warehouse Overview | `/api/v1/ewm/overview`, `/api/v1/ewm/summary` | Launchpad, dashboards |
| Service Metadata | `/api/v1/ewm/$metadata`, `/api/v1/openapi.json` | UI, integrators |
| Authentication | `/api/v1/auth/*` | All users |
| Identity & Access Management | `/api/v1/iam/*` | Administrators |
| Health and Metrics | `/api/v1/health`, `/api/v1/metrics` | Platform probes, administrators |

### S3 Service interfaces

| Interface | Protocol | Security |
|-----------|----------|----------|
| REST API | HTTPS / JSON, OpenAPI 3 | Bearer JWT; scopes per operation |
| Fiori UI | HTTPS, OpenUI5 | Local sign-in or approuter session (XSUAA) + CSRF token |
| Persistence | `IDocumentStore` port: memory, file, PostgreSQL (JSONB), MongoDB | Credentials from config / VCAP_SERVICES / Kubernetes secrets, never on the command line |
| Integration | `IIntegrationGateway` port (`s4-goods-receipt`, `s4-goods-issue`, `s4-inventory-difference`) | Destination credentials (future) |

### S4 Service functions

Each entity service provides:

- list, with search, status and field filters, sorting and paging
- read, create, change (PUT/PATCH) and delete
- status distribution

All of them enforce authorization, lifecycle rules, derivations, validation, referential integrity, lifecycle stamps and auditing. On top of these:

- The inbound delivery service checks the over-delivery tolerance. On goods receipt it posts stock into the door bin and creates putaway tasks.
- The outbound delivery service creates FIFO picking tasks on picking start and checks the goods issue gate on goods issue. On goods issue it removes the picked stock from the staging bin and ships the handling units.
- The warehouse task service checks bin blocking, resource availability, stock availability and bin capacity. On confirmation it posts the stock movement and advances the delivery.
- The physical inventory service derives the book quantity and posts the difference.
- All services reject changes to objects of a blocked or closed warehouse and references to bins of another warehouse.
- The readiness function returns the gate result, blockers and warnings without changing anything.

### S5 Service states

See the inbound delivery, outbound delivery, warehouse task and physical inventory state machines and the terminal states of the other objects in [uml.md §5](uml.md#5-state-machines).

### S8 Service policies

| Policy | Rule |
|--------|------|
| Authentication | All business endpoints need a valid JWT. Revoked, expired, malformed or foreign-algorithm tokens are rejected |
| Authorization | Display to read; Edit to change; Approve to post goods issue and inventory differences; Admin for identity management and metrics. The Approve check runs before data validation |
| Tenant isolation | Objects of other tenants are invisible (404) |
| Data validity | Annotated rules (required, range, ISO date, country code) plus entity rules: <ul><li>warehouse number of 4 characters (A-Z, 0-9)</li><li>handling unit weight within its maximum</li><li>received quantity required at goods receipt</li><li>picked ≤ requested quantity</li><li>task quantity > 0, with the bins its process type needs, source ≠ destination and confirmed ≤ task quantity</li><li>difference reason required when a count with a difference is posted</li></ul> |
| Unique keys | Warehouse number and product number per tenant; bin code per warehouse |
| Referential integrity | References (`@Ref`) must exist in the same tenant; bins must belong to the document's warehouse |
| Lifecycle | Deliveries, tasks and counts follow their state machines; terminal states are final; confirmed / cancelled tasks and posted / cancelled counts are sealed |
| Warehouse freeze | Objects of a blocked or closed warehouse cannot be created or changed |
| Stock integrity | A task confirmation needs enough unrestricted stock in the source bin and room in the destination bin; bins blocked for putaway or removal and unavailable resources are rejected; batch-managed products need a batch |
| Over-delivery | The received quantity may exceed the expected quantity by at most the tolerance |
| Goods issue gate | An outbound delivery can post goods issue only when all of the following hold: <ul><li>all its warehouse tasks are confirmed</li><li>the requested quantity is picked completely (or partly, if partial goods issue is allowed)</li><li>all its handling units are packed</li></ul> A partial pick and a delivery without handling units are warnings |
| Lifecycle stamps | `goodsReceiptBy/At`, `goodsIssueBy/At`, `confirmedBy/At`, `countedBy/At` and `postedBy/At` are set by the service; `bookQuantity` is a system field |
| Passwords | At least 10 characters, upper and lower case, digits, must not contain the user name |
| Account protection | Lockout after repeated failures; administrators unlock; there is always at least one active administrator |
| Localization | Messages in the negotiated language (en, de), with English as fallback |

---

## L - Logical specification

### L1 Node types

| Node | Description |
|------|-------------|
| User workstation / tablet / RF device | Browser running the Fiori 3 app |
| Approuter (BTP) | Entry point: OAuth2 sign-in, session, CSRF, routing, static UI |
| EWM service | vibe.d backend implementing the services above |
| Identity provider | SAP XSUAA (BTP) or the built-in identity management (local mode) |
| Data store | Memory, file system, PostgreSQL or MongoDB |
| SAP S/4HANA (future) | Receives goods receipts, goods issues and inventory differences |

### L2 Logical scenario

```
Warehouse Clerk ──(Fiori / RF)──► EWM service ──► Data store
   │                                  │
   │  receive, put away, pick, pack,  ├── rules: status policy, warehouse freeze, bins, stock, capacity, tolerance
   │  confirm tasks, count            ├── postings on events: door stock + putaway tasks, FIFO picking tasks,
   │                                  │                       stock moves, goods issue, count differences
Shift Supervisor ──(goods issue / post difference, Approve)──► goods issue gate
   │                                  │
   │                                  ├── domain events ──► Integration gateway ──► SAP S/4HANA (GR, GI, differences)
Administrator ──(IAM)────────────────►│
                                      └── audit ──► Security audit log
```

### L4 Logical activities

| Activity | Input | Output |
|----------|-------|--------|
| Authenticate | Credentials or XSUAA token | Principal (user, tenant, roles, scopes) |
| Maintain business object | Payload + principal | Authorized, derived, validated, stamped, audited object; domain event with previous status |
| Post goods receipt | Inbound delivery status change + received quantity within tolerance | Stock in the door bin, putaway tasks to strategy bins, `goodsReceiptBy`, S/4HANA trigger |
| Create picking tasks | Outbound delivery enters picking | Picking tasks from FIFO bins to the staging bin |
| Confirm task | Task status change + available stock + room in the destination | Stock movement, delivery progress (picked quantity, picked / putawayCompleted), `confirmedBy` |
| Evaluate readiness | Outbound delivery | Requested / picked quantity, picked percent, tasks, open tasks, handling units, unpacked handling units, blockers, warnings, ready flag |
| Post goods issue | Status change + Approve scope + passed gate | Stock leaves the staging bin, handling units shipped, `goodsIssueBy`, S/4HANA trigger |
| Post count | Status change + Approve scope (+ reason for a difference) | Book stock corrected, `postedBy`, S/4HANA trigger for a difference |
| Compute overview | Tenant | Tiles, attention items, bin occupancy, task throughput, next outbound deliveries with readiness |
| Administer identities | User data + Admin scope | User, audit event |

### L5 Logical states

The lifecycles of deliveries, tasks and counts, the terminal states of the other objects, and account states (active → locked → unlocked or inactive). See [uml.md](uml.md).

### L6 Logical sequence

See the sign-in, goods receipt and putaway, picking and goods issue, physical inventory, integration event and approuter sequences in [uml.md §4](uml.md#4-sequence-diagrams).

### L7 Logical information model

| Entity | Key attributes | Relationships |
|--------|----------------|---------------|
| Warehouse | warehouse number, name, plant, address, time zone, manager, status | 1..* all other business objects |
| StorageBin | bin code, storage type, section, aisle / stack / level, category, capacity, status, block reason, last count date | → Warehouse; 0..* StockItem, HandlingUnit |
| Product | product number, name, group, base unit, weight, batch managed, hazardous, shelf life, putaway storage type, status | 0..* StockItem, deliveries, tasks, counts |
| StockItem (quant) | batch, quantity, unit, stock type, goods receipt date, best-before date | → Warehouse, → StorageBin, → Product, → HandlingUnit |
| HandlingUnit | HU number, packaging material, gross / max weight, status | → Warehouse, → StorageBin, → InboundDelivery, → OutboundDelivery |
| InboundDelivery | delivery number, supplier, purchase order, product, batch, expected / received quantity, expected date, carrier, status, goods receipt by/at | → Warehouse, → Product, → StorageBin (door); 0..* WarehouseTask |
| OutboundDelivery | delivery number, customer, sales order, product, requested / picked quantity, planned goods issue date, route, priority, status, goods issue by/at | → Warehouse, → Product, → StorageBin (staging); 0..* WarehouseTask, HandlingUnit |
| WarehouseTask | process type, product, batch, quantity, queue, priority, status, confirmed quantity, confirmed by/at | → Warehouse, → Product, → StorageBin (source, destination), → HandlingUnit, → deliveries, → Resource |
| Resource | name, type, queue, qualification, assigned user, status | → Warehouse; 0..* WarehouseTask |
| PhysicalInventory | batch, book / counted quantity, planned date, counter, difference reason, status, counted / posted by/at | → Warehouse, → StorageBin, → Product |
| User | username, roles, active, lockout data, language | owns Principal |

Every business object carries `id`, `tenantId`, `createdBy`, `createdAt`, `modifiedBy` and `modifiedAt`.

### L8 Logical constraints

The validation, lifecycle, stock and gate rules are listed in S8. Warehouse numbers and product numbers are unique per tenant, bin codes per warehouse, and user names are unique.

---

## P - Physical resource specification

### P1 Resource types

| Resource | Technology |
|----------|------------|
| Backend executable | D (DMD/LDC2), vibe.d 0.10.7 (HTTP, MongoDB driver), uim-framework:i18n 26.12, OpenSSL libcrypto (RS256) |
| Frontend | OpenUI5 1.120 LTS, SAP Quartz (Fiori 3) themes, sap.m / sap.f / sap.ui.layout |
| Approuter | Node.js 20+, @sap/approuter |
| Container | Alpine-based OCI image (`Dockerfile` / `Containerfile`), Kubernetes Deployment, Service, ConfigMap |
| Storage | File system (JSON), PostgreSQL 13+ (JSONB), MongoDB 6+ |
| Identity | SAP XSUAA (BTP) or built-in identity management |

### P2 Resource structure

```
ewm/
├── backend/      vibe.d service (source/uim/platform/ewm/{domain,ports,application,persistence,infrastructure,presentation})
│   ├── config/   default.json
│   ├── data/     i18n/ (embedded), seed/demo.json, store/ (file storage)
│   └── tests/    use-case tests, smoke.sh
├── frontend/     Fiori 3 app (view, controller, model, i18n, localService, test)
├── approuter/    xs-app.json, xs-security.json, package.json
├── k8s/          deployment, service, configmap
├── examples/     seed-data.sh (REST walkthrough with JWT), smoke-test.sh
├── Dockerfile, Containerfile
└── mta.yaml
```

### P3 Resource connectivity

```
┌──────────────────────────── SAP BTP Cloud Foundry ──────────────────────────────────┐
│                                                                                     │
│  Browser ──HTTPS──► ewm-approuter ──HTTPS (JWT forwarded)──► ewm-backend ──┐        │
│                           │                                   │            │        │
│                           └──────── ewm-xsuaa ◄───────────────┤            │        │
│                                                               ▼            ▼        │
│                                                           ewm-db      SAP S/4HANA   │
│                                              (postgresql-db or MongoDB)  (future)   │
└─────────────────────────────────────────────────────────────────────────────────────┘

Stand-alone / container: Browser ──HTTP(S)──► uim-ewm-platform-service :8132 ──► file | PostgreSQL | MongoDB
```

### P4 Resource functions

| Resource | Function |
|----------|----------|
| ApiPipeline | Security headers, CORS, language negotiation, JWT verification, error mapping, metrics |
| JwtTokenService | Issue and verify HS256; verify RS256 (XSUAA); revocation list |
| Pbkdf2PasswordHasher | Salted PBKDF2-HMAC-SHA256 |
| Document stores | <ul><li>Memory</li><li>File (atomic rewrite)</li><li>PostgreSQL (JSONB upsert)</li><li>MongoDB (native driver, `update` command with upsert)</li><li>Write-through cache</li></ul> |
| StockLedger + GoodsIssueGate + WarehouseOperationsUseCase | Cross-aggregate rules, derivations, putaway and FIFO strategies, readiness evaluation, system postings |
| InProcessEventBus + LoggingIntegrationGateway | Domain events with previous status → system postings, S/4HANA triggers |
| Housekeeping worker | Purges expired revocation entries every 10 minutes |

### P7 Data model (physical)

| Store | Layout |
|-------|--------|
| File | `<path>/<collection>.json`: array of documents |
| PostgreSQL | `ewm_documents(collection TEXT, id TEXT, tenant_id TEXT, doc JSONB, updated_at TIMESTAMPTZ, PK(collection,id))`, index `(collection, tenant_id)` |
| MongoDB | Collections `ewm_warehouses`, `ewm_storage_bins`, `ewm_products`, `ewm_stock_items`, `ewm_handling_units`, `ewm_inbound_deliveries`, `ewm_outbound_deliveries`, `ewm_warehouse_tasks`, `ewm_resources`, `ewm_physical_inventories`, `ewm_users`. `_id` is the key. Indexes on `tenantId`, unique index on `username` |

### P8 Resource constraints

| Resource | Specification |
|----------|---------------|
| Backend port | 8132/TCP (`PORT` on Cloud Foundry) |
| Liveness / readiness probe | `GET /api/v1/health` (503 if the store is unavailable) |
| Memory | 256 MB per module on BTP (mta.yaml); 64–256 MiB on Kubernetes |
| Build | Release build with LDC2 on a cflinuxfs4-compatible system (BTP) or Alpine (container) |
| Secrets | <ul><li>`EWM_JWT_SECRET`, the admin password and database URLs come from the environment, VCAP_SERVICES or the Kubernetes secret `ewm-secrets` only.</li><li>`approuter/default-env.json` is git-ignored.</li></ul> |
