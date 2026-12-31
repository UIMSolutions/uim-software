# Defense & Security Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

This document describes the Defense & Security service using the NAFv4 grid. It covers concept viewpoints (C), service specification (S), logical specification (L), physical resource specification (P) and architecture meta-data (A).

The architecture follows the SAP S/4HANA Defense & Security mission:

- plan and execute operations and exercises from the domestic base
- relocate and redeploy contingents
- trigger downstream business processes (purchasing, maintenance, budgeting)
- keep working in disconnected or communication-challenged environments

Technical detail is in [README.md](README.md); UML models are in [uml.md](uml.md).

---

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture name | UIM Defense & Security Service |
| Version | 1.0.0 (Fiori 3 redesign, identity and access management, JWT, multi-storage) |
| Status (A5) | Implemented. Unit, use-case, HTTP smoke and browser tests pass. PostgreSQL adapter not yet integration-tested |
| Scope | Mission planning, force and readiness management, logistics and financial orchestration, offline continuity, identity and access management |
| Framework | NAFv4. UML 2 (Mermaid) for L/P detail |
| Owner | UIM Platform |
| Classification | Unclassified reference implementation. Contains no operational data |

### A4 Methodology used

- Clean / hexagonal architecture: the domain stays independent of transport, storage and deployment.
- Single source of truth: annotated entities drive validation, persistence, metadata, the OpenAPI document and the UI.
- SAP Fiori 3 design guidelines: launchpad, list report, object page, semantic colors, responsiveness, accessibility themes.

### A8 Standards

| Standard | Version | Application |
|----------|---------|-------------|
| HTTP / REST | RFC 9110 | Service interface style |
| JSON | RFC 8259 | Payload and storage document format |
| JSON Web Token / JWS | RFC 7519 / 7515 | Access tokens (HS256 local, RS256 XSUAA) |
| OAuth 2.0 | RFC 6749 | XSUAA sign-in through the SAP approuter |
| TLS / HSTS | RFC 8446 / 6797 | Transport security, built in or at a proxy |
| PBKDF2 | RFC 8018 | Password hashing (HMAC-SHA256, 100,000 iterations by default) |
| OpenAPI | 3.0.3 | Published API contract (`/api/v1/openapi.json`) |
| BCP 47 / Accept-Language | RFC 5646 / 9110 | Language negotiation (30 languages) |
| ISO 8601 / ISO 4217 | – | Dates and timestamps / currency codes |
| SAP Fiori design (Quartz, Fiori 3) | OpenUI5 1.120 LTS | User interface |
| SAP BTP MTA | 3.2 | Deployment descriptor |
| WCAG | 2.1 AA (target) | High-contrast themes, keyboard operation, semantic status icons |

---

## C - Concept viewpoints

### C1 Capability taxonomy

| Capability | Sub-capability | Realized by |
|------------|----------------|-------------|
| Mission Planning | Operational planning | Mission plans with lifecycle state machine |
| Mission Planning | Exercise planning | Exercises linked to mission plans |
| Force Management | Contingent management | Contingents (strength, equipment, location, transport mode) |
| Force Management | Relocation management | Redeployment orders with approval |
| Readiness Management | Personnel, equipment and supply readiness | Readiness profiles with derived readiness level |
| Logistics Orchestration | Maintenance triggering | Maintenance tasks → plant maintenance gateway |
| Logistics Orchestration | Transport planning | Approved redeployment → transport planning gateway |
| Financial Orchestration | Budget triggering | Budget triggers (approve → execute → budgeting gateway) |
| Offline Continuity | Deferred synchronisation | Offline sync records, client-supplied keys |
| Situational Awareness | Operational alerts | Launchpad KPIs: critical readiness, overdue maintenance, sync conflicts |
| Identity & Access Management | Authentication | Local sign-in (JWT HS256) or SAP XSUAA (JWT RS256) |
| Identity & Access Management | Authorization | Roles → scopes (Display, Edit, Approve, Admin), tenant isolation |
| Identity & Access Management | Accountability | Security audit log, audit trail on every business object |
| Identity & Access Management | Session control | Session epoch: password change, reset, deactivation or an administrator ends all sessions |
| User Assistance | Multinational use | National languages of all NATO members, and Japanese |
| User Assistance | Help | Context-sensitive help (articles in English and German) and API reference |

### C2 Enterprise vision

The service is a mission-aware operational platform for defense, security and aid organizations. Planners and operators use it to manage deployments from the domestic base and to coordinate relocations and redeployments. When the mission posture changes, the service starts the business processes that follow, and it stays usable when communication is degraded.

