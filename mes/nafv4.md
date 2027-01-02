# Manufacturing Execution System Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

This document describes the Manufacturing Execution System (MES) service using the NAFv4 grid. It covers concept viewpoints (C), service specification (S), logical specification (L), physical resource specification (P) and architecture meta-data (A).

The architecture follows the main process areas of a shop floor MES (ISA-95 level 3):

- maintain work centers (capacity, ideal rate) and materials (shelf life, scrap allowance)
- release production orders to the shop floor and dispatch their operations to work centers
- execute operations and confirm yield, scrap and times
- issue material from batches to orders and create output batches at completion
- trace batches backwards and forwards (genealogy)
- inspect quality, decide on usage, and handle nonconformances
- record downtimes and measure OEE

Technical detail is in [README.md](README.md); UML models are in [uml.md](uml.md).

---

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture name | UIM Manufacturing Execution System Service |
| Version | 1.0.0 (Fiori 3 redesign, production processes with completion gate, production ledger, batch genealogy and OEE, server-side web UI, help, identity and access management, JWT, multi-storage, English and German) |
| Status (A5) | Implemented. Unit and use-case tests (25 modules), the HTTP smoke test (58 checks, memory store), the REST walkthrough in `examples/` and a headless browser check of the Fiori app pass. The PostgreSQL and MongoDB adapters are shared with sibling services and have not been integration-tested in this service |
| Scope | Work centers, materials, production orders, operations, confirmations, material consumption, batches and genealogy, quality inspections, nonconformances, downtimes and OEE, identity and access management |
| Framework | NAFv4. UML 2 (Mermaid) for L/P detail |
| Owner | UIM Platform |
| Classification | Unclassified reference implementation. Contains demo data only |

### A4 Methodology used

- Clean / hexagonal architecture: the domain stays independent of transport, storage and deployment.
- Single source of truth: annotated entities drive the following:
  - validation and persistence
  - metadata and the OpenAPI document
  - both UIs (Fiori and the server-side web UI), including related-object sections
- Business rules as pure domain services: the status policy, the validator, the production ledger (roll-ups, tolerance, OEE), genealogy, the completion gate and the lifecycle stamps. Rules and derivations that span aggregates plug into the generic use case. System postings run on domain events.
- SAP Fiori 3 design guidelines: launchpad, list report, object page, semantic colors, units with quantities, responsiveness, accessibility themes, context help.

### A8 Standards

| Standard | Version | Application |
|----------|---------|-------------|
| ISA-95 / IEC 62264 | Part 3 | Activity model of level 3: production, quality and performance management (scope reference) |
| OEE | ISO 22400-2 (KPI definitions) | Availability × performance × quality per work center and day |
| HTTP / REST | RFC 9110 | Service interface style |
| JSON | RFC 8259 | Payload and storage document format |
| JSON Web Token / JWS | RFC 7519 / 7515 | Access tokens (HS256 local, RS256 XSUAA) |
| OAuth 2.0 | RFC 6749 | XSUAA sign-in through the SAP approuter |
| PBKDF2 | RFC 8018 | Password hashing (HMAC-SHA256, 100,000 iterations by default) |
| OpenAPI | 3.0.3 | Published API contract (`/api/v1/openapi.json`) |
| BCP 47 / Accept-Language | RFC 5646 / 9110 | Language negotiation (en, de) |
| ISO 8601 | – | Dates and timestamps |
| SAP Fiori design (Quartz, Fiori 3) | OpenUI5 1.120 LTS | User interface |
| SAP BTP MTA | 3.2 | Deployment descriptor |
| OCI image / Kubernetes | – | Container deployment (`Dockerfile`, `Containerfile`, `k8s/`) |
| WCAG | 2.1 AA (target) | High-contrast themes, keyboard operation, semantic status icons |

---

## C - Concept viewpoints

### C1 Capability taxonomy

