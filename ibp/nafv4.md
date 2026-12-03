# Integrated Business Planning Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

This document describes the Integrated Business Planning (IBP) service using the NAFv4 grid. It covers concept viewpoints (C), service specification (S), logical specification (L), physical resource specification (P) and architecture meta-data (A).

The architecture follows the main process areas of SAP Integrated Business Planning:

- maintain the planning model (planning areas, time buckets, horizon)
- run the monthly sales and operations planning (S&OP) cycle up to the executive sign-off
- plan demand (statistical, sales and consensus forecast), supply (against capacity) and inventory (safety and target stock)
- confirm customer orders against constrained supply (response planning)
- simulate what-if scenarios and adopt the best one
- clarify planning topics with internal teams, suppliers and customers

Technical detail is in [README.md](README.md); UML models are in [uml.md](uml.md).

---

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture name | UIM Integrated Business Planning Service |
| Version | 1.0.0 (Fiori 3 redesign, S&OP consensus gate, identity and access management, JWT, multi-storage) |
| Status (A5) | Implemented. Unit, use-case, HTTP smoke (memory, file, MongoDB) and browser tests pass. The PostgreSQL adapter has not yet been integration-tested |
| Scope | Planning model, S&OP process, demand, supply and inventory planning, order response, scenario simulation, collaboration, identity and access management |
| Framework | NAFv4. UML 2 (Mermaid) for L/P detail |
| Owner | UIM Platform |
| Classification | Unclassified reference implementation. Contains demo data only |

### A4 Methodology used

- Clean / hexagonal architecture: the domain stays independent of transport, storage and deployment.
- Single source of truth: annotated entities drive the following:
  - validation and persistence
  - metadata and the OpenAPI document
  - the UI, including its related-object sections
- Business rules as pure domain services: the status policy, the consensus gate and the lifecycle stamps. Rules that span aggregates plug into the generic use case.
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
| ISO 8601 / ISO 4217 | – | Dates, periods (YYYY-MM) and timestamps / currency codes |
| SAP Fiori design (Quartz, Fiori 3) | OpenUI5 1.120 LTS | User interface |
| SAP BTP MTA | 3.2 | Deployment descriptor |
| OCI image / Kubernetes | – | Container deployment (`Dockerfile`, `k8s/`) |
| WCAG | 2.1 AA (target) | High-contrast themes, keyboard operation, semantic status icons |

---

## C - Concept viewpoints

### C1 Capability taxonomy

| Capability | Sub-capability | Realized by |
|------------|----------------|-------------|
| Planning Model | Planning areas | Planning areas with time bucket, base unit, currency, horizon and lock |
| Sales & Operations Planning | S&OP cycle | Monthly cycles per planning area: product, demand and supply review, reconciliation, executive review |
| Sales & Operations Planning | Consensus gate | Approved demand, supply coverage and decided collaboration topics decide the sign-off |
| Demand Planning | Forecasting and consensus | Demand plans with statistical forecast, sales forecast, consensus quantity and forecast accuracy |
| Supply Planning | Supply and capacity | Supply plans by production, procurement, transfer or subcontracting, with capacity check |
| Inventory Planning | Stock targets | Inventory plans with safety stock, reorder point, target stock, projected stock and service level |
| Response Planning | Order confirmation | Order response with requested and confirmed quantity and date (full, partial, rejected) |
| Scenario Planning | What-if simulation | Scenarios with demand and supply change, revenue and service-level impact; adoption by sign-off |
| Collaboration | Partner collaboration | Workspaces with internal teams, suppliers, customers and logistics partners, closed with a decision |
| Situational awareness | Planning cockpit | Launchpad attention strips, open S&OP cycles with gate status, forecast-accuracy KPI |
| Integration | Execution and analytics hand-over | Domain events: plan release to SAP S/4HANA, order confirmations, scenario publication to analytics |
| Identity & Access Management | Authentication | Local sign-in (JWT HS256) or SAP XSUAA (JWT RS256) |
| Identity & Access Management | Authorization | Roles → scopes (Display, Edit, Approve, Admin), tenant isolation |
| Identity & Access Management | Accountability | Security audit log, audit trail on every business object, lifecycle stamps |
| User Assistance | Help | Bilingual context-sensitive help (19 topics) and API reference |

### C2 Enterprise vision

The service gives sales, demand planning, supply planning and management one shared plan per month. It shows at any time:

- what the agreed (consensus) demand is
- whether supply and capacity can cover it
- where stock is at risk and which orders cannot be confirmed
- which decisions are still open before the executive sign-off