| Goal | Measure in this architecture |
|------|------------------------------|
| Operational agility | Create to approve in a few clicks; launchpad shows open work per area |
| Readiness transparency | Readiness level derived consistently from the weakest dimension; critical items raised as alerts |
| Process automation | Domain events trigger purchasing, maintenance, transport and budgeting adapters |
| Disconnected resilience | Offline sync records; client-generated keys; conflicts surfaced for decision |
| Trust and accountability | Separation of duties (Planner ≠ Approver), lockout, revocable tokens, audit log |
| Usability for multinational staff | Fiori 3 UI in 30 languages, high-contrast themes |
| Integration readiness | REST + OpenAPI, XSUAA, VCAP_SERVICES, pluggable storage and gateways |

### C3 Capability dependencies

```
Identity & Access Management ──► all capabilities (authentication, scopes, tenant)

Mission Planning
    ├──► Exercise Planning
    ├──► Contingent Management ──► Readiness Management ──► Situational Awareness
    ├──► Relocation Management ──► Transport Planning
    ├──► Budget Triggering ──► Financial Orchestration
    └──► Maintenance Triggering ──► Logistics Orchestration

Offline Continuity ──► Deferred Synchronisation ──► Mission Planning (reconciliation)
```

### C4 Standard processes

| Process | Steps | Roles |
|---------|-------|-------|
| Plan a mission | Create mission (planned) → prepare → ready → deploying → in operation → redeploying → completed | Planner |
| Redeploy a contingent | Planner creates order (requested) → Approver approves or rejects → transport planning triggered → executing → completed | Planner, Approver |
| Release budget | Planner creates trigger (requested) → Approver approves → Approver executes → budgeting triggered | Planner, Approver |
| Assess readiness | Record readiness percentages → level derived (high / medium / low / critical) → critical raises an alert | Planner, Viewer |
| Disconnected operation | Mission becomes disconnected → offline changes captured → synchronizing → conflicts resolved | Planner |
| Onboard a user | Administrator creates user with roles and an initial password → user signs in and sets a new password → audit event | Administrator |

### C7 Performance parameters

| Parameter | Target / value |
|-----------|----------------|
| Access token lifetime | 60 min (configurable), silent refresh 2 min before expiry |
| Account lockout | 5 failed sign-ins → 15 min (configurable) |
| Request limits | 600 API requests per minute and user, 20 sign-in attempts per minute and address (configurable) |
| List page size | Up to 1,000 rows per request; UI table grows by 25 |
| Request body limit | 1 MiB |
| API latency (memory, file, cached database store) | Single-digit milliseconds for reads on a single node |
| Sign-in latency | Dominated by PBKDF2, which is slow on purpose: about 0.5 s per hash with a DMD release build at 100,000 iterations (measured). LDC builds are faster; tune with `DEFENSE_PASSWORD_ITERATIONS` |

### C8 Planning assumptions and constraints

| Item | Type | Description |
|------|------|-------------|
| Single service instance per tenant group | Operational | The write-through cache assumes one writer; disable it (`storage.cache=false`) to scale out |
| Database access through CLIs | Technical | PostgreSQL through `psql`, MongoDB through `mongosh`. Native drivers can replace them behind the same port |
| Tenant isolation | Security | Every business object carries `tenantId`; all reads and writes are tenant-scoped |
| Separation of duties | Security | Approval statuses need the Approve scope, which the Planner role does not grant |
| Vocabulary | Functional | Terms aligned with SAP Defense & Security concepts |
| Downstream systems | Integration | Gateways record triggers; connecting real S/4HANA destinations is a planned extension |

---

## S - Service specification

### S1 Service taxonomy

| Service | Endpoint prefix | Consumers |
|---------|-----------------|-----------|
| Mission Planning | `/api/v1/defense/missions` | Planners, commanders |
| Exercise Management | `/api/v1/defense/exercises` | Training coordinators |
| Contingent Management | `/api/v1/defense/contingents` | Force managers |
| Readiness Management | `/api/v1/defense/readiness` | Operations staff |
| Redeployment Orchestration | `/api/v1/defense/redeployment-orders` | Logistics and transport planners, approvers |
| Maintenance Follow-up | `/api/v1/defense/maintenance-tasks` | Maintenance planners |
| Budget Orchestration | `/api/v1/defense/budget-triggers` | Finance, approvers |
| Offline Synchronisation | `/api/v1/defense/offline-sync-records` | Field clients |
| Operational Overview | `/api/v1/defense/overview` | Launchpad |
| Service Metadata | `/api/v1/defense/$metadata`, `/api/v1/openapi.json` | UI, integrators |
| Authentication | `/api/v1/auth/*` | All users |
| Identity & Access Management | `/api/v1/iam/*` | Administrators |
| Health and Metrics | `/api/v1/health`, `/api/v1/metrics` | Platform probes, administrators |