| Capability | Sub-capability | Realized by |
|------------|----------------|-------------|
| Master Data | Work centers | Work center code, plant, category (assembly, machining, processing, packaging, testing), cost center, shifts × hours, ideal rate per hour, responsible, status (maintenance and blocked stop execution) |
| Master Data | Materials | Material number, type (finished, semi-finished, raw, packaging), base unit, batch management, shelf life, scrap allowance, status (blocked and discontinued materials cannot be released) |
| Production Management | Order release | Production orders with material, lead work center, planned quantity and dates, priority; release (Approve) creates a default operation when the order has no routing |
| Production Management | Dispatching | Operations with a four-digit number, work center, planned quantity, setup and run time per unit; start on a released order and an active work center |
| Production Execution | Confirmation | Yield, scrap with reason, labor and machine minutes, final confirmation; roll-up to operation and order; over-confirmation tolerance; reversal (Approve) |
| Production Execution | Hold and resume | Orders and operations on hold with a reason |
| Production Execution | Completion | Completion gate (operations done, yield confirmed, inspections decided, no major nonconformance open); output batch on quality hold; closing (Approve) |
| Material Management | Consumption | Goods issue from released, unexpired batches with enough quantity; reversal (Approve) |
| Material Management | Batches | Batch number per material, quantity, manufacture and expiry date, supplier batch, quality hold, release (Approve), block with reason |
| Traceability | Genealogy | Where-from and where-used over several levels, through consumptions and output batches |
| Quality Management | Inspection | Characteristic, inspection type, target and limits, sample size, measured value, defects, within-tolerance derivation, usage decision (Approve) |
| Quality Management | Nonconformance | Severity, defect code, quantity, disposition (use as is, rework, scrap, return to vendor) with Approve, root cause; opened automatically when an inspection is rejected |
| Performance Management | Downtime | Downtime events with reason (breakdown, setup, material shortage, quality issue, planned maintenance, no operator) and derived duration |
| Performance Management | OEE | Availability, performance, quality and OEE per work center and day; first pass yield; confirmations today |
| Situational awareness | Shop floor monitor | Launchpad attention strips (overdue orders, orders on hold, active operations, inspections to decide, open nonconformances, batches on hold, open downtimes, unavailable work centers), KPI tiles, orders due with readiness |
| Integration | ERP hand-over | Domain events: production confirmations, goods issues, goods receipts and quality notifications to SAP S/4HANA |
| Identity & Access Management | Authentication | Local sign-in (JWT HS256) or SAP XSUAA (JWT RS256) |
| Identity & Access Management | Authorization | Roles → scopes (Display, Edit, Approve, Admin), tenant isolation |
| Identity & Access Management | Accountability | Security audit log, audit trail on every business object, lifecycle stamps |
| User Assistance | Help | Bilingual context-sensitive help (23 topics in the Fiori app, a help page in the web UI) and API reference |

### C2 Enterprise vision

The service gives operators, shift leaders, quality inspectors and production managers one consistent view of the shop floor. It shows at any time:

- which orders are released, running, on hold or overdue, and which work centers they need
- how much good quantity and scrap each operation and order has produced
- which batches went into which product, and where a batch was used
- which inspections wait for a decision and which nonconformances are open
- how well each work center performs (OEE) and where time was lost
- which orders can be completed and what stands in the way

Every quantity on an order comes from posted confirmations, and every batch quantity from posted consumptions, so the books follow the shop floor. Hand-over to SAP S/4HANA starts automatically.