It enforces that only reviewed and approved plans are released to execution. Hand-over to SAP S/4HANA and analytics starts automatically.

| Goal | Measure in this architecture |
|------|------------------------------|
| One agreed plan | The consensus gate blocks the sign-off while demand plans are unapproved, supply covers less than the minimum or collaboration topics are undecided |
| Feasible supply | Supply counts only up to the available capacity; overloads are shown as warnings; supply plans are signed off only for approved demand |
| Service level | Stock below safety stock is flagged on the launchpad, in lists and in the gate; order confirmations never exceed the request |
| Transparency | Launchpad shows capacity overloads, stock risks, overdue orders, plans awaiting approval, scenarios awaiting a decision and overdue topics |
| Process automation | Sign-off releases the approved plans of the cycle; events hand plans, order confirmations and adopted scenarios over to execution and analytics |
| Trust and accountability | Separation of duties (Planner ≠ Planning Manager), stamps for who approved, signed off, adopted and confirmed; lockout, revocable tokens, audit log |
| Usability for international teams | Fiori 3 UI, English and German, high-contrast themes |
| Integration readiness | REST + OpenAPI, XSUAA, VCAP_SERVICES, pluggable storage and integration gateway |

### C3 Capability dependencies

```
Identity & Access Management ──► all capabilities (authentication, scopes, tenant)

Planning Model (planning area)
    ├──► Sales & Operations Planning (S&OP cycle)
    │         └──► Consensus Gate ◄──────────────────────────────┐
    ├──► Demand Planning ──► Supply Planning ──► Response Planning │
    │         │                   │                               │
    │         └───────────────────┴──► Consensus Gate ────────────┤
    ├──► Inventory Planning ──► Consensus Gate (warnings) ────────┤
    ├──► Scenario Planning (base demand plan)                     │
    └──► Collaboration ──► Consensus Gate ────────────────────────┘
S&OP sign-off ──► Integration (plan release to SAP S/4HANA)
Order confirmation ──► Integration (sales order)
Scenario adoption ──► Integration (analytics)
```

### C4 Standard processes

| Process | Steps | Roles |
|---------|-------|-------|
| Set up a planning area | Create area (time bucket, unit, currency, horizon) → activate → lock for period-end close → reactivate or retire | Planner |
| Run an S&OP cycle | Product review → demand review → supply review → reconciliation → executive review (one step at a time; send back possible) → sign-off with passed consensus gate → approved plans released | Planner, Planning Manager |
| Plan demand | Create demand plan for product/location/period → enter forecasts and consensus → submit → approve (approvedBy stamped) → release | Planner, Planning Manager |
| Plan supply | Create supply plan for a demand plan → planned quantity and capacity → submit → approve (demand plan must be approved) → release | Planner, Planning Manager |
| Plan inventory | Set safety, reorder and target stock → monitor projected stock against safety stock → approve | Planner, Planning Manager |
| Confirm an order | Order open → simulate → confirm in full / partially (confirmedBy, date stamped) or reject → release (S/4HANA confirmation) | Planner |
| Evaluate a scenario | Draft → simulate (simulatedAt) → submit for review → adopt (Approve, adoptedBy, analytics sync) or discard | Planner, Planning Manager |
| Collaborate | Open workspace with partner → discussion → record decision → agree (resolvedAt) → close | Planner |
| Onboard a user | Administrator creates user with roles → user signs in → audit event | Administrator |

### C7 Performance parameters

| Parameter | Target / value |
|-----------|----------------|
| Consensus gate minimum supply coverage | 95 % (configurable: `planning.minSupplyCoverage`, `IBP_MIN_SUPPLY_COVERAGE`) |
| Forecast accuracy target on the launchpad | 85 % (green above, orange within 15 points, red below) |
| Access token lifetime | 60 min (configurable), silent refresh 2 min before expiry |
| Account lockout | 5 failed sign-ins → 15 min (configurable) |
| List page size | Up to 1,000 rows per request; UI table grows by 25 |
| Request body limit | 1 MiB |
| API latency (memory, file, cached database store) | Single-digit milliseconds for reads on a single node |
| Sign-in latency | Dominated by PBKDF2, which is slow on purpose. Tune it with `IBP_PASSWORD_ITERATIONS` |

### C8 Planning assumptions and constraints