### S3 Service interfaces

| Interface | Protocol | Security |
|-----------|----------|----------|
| REST API | HTTPS / JSON, OpenAPI 3 | Bearer JWT; scopes per operation |
| Fiori UI | HTTPS, OpenUI5 | Local sign-in or approuter session (XSUAA) + CSRF token |
| Persistence | `IDocumentStore` port: memory, file, PostgreSQL (JSONB), MongoDB | Credentials from config / VCAP_SERVICES, never on the command line |
| Downstream | `IDownstreamGateway` port | Destination credentials (future) |

### S4 Service functions

Each entity service provides: list (search, status and field filters, sort, paging), read, create, change (PUT/PATCH), delete, and status distribution. All of them enforce validation, referential integrity, lifecycle rules and auditing.

### S5 Service states

See the mission lifecycle and approval lifecycle state machines in [uml.md §5](uml.md#5-state-machines).

### S8 Service policies

| Policy | Rule |
|--------|------|
| Authentication | All business endpoints need a valid JWT. Revoked, expired, malformed or foreign-algorithm tokens are rejected |
| Authorization | Display to read; Edit to change; Approve for approval statuses; Admin for identity management and metrics |
| Tenant isolation | Objects of other tenants are invisible (404) |
| Data validity | Annotated rules (required, range, ISO date, currency code) plus entity rules (end ≥ start, origin ≠ destination) |
| Referential integrity | References (`@Ref`) must exist in the same tenant |
| Lifecycle | Terminal states are final; missions follow the defined transitions |
| Passwords | At least 10 characters, upper and lower case, digits, must not contain the user name; at most 128 characters; a password set by an administrator must be changed at first sign-in |
| Account protection | Lockout after repeated failures; administrators unlock; there is always at least one active administrator |
| Session validity | Roles are read from the stored user on every request; tokens issued before the last session reset are rejected |
| Request limits | 429 with `Retry-After` above the configured limits |
| Localization | Messages in the negotiated language (30 languages), with English as fallback |

---

## L - Logical specification

### L1 Node types

| Node | Description |
|------|-------------|
| User workstation / tablet | Browser running the Fiori 3 app |
| Approuter (BTP) | Entry point: OAuth2 sign-in, session, CSRF, routing, static UI |
| Defense service | vibe.d backend implementing the services above |
| Identity provider | SAP XSUAA (BTP) or the built-in identity management (local mode) |
| Data store | Memory, file system, PostgreSQL or MongoDB |
| S/4HANA core (future) | Purchasing, plant maintenance, transport planning, budgeting |

### L2 Logical scenario

```
Planner ──(Fiori)──► Defense service ──► Data store
   │                       │
   │                       ├── domain events ──► Downstream gateway ──► S/4HANA core
Approver ──(approve)──────►│
   │                       └── audit ──► Security audit log
Administrator ──(IAM)──────►
Field client (offline) ──(sync records, own keys)──► Defense service
```

### L4 Logical activities

| Activity | Input | Output |
|----------|-------|--------|
| Authenticate | Credentials or XSUAA token | Principal (user, tenant, roles, scopes) |
| Maintain business object | Payload + principal | Validated, audited object; domain event |
| Approve / reject | Status change + Approve scope | Approved object with `approvedBy`; downstream trigger |
| Derive readiness | Readiness percentages | Readiness level |
| Compute overview | Tenant | Tiles (totals, by status) and alerts |
| Administer identities | User data + Admin scope | User, audit event |

### L5 Logical states

Mission lifecycle, approval lifecycle and account states (active → locked → unlocked or inactive). See [uml.md](uml.md).

### L6 Logical sequence

See the sign-in, create/validate and approuter sequences in [uml.md §4](uml.md#4-sequence-diagrams).

### L7 Logical information model

| Entity | Key attributes | Relationships |
|--------|----------------|---------------|
| MissionPlan | reference, name, missionType, region, status, planned period | 1..* Exercise, BudgetTrigger, RedeploymentOrder, ReadinessProfile |
| Exercise | reference, name, type, scope, status, period | → MissionPlan |
| Contingent | code, name, unitType, personnelStrength, equipmentCount, status, readinessStatus | 1..* ReadinessProfile, RedeploymentOrder, MaintenanceTask |
| ReadinessProfile | personnel/equipment/supply %, open maintenance, status | → Contingent, → MissionPlan |
| RedeploymentOrder | origin, destination, transportType, priority, status, approvedBy | → Contingent, → MissionPlan |
| MaintenanceTask | equipmentId, taskType, priority, dueAt, status | → Contingent |
| BudgetTrigger | amount, currency, reason, status, approvedBy | → MissionPlan |
| OfflineSyncRecord | recordType, recordId, action, payload, status | references any record |
| User | username, roles, active, lockout data, language, mustChangePassword, sessionEpoch | owns Principal |

Every business object carries `id`, `tenantId`, `createdBy`, `createdAt`, `modifiedBy` and `modifiedAt`.

### L8 Logical constraints

Validation and lifecycle rules as listed in S8; uniqueness of business keys per collection and of user names.

---

## P - Physical resource specification

### P1 Resource types

| Resource | Technology |
|----------|------------|
| Backend executable | D (DMD/LDC2), vibe.d 0.10.7, uim-framework:i18n 26.12, OpenSSL libcrypto (RS256) |
| Frontend | OpenUI5 1.120.30 LTS, SAP Quartz (Fiori 3) themes, sap.m / sap.f / sap.ui.layout |
| Approuter | Node.js 20+, @sap/approuter |
| Storage | File system (JSON), PostgreSQL 13+ (JSONB), MongoDB 6+ |
| Identity | SAP XSUAA (BTP) or built-in identity management |

### P2 Resource structure

```
defense/
├── backend/      vibe.d service (source/uim/platform/defense/{domain,ports,application,persistence,infrastructure,presentation})
│   ├── config/   default.json
│   ├── data/     i18n/ (embedded), seed/demo.json, store/ (file storage)
│   └── tests/    use-case tests, smoke.sh, i18n_check.py
├── frontend/     Fiori 3 app (view, controller, model, i18n, localService, test)
├── approuter/    xs-app.json, xs-security.json, package.json
└── mta.yaml
```

### P3 Resource connectivity

```
┌──────────────────────────── SAP BTP Cloud Foundry ────────────────────────────┐
│                                                                               │
│  Browser ──HTTPS──► defense-approuter ──HTTPS (JWT forwarded)──► defense-backend │
│                           │                                        │          │
│                           └──────── defense-xsuaa ◄────────────────┤          │
│                                                                    ▼          │
│                                                           defense-db          │
│                                                  (postgresql-db or MongoDB)   │
└───────────────────────────────────────────────────────────────────────────────┘

Stand-alone: Browser ──HTTP(S)──► uim-defense-platform-service :8130 ──► file | PostgreSQL | MongoDB
```

### P4 Resource functions

| Resource | Function |
|----------|----------|
| ApiPipeline | Security headers, CORS, language negotiation, JWT verification, rate limiting, HSTS, error mapping, metrics |
| JwtTokenService | Issue and verify HS256; verify RS256 (XSUAA); revocation list |
| Pbkdf2PasswordHasher | Salted PBKDF2-HMAC-SHA256 |
| Document stores | Memory, file (atomic rewrite), PostgreSQL (JSONB upsert), MongoDB (replaceOne upsert), write-through cache |
| InProcessEventBus + gateways | Domain events → downstream triggers |
| Housekeeping worker | Purges expired revocation entries every 10 minutes |

### P7 Data model (physical)

| Store | Layout |
|-------|--------|
| File | `<path>/<collection>.json`: array of documents |
| PostgreSQL | `defense_documents(collection TEXT, id TEXT, tenant_id TEXT, doc JSONB, updated_at TIMESTAMPTZ, PK(collection,id))`, index `(collection, tenant_id)` |
| MongoDB | Collections `defense_missions`, `defense_exercises`, `defense_contingents`, `defense_readiness`, `defense_redeployment_orders`, `defense_maintenance_tasks`, `defense_budget_triggers`, `defense_offline_sync_records`, `defense_users`; `_id` = key; indexes `tenantId`, unique `username` |

### P8 Resource constraints

| Resource | Specification |
|----------|---------------|
| Backend port | 8130/TCP (`PORT` on Cloud Foundry) |
| Liveness / readiness probe | `GET /api/v1/health` (503 if the store is unavailable) |
| Memory | 256 MB per module on BTP (mta.yaml) |
| Build | Release build with LDC2 on a cflinuxfs4-compatible system |
| Secrets | `DEFENSE_JWT_SECRET`, admin password, database URLs: environment / VCAP_SERVICES only; `approuter/default-env.json` is git-ignored |