| Goal | Measure in this architecture |
|------|------------------------------|
| Accurate output | Order and operation quantities are derived from posted confirmations only; reversals and deletions take them out again; over-confirmation is limited by a tolerance |
| Complete traceability | Consumptions link input batches to orders, completion creates the output batch, genealogy walks both directions |
| Quality before shipment | Output batches start on quality hold; release needs Approve; a rejected inspection blocks the batch and opens a major nonconformance; open inspections and major nonconformances block completion |
| Efficient equipment | Downtime events with reasons; OEE per work center with availability, performance and quality; unavailable work centers flagged |
| Transparency | Launchpad and web UI dashboard show overdue orders, holds, inspections to decide, open nonconformances, batches on hold, open downtimes and unavailable work centers |
| Process automation | Release creates the default operation, start moves the order to in process, a final confirmation completes the operation, completion creates the output batch, rejection blocks the batch |
| Trust and accountability | Separation of duties (Production Operator ≠ Production Supervisor for release, close, usage decisions, batch release, dispositions and reversals); sealed terminal objects; stamps for who released, started, completed, posted, inspected, decided, dispositioned and closed; lockout, revocable tokens, audit log |
| Usability for international teams | Fiori 3 UI and a lightweight web UI, English and German, high-contrast themes, context help |
| Integration readiness | REST + OpenAPI, XSUAA, VCAP_SERVICES, pluggable storage and integration gateway |

### C3 Capability dependencies

```
Identity & Access Management ──► all capabilities (authentication, scopes, tenant)

Master Data (work centers, materials)
    ├──► Order release ──► Dispatching (operations) ──► Confirmation ──► roll-up ──┐
    │                                                                              ▼
    ├──► Consumption (batches) ──────────────────────────────► Completion gate ──► Output batch
    │          │                                                     ▲                  │
    │          └──────────────► Genealogy ◄──────────────────────────┼──────────────────┘
    ├──► Inspection ──► usage decision ──► (rejected) Nonconformance ┘
    └──► Downtime ──► OEE ◄── Confirmation (yield, scrap)
Confirmation / consumption / completion / rejection ──► Integration (SAP S/4HANA)
```

### C4 Standard processes

| Process | Steps | Roles |
|---------|-------|-------|
| Set up a line | Create work center (code, shifts, hours, ideal rate) → create materials (base unit, shelf life, scrap allowance) → activate | Production Operator, Administrator |
| Release an order | Create order (material, work center, quantity, dates) → release (Approve, releasedBy stamped, default operation 0010 if none) | Production Supervisor |
| Execute an operation | Start operation (startedBy stamped, order in process) → confirm yield and scrap with reason (postedBy stamped, roll-up, S/4HANA trigger) → final confirmation (operation completed) | Production Operator |
| Issue material | Post consumption from a released batch (batch quantity reduced, S/4HANA goods issue) → reverse with reason if wrong (Approve) | Production Operator, Production Supervisor |
| Interrupt production | Put order or operation on hold with reason → record downtime with reason → end downtime (duration derived) → resume | Production Operator |
| Inspect quality | Plan inspection → start → record measured value (withinTolerance derived) → usage decision accepted or rejected (Approve; rejected blocks the batch and opens a nonconformance, S/4HANA quality notification) | Production Operator, Production Supervisor |
| Handle a nonconformance | Review → disposition with root cause (Approve) → close | Production Supervisor |
| Complete an order | Check readiness → complete with passed gate (output batch on quality hold, S/4HANA goods receipt) → release output batch (Approve) → close order (Approve) | Production Operator, Production Supervisor |
| Trace a batch | Open batch → genealogy (where-from, where-used) | Viewer and above |
| Onboard a user | Administrator creates user with roles → user signs in → audit event | Administrator |

### C7 Performance parameters