| Item | Type | Description |
|------|------|-------------|
| Single service instance per tenant group | Operational | The write-through cache assumes one writer; disable it (`storage.cache=false`) to scale out |
| Database access | Technical | MongoDB through the native vibe.d driver. PostgreSQL through `psql`, which a native driver can replace behind the same port |
| Tenant isolation | Security | Every business object carries `tenantId`; all reads and writes are tenant-scoped |
| Separation of duties | Security | Approving plans, adopting scenarios and signing off cycles need the Approve scope, which the Planner role does not grant |
| Gate scope | Functional | A cycle's readiness counts its demand plans, the supply plans of those demand plans, the inventory plans of its planning area and its workspaces |
| Aggregation level | Functional | Quantities are planned per product, location and period in one unit per plan; no unit conversion or time disaggregation (key figure calculation of SAP IBP is out of scope) |
| Statistical forecasting | Functional | Statistical forecast and forecast accuracy are inputs; the forecasting algorithms themselves are out of scope |
| Vocabulary | Functional | Terms aligned with SAP IBP concepts |
| External systems | Integration | The integration gateway records triggers. Connecting real SAP S/4HANA and analytics destinations is a planned extension |

---

## S - Service specification

### S1 Service taxonomy

| Service | Endpoint prefix | Consumers |
|---------|-----------------|-----------|
| Planning Model | `/api/v1/ibp/planning-areas` | Planning administrators |
| S&OP Process | `/api/v1/ibp/sop-cycles` | S&OP process owner, management |
| S&OP Readiness | `/api/v1/ibp/sop-cycles/{id}/readiness` | Planning managers, object page |
| Demand Planning | `/api/v1/ibp/demand-plans` | Demand planners, sales |
| Supply Planning | `/api/v1/ibp/supply-plans` | Supply and production planners |
| Inventory Planning | `/api/v1/ibp/inventory-plans` | Inventory planners |
| Response Planning | `/api/v1/ibp/response-plans` | Order desk, customer service |
| Scenario Planning | `/api/v1/ibp/scenarios` | Planners, finance |
| Collaboration | `/api/v1/ibp/workspaces` | Planners, partners (through planners) |
| Planning Overview | `/api/v1/ibp/overview`, `/api/v1/ibp/summary` | Launchpad, dashboards |
| Service Metadata | `/api/v1/ibp/$metadata`, `/api/v1/openapi.json` | UI, integrators |
| Authentication | `/api/v1/auth/*` | All users |
| Identity & Access Management | `/api/v1/iam/*` | Administrators |
| Health and Metrics | `/api/v1/health`, `/api/v1/metrics` | Platform probes, administrators |

### S3 Service interfaces

| Interface | Protocol | Security |
|-----------|----------|----------|
| REST API | HTTPS / JSON, OpenAPI 3 | Bearer JWT; scopes per operation |
| Fiori UI | HTTPS, OpenUI5 | Local sign-in or approuter session (XSUAA) + CSRF token |
| Persistence | `IDocumentStore` port: memory, file, PostgreSQL (JSONB), MongoDB | Credentials from config / VCAP_SERVICES / Kubernetes secrets, never on the command line |
| Integration | `IIntegrationGateway` port (`s4-plan-release`, `s4-demand-release`, `s4-order-confirmation`, `analytics-sync`) | Destination credentials (future) |

### S4 Service functions

Each entity service provides:

- list, with search, status and field filters, sorting and paging
- read, create, change (PUT/PATCH) and delete
- status distribution

All of them enforce authorization, lifecycle rules, validation, referential integrity, lifecycle stamps and auditing. On top of these:

- The S&OP cycle service checks the consensus gate on sign-off.
- The supply plan service checks that the demand plan is approved before sign-off or release.
- All plan services reject changes in locked or retired planning areas.
- The readiness function returns the gate result, blockers and warnings without changing anything.

### S5 Service states

See the S&OP cycle, plan and scenario state machines and the terminal states of the other objects in [uml.md §5](uml.md#5-state-machines).

### S8 Service policies

| Policy | Rule |
|--------|------|
| Authentication | All business endpoints need a valid JWT. Revoked, expired, malformed or foreign-algorithm tokens are rejected |
| Authorization | Display to read; Edit to change; Approve to approve plans, adopt scenarios and sign off S&OP cycles; Admin for identity management and metrics. The Approve check runs before data validation |
| Tenant isolation | Objects of other tenants are invisible (404) |
| Data validity | Annotated rules (required, range, ISO date, currency code) plus entity rules: period and horizon end ≥ start, period YYYY-MM, consensus > 0 for approved demand, safety stock ≤ target stock, confirmed ≤ requested quantity and matching the confirmation status, decision before a workspace is agreed or closed |
| Referential integrity | References (`@Ref`) must exist in the same tenant |
| Lifecycle | S&OP cycles, plans and scenarios follow their state machines; terminal states are final |
| Consensus gate | A cycle can be signed off only when all of the following hold: <ul><li>it has demand plans</li><li>all of them are approved or released</li><li>capacity-limited supply covers at least the minimum share of consensus demand</li><li>no workspace of the cycle is open or in discussion</li></ul> Capacity overloads and stock risks are warnings |
| Supply sign-off gate | A supply plan can be approved or released only for an approved or released demand plan |
| Planning-area lock | Plans of a locked or retired planning area cannot be created or changed |
| Lifecycle stamps | `approvedBy`, `approvedAt`, `signedOffBy`, `signedOffAt`, `simulatedAt`, `adoptedBy`, `confirmedBy`, `confirmedDate` and `resolvedAt` are set by the service |
| Passwords | At least 10 characters, upper and lower case, digits, must not contain the user name |
| Account protection | Lockout after repeated failures; administrators unlock; there is always at least one active administrator |
| Localization | Messages in the negotiated language (en, de), with English as fallback |

---

## L - Logical specification

### L1 Node types

| Node | Description |
|------|-------------|
| User workstation / tablet | Browser running the Fiori 3 app |
| Approuter (BTP) | Entry point: OAuth2 sign-in, session, CSRF, routing, static UI |
| IBP service | vibe.d backend implementing the services above |
| Identity provider | SAP XSUAA (BTP) or the built-in identity management (local mode) |
| Data store | Memory, file system, PostgreSQL or MongoDB |
| SAP S/4HANA (future) | Receives released plans and order confirmations |
| Analytics (future) | Receives adopted scenarios |

### L2 Logical scenario

```
Planner ──(Fiori)──► IBP service ──► Data store
   │                     │
Planning Manager ──(approve / adopt / sign off)─►│── consensus gate / supply gate / area lock
   │                     │
   │                     ├── domain events ──► Integration gateway ──► SAP S/4HANA (plans, order confirmations)
   │                     │                                         └──► Analytics (scenarios)
Administrator ──(IAM)───►│
Sales / partners ──(through planners, workspaces)
                         └── audit ──► Security audit log
```

### L4 Logical activities

| Activity | Input | Output |
|----------|-------|--------|
| Authenticate | Credentials or XSUAA token | Principal (user, tenant, roles, scopes) |
| Maintain business object | Payload + principal | Authorized, validated, stamped, audited object; domain event with previous status |
| Evaluate readiness | S&OP cycle | Demand plans approved, demand and supply totals, coverage, overloads, stock risks, open topics, blockers, warnings, ready flag |
| Sign off cycle | Status change + Approve scope + passed gate | Closed cycle with `signedOffBy`; approved plans released; S/4HANA trigger |
| Approve plan | Status change + Approve scope (+ approved demand for supply plans) | Approved plan with `approvedBy`, `approvedAt` |
| Confirm order | Order + confirmed quantity | Confirmed / partially confirmed order with `confirmedBy`, date; S/4HANA trigger |
| Adopt scenario | Status change + Approve scope | Adopted scenario with `adoptedBy`; analytics trigger |
| Compute overview | Tenant | Tiles, attention items, forecast accuracy, open cycles with readiness |
| Administer identities | User data + Admin scope | User, audit event |

### L5 Logical states

S&OP cycle, plan and scenario lifecycles, the terminal states of the other objects, and account states (active → locked → unlocked or inactive). See [uml.md](uml.md).

### L6 Logical sequence

See the sign-in, S&OP sign-off, supply sign-off, integration event and approuter sequences in [uml.md §4](uml.md#4-sequence-diagrams).

### L7 Logical information model

| Entity | Key attributes | Relationships |
|--------|----------------|---------------|
| PlanningArea | code, name, status, time bucket, owner, base unit, currency, horizon | 1..* all other business objects |
| SopCycle | name, period, step, owner, executive meeting, decisions, signed off by/at | → PlanningArea; 0..* DemandPlan, Workspace |
| DemandPlan | name, product, location, region, period, statistical / sales forecast, consensus, unit, accuracy, status, approved by/at | → PlanningArea, → SopCycle; 0..* SupplyPlan, Scenario |
| SupplyPlan | name, product, location, supply type, period, planned quantity, capacity, status | → PlanningArea, → DemandPlan; 0..* ResponsePlan |
| InventoryPlan | name, product, location, safety / reorder / target / projected stock, service level, status | → PlanningArea |
| ResponsePlan | order, customer, product, requested / confirmed quantity and date, priority, status, confirmed by | → PlanningArea, → SupplyPlan |
| Scenario | name, assumptions, demand / supply change, revenue impact + currency, projected service level, status, simulated at, adopted by | → PlanningArea, → DemandPlan (base) |
| Workspace | title, partner type, partner, participants, topic, decision, due date, status, resolved at | → PlanningArea, → SopCycle |
| User | username, roles, active, lockout data, language | owns Principal |

Every business object carries `id`, `tenantId`, `createdBy`, `createdAt`, `modifiedBy` and `modifiedAt`.

### L8 Logical constraints

The validation, lifecycle and gate rules are listed in S8. Business keys are unique per collection, and user names are unique.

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
ibp/
├── backend/      vibe.d service (source/uim/platform/ibp/{domain,ports,application,persistence,infrastructure,presentation})
│   ├── config/   default.json
│   ├── data/     i18n/ (embedded), seed/demo.json, store/ (file storage)
│   └── tests/    use-case tests, smoke.sh
├── frontend/     Fiori 3 app (view, controller, model, i18n, localService, test)
├── approuter/    xs-app.json, xs-security.json, package.json
├── k8s/          deployment, service, configmap
├── examples/     seed-data.sh (REST with JWT)
├── Dockerfile, Containerfile
└── mta.yaml
```

### P3 Resource connectivity

```
┌──────────────────────────── SAP BTP Cloud Foundry ──────────────────────────────────┐
│                                                                                     │
│  Browser ──HTTPS──► ibp-approuter ──HTTPS (JWT forwarded)──► ibp-backend ──┐        │
│                           │                                   │            │        │
│                           └──────── ibp-xsuaa ◄───────────────┤            │        │
│                                                               ▼            ▼        │
│                                                           ibp-db    SAP S/4HANA,    │
│                                              (postgresql-db or MongoDB) analytics   │
│                                                                         (future)    │
└─────────────────────────────────────────────────────────────────────────────────────┘

Stand-alone / container: Browser ──HTTP(S)──► uim-ibp-platform-service :8132 ──► file | PostgreSQL | MongoDB
```

### P4 Resource functions

| Resource | Function |
|----------|----------|
| ApiPipeline | Security headers, CORS, language negotiation, JWT verification, error mapping, metrics |
| JwtTokenService | Issue and verify HS256; verify RS256 (XSUAA); revocation list |
| Pbkdf2PasswordHasher | Salted PBKDF2-HMAC-SHA256 |
| Document stores | <ul><li>Memory</li><li>File (atomic rewrite)</li><li>PostgreSQL (JSONB upsert)</li><li>MongoDB (native driver, `update` command with upsert)</li><li>Write-through cache</li></ul> |
| ConsensusGate + SopReadinessUseCase | Readiness evaluation, sign-off rule, supply sign-off rule, planning-area lock |
| InProcessEventBus + LoggingIntegrationGateway | Domain events with previous status → plan release on sign-off, S/4HANA and analytics triggers |
| Housekeeping worker | Purges expired revocation entries every 10 minutes |

### P7 Data model (physical)

| Store | Layout |
|-------|--------|
| File | `<path>/<collection>.json`: array of documents |
| PostgreSQL | `ibp_documents(collection TEXT, id TEXT, tenant_id TEXT, doc JSONB, updated_at TIMESTAMPTZ, PK(collection,id))`, index `(collection, tenant_id)` |
| MongoDB | Collections `ibp_planning_areas`, `ibp_sop_cycles`, `ibp_demand_plans`, `ibp_supply_plans`, `ibp_inventory_plans`, `ibp_response_plans`, `ibp_scenarios`, `ibp_workspaces`, `ibp_users`. `_id` is the key. Indexes on `tenantId`, unique index on `username` |

### P8 Resource constraints

| Resource | Specification |
|----------|---------------|
| Backend port | 8132/TCP (`PORT` on Cloud Foundry) |
| Liveness / readiness probe | `GET /api/v1/health` (503 if the store is unavailable) |
| Memory | 256 MB per module on BTP (mta.yaml); 64–256 MiB on Kubernetes |
| Build | Release build with LDC2 on a cflinuxfs4-compatible system (BTP) or Alpine (container) |
| Secrets | <ul><li>`IBP_JWT_SECRET`, the admin password and database URLs come from the environment, VCAP_SERVICES or the Kubernetes secret `ibp-secrets` only.</li><li>`approuter/default-env.json` is git-ignored.</li></ul> |