| Parameter | Target / value |
|-----------|----------------|
| Under-delivery tolerance at completion | 0 % (configurable: `operations.underdeliveryTolerance`, `MES_UNDERDELIVERY_TOLERANCE`) |
| Over-confirmation tolerance per operation | 10 % (configurable: `operations.overconfirmationTolerance`, `MES_OVERCONFIRMATION_TOLERANCE`) |
| Automatic default operation | On (configurable: `operations.autoCreateOperations`, `MES_AUTO_OPERATIONS`) |
| Output batch at completion | On (configurable: `operations.createOutputBatch`, `MES_OUTPUT_BATCH`) |
| Automatic nonconformance on rejection | On (configurable: `operations.autoNonconformance`, `MES_AUTO_NONCONFORMANCE`) |
| Scrap warning | Scrap share above the material's scrap allowance |
| OEE | Planned time = shifts × hours per work center; downtime from downtime events of the day; performance against the ideal rate |
| Access token lifetime | 60 min (configurable), silent refresh 2 min before expiry; web UI session renews 10 min before expiry |
| Account lockout | 5 failed sign-ins → 15 min (configurable) |
| List page size | Up to 1,000 rows per request; UI table grows by 25 |
| Request body limit | 1 MiB |
| API latency (memory, file, cached database store) | Single-digit milliseconds for reads on a single node; system postings run synchronously within the request |
| Sign-in latency | Dominated by PBKDF2, which is slow on purpose. Tune it with `MES_PASSWORD_ITERATIONS` |

### C8 Planning assumptions and constraints

| Item | Type | Description |
|------|------|-------------|
| Single service instance per tenant group | Operational | The write-through cache, the in-process event bus and the in-memory web UI sessions assume one writer; disable the cache (`storage.cache=false`), use an external broker and sticky sessions to scale out |
| Database access | Technical | MongoDB through the native vibe.d driver. PostgreSQL through `psql`, which a native driver can replace behind the same port |
| Tenant isolation | Security | Every business object carries `tenantId`; all reads and writes are tenant-scoped |
| Separation of duties | Security | Release and close, usage decisions, batch release, dispositions and reversals need the Approve scope, which the Production Operator role does not grant |
| Routing | Functional | Operations are created per order (or as a default operation); routings and bills of material as master data are out of scope |
| Order totals | Functional | The order's confirmed quantity is the yield of its highest-numbered non-cancelled operation; scrap is summed over all operations |
| Units | Functional | Quantities are kept in one unit per document (default from the material's base unit); no unit-of-measure conversion |
| Scheduling | Functional | Planned dates are given; finite capacity scheduling, labor management, maintenance orders and SPC charts are out of scope |
| External systems | Integration | The integration gateway records triggers. Connecting a real SAP S/4HANA destination is a planned extension |

---

## S - Service specification

### S1 Service taxonomy

| Service | Endpoint prefix | Consumers |
|---------|-----------------|-----------|
| Work Centers | `/api/v1/mes/work-centers` | Production engineers, supervisors |
| Materials | `/api/v1/mes/materials` | Master data team |
| Production Orders | `/api/v1/mes/production-orders` | Supervisors, planners |
| Completion Readiness | `/api/v1/mes/production-orders/{id}/readiness` | Supervisors, object page, launchpad, web UI dashboard |
| Operations | `/api/v1/mes/operations` | Operators (shop floor terminals) |
| Production Confirmations | `/api/v1/mes/production-confirmations` | Operators |
| Material Consumptions | `/api/v1/mes/material-consumptions` | Operators, material handlers |
| Batches | `/api/v1/mes/batches` | Quality, logistics |
| Batch Genealogy | `/api/v1/mes/batches/{id}/genealogy` | Quality, recall management |
| Quality Inspections | `/api/v1/mes/quality-inspections` | Inspectors, quality supervisors |
| Nonconformances | `/api/v1/mes/nonconformances` | Quality engineers |
| Downtime Events | `/api/v1/mes/downtime-events` | Operators, maintenance |
| Performance (OEE) | `/api/v1/mes/performance` | Production managers, launchpad |
| Shop Floor Overview | `/api/v1/mes/overview`, `/api/v1/mes/summary` | Launchpad, web UI dashboard |
| Service Metadata | `/api/v1/mes/$metadata`, `/api/v1/openapi.json` | UI, integrators |
| Authentication | `/api/v1/auth/*` | All users |
| Identity & Access Management | `/api/v1/iam/*` | Administrators |
| Health and Metrics | `/api/v1/health`, `/api/v1/metrics` | Platform probes, administrators |
| Web UI | `/ui/*` | Users without the Fiori app (shop floor PCs, quick access) |

### S3 Service interfaces

| Interface | Protocol | Security |
|-----------|----------|----------|
| REST API | HTTPS / JSON, OpenAPI 3 | Bearer JWT; scopes per operation |
| Fiori UI | HTTPS, OpenUI5 | Local sign-in or approuter session (XSUAA) + CSRF token |
| Web UI | HTTPS, HTML (Diet, tabler.io, htmx) | Server-side session (HttpOnly, SameSite=Strict) + per-session CSRF token |
| Persistence | `IDocumentStore` port: memory, file, PostgreSQL (JSONB), MongoDB | Credentials from config / VCAP_SERVICES / Kubernetes secrets, never on the command line |
| Integration | `IIntegrationGateway` port (`s4-production-confirmation`, `s4-goods-issue`, `s4-goods-receipt`, `s4-quality-notification`) | Destination credentials (future) |

### S4 Service functions

Each entity service provides:

- list, with search, status and field filters, sorting and paging
- read, create, change (PUT/PATCH) and delete
- status distribution

All of them enforce authorization, lifecycle rules, derivations, validation, referential integrity, lifecycle stamps and auditing. On top of these:

- The production order service checks the material at release and the completion gate at completion. On release it creates the default operation; on completion it creates the output batch.
- The operation service checks the order and the work center at start and moves the order to in process.
- The confirmation service derives order and work center, checks the operation, the order, the work center and the over-confirmation tolerance, and rolls quantities up; a final confirmation completes the operation.
- The consumption service checks the batch (released, unexpired, enough quantity, not the order's own output) and posts the batch quantity.
- The inspection service derives the material and the within-tolerance flag; a rejection blocks the batch and opens a nonconformance.
- The downtime service derives start, end and duration.
- The readiness, genealogy and performance functions return their results without changing anything.

### S5 Service states

See the production order, operation, inspection, nonconformance, posting and downtime state machines and the terminal states of the other objects in [uml.md §5](uml.md#5-state-machines).

### S8 Service policies

| Policy | Rule |
|--------|------|
| Authentication | All business endpoints need a valid JWT (or a web UI session). Revoked, expired, malformed or foreign-algorithm tokens are rejected |
| Authorization | Display to read; Edit to change; Approve for release and close of orders, usage decisions, batch release, dispositions and reversals; Admin for identity management and metrics. A user with Approve but without Edit may change only the status. The Approve check runs before data validation |
| Tenant isolation | Objects of other tenants are invisible (404) |
| Data validity | Annotated rules (required, range, ISO date and date-time) plus entity rules: <ul><li>planned quantity > 0; planned end not before planned start</li><li>operation number of four digits (for example `0010`)</li><li>a hold needs a reason; a block needs a reason; a reversal needs a reason</li><li>a confirmation needs yield or scrap; scrap needs a reason</li><li>consumption quantity > 0</li><li>expiry date not before manufacture date</li><li>upper limit not below lower limit; accepting an out-of-tolerance result needs a deviation reason</li><li>a disposition is required to disposition or close a nonconformance; closing a major or critical one needs a root cause</li><li>a closed downtime needs an end not before its start</li></ul> |
| Unique keys | Work center code, material number and order number per tenant; operation number per order; batch number per material |
| Referential integrity | References (`@Ref`) must exist in the same tenant |
| Lifecycle | Orders, operations, inspections, nonconformances, postings and downtimes follow their state machines; terminal states are final and sealed; derivations are not re-run on sealed objects |
| Execution | No new operations on completed, closed or cancelled orders; operations start only on released or in-process orders and active work centers; confirmations need an active operation and an available work center |
| Over-confirmation | Yield of an operation may exceed its planned quantity by at most the tolerance |
| Batch use | Only released, unexpired batches with enough quantity can be consumed; an order cannot consume its own output batch |
| Completion gate | An order can be completed only when all of the following hold: <ul><li>it has operations and none is open</li><li>yield is confirmed and reaches the planned quantity minus the under-delivery tolerance</li><li>no inspection waits for a usage decision</li><li>no major or critical nonconformance is open</li></ul> Partial delivery within the tolerance, scrap above the allowance, rejected inspections, open minor nonconformances and a missing final inspection are warnings |
| Lifecycle stamps | `releasedBy/At`, `startedBy/At`, `completedBy/At`, `postedBy/At`, `inspectedBy/At`, `decisionBy/At`, `dispositionBy/At` and `closedBy/At` are set by the service; rolled-up quantities, `actualStart/End` and `outputBatchId` are system fields |
| Passwords | At least 10 characters, upper and lower case, digits, must not contain the user name |
| Account protection | Lockout after repeated failures; administrators unlock; there is always at least one active administrator |
| Localization | Messages in the negotiated language (en, de), with English as fallback |

---

## L - Logical specification

### L1 Node types

| Node | Description |
|------|-------------|
| User workstation / shop floor terminal / tablet | Browser running the Fiori 3 app or the web UI |
| Approuter (BTP) | Entry point: OAuth2 sign-in, session, CSRF, routing, static UI |
| MES service | vibe.d backend implementing the services above and the web UI |
| Identity provider | SAP XSUAA (BTP) or the built-in identity management (local mode) |
| Data store | Memory, file system, PostgreSQL or MongoDB |
| SAP S/4HANA (future) | Receives production confirmations, goods issues, goods receipts and quality notifications |

### L2 Logical scenario

```
Production Operator ──(Fiori / web UI)──► MES service ──► Data store
   │                                          │
   │  start operations, confirm yield and     ├── rules: status policy, unique keys, material, work center,
   │  scrap, issue material, record results,  │          tolerance, batch use, completion gate
   │  record downtimes                        ├── postings on events: default operation, order in process,
   │                                          │          roll-up, batch quantities, output batch, rejection
Production Supervisor ──(release, decide, disposition, reverse, close: Approve)──►│
   │                                          ├── domain events ──► Integration gateway ──► SAP S/4HANA
Administrator ──(IAM)────────────────────────►│
                                              └── audit ──► Security audit log
```

### L4 Logical activities

| Activity | Input | Output |
|----------|-------|--------|
| Authenticate | Credentials or XSUAA token | Principal (user, tenant, roles, scopes) |
| Maintain business object | Payload + principal | Authorized, derived, validated, stamped, audited object; domain event with previous status |
| Release order | Status change + Approve + active material | `releasedBy`, default operation 0010 (if none) |
| Start operation | Status change + released order + active work center | `startedBy`, order in process with `actualStart` |
| Post confirmation | Yield / scrap + active operation + tolerance | Operation and order totals, operation completed on final confirmation, S/4HANA trigger |
| Post consumption | Quantity + usable batch | Batch quantity reduced (consumed at zero), S/4HANA goods issue |
| Evaluate readiness | Production order | Planned / confirmed quantity, operations, scrap, inspections, nonconformances, blockers, warnings, ready flag |
| Complete order | Status change + passed gate | `actualEnd`, output batch on quality hold, S/4HANA goods receipt |
| Decide usage | Status change + Approve | `decisionBy`; when rejected: batch blocked, major nonconformance, S/4HANA quality notification |
| Trace batch | Batch | Where-from and where-used nodes with level and quantity |
| Compute performance | Tenant + day | Availability, performance, quality, OEE per work center and in total |
| Compute overview | Tenant | Tiles, attention items, today's performance, next orders with readiness |
| Administer identities | User data + Admin scope | User, audit event |

### L5 Logical states

The lifecycles of orders, operations, inspections, nonconformances, postings and downtimes, the terminal states of the other objects, and account states (active → locked → unlocked or inactive). See [uml.md](uml.md).

### L6 Logical sequence

See the sign-in, release and execution, consumption and completion, quality, integration event and approuter sequences in [uml.md §4](uml.md#4-sequence-diagrams).

### L7 Logical information model

| Entity | Key attributes | Relationships |
|--------|----------------|---------------|
| WorkCenter | code, name, plant, category, cost center, hours per shift, shifts per day, ideal rate, responsible, status | 0..* Operation, ProductionOrder, DowntimeEvent |
| Material | material number, name, type, group, base unit, batch managed, shelf life, scrap allowance, status | 0..* ProductionOrder, Batch |
| ProductionOrder | order number, planned quantity and dates, priority, confirmed / scrap quantity, hold reason, actual start / end, released by/at, status | → Material, → WorkCenter, → Batch (output); 0..* Operation, MaterialConsumption, QualityInspection |
| Operation | operation number, name, planned / confirmed / scrap quantity, setup and run time, instructions, hold reason, started / completed by/at, status | → ProductionOrder, → WorkCenter; 0..* ProductionConfirmation |
| ProductionConfirmation | yield, scrap, scrap reason, labor / machine minutes, final flag, posted by/at, reversal reason, status | → Operation, → ProductionOrder, → WorkCenter |
| MaterialConsumption | quantity, unit, posted by/at, reversal reason, status | → ProductionOrder, → Operation, → Batch, → Material |
| Batch | batch number, quantity, manufacture / expiry date, supplier, supplier batch, block reason, released by/at, status | → Material, → ProductionOrder (producing order) |
| QualityInspection | characteristic, type, target and limits, sample size, measured value, defects, within tolerance, deviation reason, inspected / decision by/at, status | → ProductionOrder, → Operation, → Batch, → Material |
| Nonconformance | title, severity, defect code, quantity, disposition, root cause, assigned to, disposition / closed by/at, status | → ProductionOrder, → Operation, → WorkCenter, → Material, → Batch, → QualityInspection |
| DowntimeEvent | reason, started / ended at, duration, description, status | → WorkCenter, → ProductionOrder |
| User | username, roles, active, lockout data, language (empty = browser language) | owns Principal |

Every business object carries `id`, `tenantId`, `createdBy`, `createdAt`, `modifiedBy` and `modifiedAt`.

### L8 Logical constraints

The validation, lifecycle, execution, batch and gate rules are listed in S8. Work center codes, material numbers and order numbers are unique per tenant, operation numbers per order, batch numbers per material, and user names are unique.

---

## P - Physical resource specification

### P1 Resource types

| Resource | Technology |
|----------|------------|
| Backend executable | D (DMD/LDC2), vibe.d 0.10.7 (HTTP, Diet templates, sessions, MongoDB driver), uim-framework:i18n 26.12, OpenSSL libcrypto (RS256) |
| Fiori frontend | OpenUI5 1.120 LTS, SAP Quartz (Fiori 3) themes, sap.m / sap.f / sap.ui.layout |
| Web UI assets | tabler core 1.0.0, tabler icons 3.19.0, htmx 2.0.4 (vendored and embedded; same-origin HTTP routes) |
| Approuter | Node.js 20+, @sap/approuter |
| Container | Alpine-based OCI image (`Dockerfile` / `Containerfile`), Kubernetes Deployment, Service, ConfigMap, PersistentVolumeClaim |
| Storage | File system (JSON), PostgreSQL 13+ (JSONB), MongoDB 6+ |
| Identity | SAP XSUAA (BTP) or built-in identity management |

### P2 Resource structure

```
mes/
├── backend/      vibe.d service (source/uim/platform/mes/{domain,ports,application,persistence,infrastructure,presentation})
│   ├── config/   default.json
│   ├── data/     i18n/ (embedded), seed/demo.json, store/ (file storage)
│   ├── views/    Diet templates of the web UI (embedded)
│   └── tests/    use-case tests, smoke.sh
├── frontend/     Fiori 3 app (view, controller, model, i18n, localService, test)
├── approuter/    xs-app.json, xs-security.json, package.json (default-env.json local only, git-ignored)
├── k8s/          deployment (+ PVC), service, configmap
├── examples/     seed-data.sh (REST walkthrough with JWT), smoke-test.sh
├── Dockerfile, Containerfile
└── mta.yaml
```

### P3 Resource connectivity

```
┌──────────────────────────── SAP BTP Cloud Foundry ──────────────────────────────────┐
│                                                                                     │
│  Browser ──HTTPS──► mes-approuter ──HTTPS (JWT forwarded)──► mes-backend ──┐        │
│                           │                                   │            │        │
│                           └──────── mes-xsuaa ◄───────────────┤            │        │
│                                                               ▼            ▼        │
│                                                           mes-db      SAP S/4HANA   │
│                                              (postgresql-db or MongoDB)  (future)   │
└─────────────────────────────────────────────────────────────────────────────────────┘

Stand-alone / container: Browser ──HTTP(S)──► uim-mes-platform-service :8132 (/api, /ui, Fiori) ──► file | PostgreSQL | MongoDB
```

### P4 Resource functions

| Resource | Function |
|----------|----------|
| ApiPipeline | Security headers, CORS, language negotiation, JWT verification, error mapping, metrics |
| WebController | Server-side pages, session, CSRF, language switch, translation of labels, values and messages |
| JwtTokenService | Issue and verify HS256; verify RS256 (XSUAA); revocation list |
| Pbkdf2PasswordHasher | Salted PBKDF2-HMAC-SHA256 |
| Document stores | <ul><li>Memory</li><li>File (atomic rewrite)</li><li>PostgreSQL (JSONB upsert)</li><li>MongoDB (native driver, `update` command with upsert)</li><li>Write-through cache</li></ul> |
| ProductionLedger + Genealogy + CompletionGate + ProductionOperationsUseCase | Cross-aggregate rules, derivations, roll-ups, OEE, genealogy, readiness evaluation, system postings |
| InProcessEventBus + LoggingIntegrationGateway | Domain events with previous status → system postings, S/4HANA triggers |
| Housekeeping worker | Purges expired revocation entries every 10 minutes |

### P7 Data model (physical)

| Store | Layout |
|-------|--------|
| File | `<path>/<collection>.json`: array of documents |
| PostgreSQL | `mes_documents(collection TEXT, id TEXT, tenant_id TEXT, doc JSONB, updated_at TIMESTAMPTZ, PK(collection,id))`, index `(collection, tenant_id)` |
| MongoDB | Collections `mes_work_centers`, `mes_materials`, `mes_production_orders`, `mes_operations`, `mes_production_confirmations`, `mes_material_consumptions`, `mes_batches`, `mes_quality_inspections`, `mes_nonconformances`, `mes_downtime_events`, `mes_users`. `_id` is the key. Indexes on `tenantId`, unique index on `username` |

### P8 Resource constraints

| Resource | Specification |
|----------|---------------|
| Backend port | 8132/TCP (`PORT` on Cloud Foundry) |
| Liveness / readiness probe | `GET /health` / `GET /api/v1/health` (503 if the store is unavailable) |
| Memory | 256 MB per module on BTP (mta.yaml); 64–256 MiB on Kubernetes |
| Build | Release build with LDC2 on a cflinuxfs4-compatible system (BTP) or Alpine (container); `data/i18n` and `views` are compiled in |
| Secrets | <ul><li>`MES_JWT_SECRET`, the admin password and database URLs come from the environment, VCAP_SERVICES or the Kubernetes secret `mes-secrets` only.</li><li>`approuter/default-env.json` is git-ignored and never deployed.</li></ul> |
