# Application Lifecycle Management Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

This document describes the Application Lifecycle Management (ALM) service using the NAFv4 grid. It covers concept viewpoints (C), service specification (S), logical specification (L), physical resource specification (P) and architecture meta-data (A).

The architecture follows the main areas of SAP Cloud ALM:

- govern solutions through their lifecycle stages (explore to retire)
- plan and track implementation projects and tasks
- manage tests, test results and defects
- orchestrate releases behind a quality gate and deploy them into environments
- watch operations through alerts and hand incidents over to IT service management

Technical detail is in [README.md](README.md); UML models are in [uml.md](uml.md).

---

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture name | UIM Application Lifecycle Management Service |
| Version | 1.0.0 (Fiori 3 redesign, quality and deployment gates, identity and access management, JWT, multi-storage) |
| Status (A5) | Implemented. Unit, use-case, HTTP smoke (memory, file, MongoDB) and browser tests pass. The PostgreSQL adapter has not yet been integration-tested |
| Scope | Solution governance, project delivery, test and defect management, release and deployment management, operations monitoring, identity and access management |
| Framework | NAFv4. UML 2 (Mermaid) for L/P detail |
| Owner | UIM Platform |
| Classification | Unclassified reference implementation. Contains demo data only |

### A4 Methodology used

- Clean / hexagonal architecture: the domain stays independent of transport, storage and deployment.
- Single source of truth: annotated entities drive the following:
  - validation and persistence
  - metadata and the OpenAPI document
  - the UI, including its related-object sections
- Business rules as pure domain services: the status policy, the quality gate and the lifecycle stamps. Rules that span aggregates plug into the generic use case.
- SAP Fiori 3 design guidelines: launchpad, list report, object page, semantic colors, responsiveness, accessibility themes.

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
| ISO 8601 / ISO 4217 | – | Dates and timestamps / currency codes |
| SAP Fiori design (Quartz, Fiori 3) | OpenUI5 1.120 LTS | User interface |
| SAP BTP MTA | 3.2 | Deployment descriptor |
| WCAG | 2.1 AA (target) | High-contrast themes, keyboard operation, semantic status icons |

---

## C - Concept viewpoints

### C1 Capability taxonomy

| Capability | Sub-capability | Realized by |
|------------|----------------|-------------|
| Solution Governance | Solution portfolio | Solutions with lifecycle stage, owner, business capability, risk level |
| Delivery Management | Project tracking | Projects with planned period, budget and delivery lead |
| Delivery Management | Task tracking | Tasks with priority, assignee, due date, estimate and dependencies |
| Test Management | Test planning | Test plans per solution and release |
| Test Management | Test execution | Test cases with result, executor and execution time (stamped) |
| Test Management | Defect management | Defects by severity, linked to test cases and environments |
| Release Management | Release planning | Releases with scope and planned go-live |
| Release Management | Quality gate | Pass rate, failed tests and blocking defects decide approval |
| Deployment Management | Deployment execution | Deployments of releases into environments, with gate and timing stamps |
| Deployment Management | Landscape management | Environments by type (dev, test, QA, preprod, prod, training), status and region |
| Operations | Alert management | Alerts with severity and acknowledge/resolve lifecycle |
| Operations | Situational awareness | Launchpad attention strips, upcoming releases with readiness, pass-rate KPI |
| Integration | CI/CD and ITSM hand-over | Domain events: an approved release triggers the pipeline; a failed deployment or critical alert raises an incident |
| Identity & Access Management | Authentication | Local sign-in (JWT HS256) or SAP XSUAA (JWT RS256) |
| Identity & Access Management | Authorization | Roles → scopes (Display, Edit, Approve, Admin), tenant isolation |
| Identity & Access Management | Accountability | Security audit log, audit trail on every business object, lifecycle stamps |
| User Assistance | Help | Bilingual context-sensitive help (21 topics) and API reference |

### C2 Enterprise vision

The service gives delivery teams, release managers and operators one shared view of a solution from idea to retirement. It shows at any time:

- what is being built
- how well it is tested
- whether a release may go live
- what is happening in the landscape

It enforces that only tested and approved releases reach production. Follow-up work in CI/CD and IT service management starts automatically.

| Goal | Measure in this architecture |
|------|------------------------------|
| Release confidence | The quality gate blocks approval while tests fail, the pass rate is below the minimum, or high or critical defects are open |
| Safe production changes | The deployment gate allows only approved releases on production and no deployments into down environments |
| Transparency | Launchpad shows blockers, failed deployments, degraded environments, overdue and blocked tasks; object pages show the gate result and related objects |
| Process automation | Domain events trigger the CI/CD pipeline and ITSM incidents. A successful production deployment marks the release as deployed |
| Trust and accountability | Separation of duties (Contributor ≠ Release Manager), stamps for who approved and executed, lockout, revocable tokens, audit log |
| Usability for international teams | Fiori 3 UI, English and German, high-contrast themes |
| Integration readiness | REST + OpenAPI, XSUAA, VCAP_SERVICES, pluggable storage and integration gateway |

### C3 Capability dependencies

```
Identity & Access Management ──► all capabilities (authentication, scopes, tenant)

Solution Governance
    ├──► Delivery Management (projects ──► tasks)
    ├──► Test Management (test plans ──► test cases ──► defects)
    │         └──► Quality Gate ◄─────────────────────┐
    ├──► Release Management ──► Quality Gate          │
    │         └──► Deployment Management ──► Landscape Management
    └──► Operations (alerts) ──► Integration (ITSM)
Release approval ──► Integration (CI/CD)
Deployment failure ──► Integration (ITSM)
```

### C4 Standard processes

| Process | Steps | Roles |
|---------|-------|-------|
| Govern a solution | Explore → design → build → test → deploy → run → retire (one stage at a time; retire from any stage) | Contributor |
| Deliver a project | Create project → plan tasks (with dependencies) → track status, overdue and blocked work → complete | Contributor |
| Test a release | Create test plan for the release → define test cases → execute (passed / failed, stamped) → log defects for failures → fix and re-test | Contributor |
| Approve a release | Release in test → quality gate evaluated → Release Manager approves (approvedBy stamped) → CI/CD pipeline triggered | Release Manager |
| Deploy a release | Schedule deployment (gate checks release and environment) → running → succeeded (prod: release becomes deployed, go-live stamped) or failed (ITSM incident) → reschedule or revert | Contributor, Release Manager |
| Roll back | Deployed release → rolled back (Approve scope) → back to test or archived | Release Manager |
| Handle an alert | Alert raised (critical: ITSM incident) → acknowledged (stamped) → resolved (stamped) → closed | Contributor |
| Onboard a user | Administrator creates user with roles → user signs in → audit event | Administrator |

### C7 Performance parameters

| Parameter | Target / value |
|-----------|----------------|
| Quality gate minimum pass rate | 95 % (configurable: `quality.minPassRate`, `ALM_MIN_PASS_RATE`) |
| Access token lifetime | 60 min (configurable), silent refresh 2 min before expiry |
| Account lockout | 5 failed sign-ins → 15 min (configurable) |
| List page size | Up to 1,000 rows per request; UI table grows by 25 |
| Request body limit | 1 MiB |
| API latency (memory, file, cached database store) | Single-digit milliseconds for reads on a single node |
| Startup with MongoDB | Under 1 s including index creation (native driver, measured locally) |
| Sign-in latency | Dominated by PBKDF2, which is slow on purpose. Tune it with `ALM_PASSWORD_ITERATIONS` |

### C8 Planning assumptions and constraints

| Item | Type | Description |
|------|------|-------------|
| Single service instance per tenant group | Operational | The write-through cache assumes one writer; disable it (`storage.cache=false`) to scale out |
| Database access | Technical | MongoDB through the native vibe.d driver. PostgreSQL through `psql`, which a native driver can replace behind the same port |
| Tenant isolation | Security | Every business object carries `tenantId`; all reads and writes are tenant-scoped |
| Separation of duties | Security | Approving and rolling back releases and reverting deployments need the Approve scope, which the Contributor role does not grant |
| Readiness scope | Functional | A release's readiness counts the test cases of its test plans. Defects count when they belong to the release's solution and are linked to one of those test cases or to none |
| Vocabulary | Functional | Terms aligned with SAP Cloud ALM concepts |
| External systems | Integration | The integration gateway records triggers. Connecting real CI/CD and ITSM destinations is a planned extension |

---

## S - Service specification

### S1 Service taxonomy

| Service | Endpoint prefix | Consumers |
|---------|-----------------|-----------|
| Solution Governance | `/api/v1/alm/solutions` | Solution owners, architects |
| Project Delivery | `/api/v1/alm/projects` | Delivery leads |
| Task Tracking | `/api/v1/alm/tasks` | Developers, consultants |
| Test Planning | `/api/v1/alm/test-plans` | Test managers |
| Test Execution | `/api/v1/alm/test-cases` | Testers, test automation |
| Defect Management | `/api/v1/alm/defects` | Testers, developers |
| Release Management | `/api/v1/alm/releases` | Release managers |
| Release Readiness | `/api/v1/alm/releases/{id}/readiness` | Release managers, object page, pipelines |
| Deployment Management | `/api/v1/alm/deployments` | Operators, pipelines |
| Landscape Management | `/api/v1/alm/environments` | Basis and platform teams |
| Alert Management | `/api/v1/alm/alerts` | Operations, monitoring tools |
| Lifecycle Overview | `/api/v1/alm/overview`, `/api/v1/alm/summary` | Launchpad, dashboards |
| Service Metadata | `/api/v1/alm/$metadata`, `/api/v1/openapi.json` | UI, integrators |
| Authentication | `/api/v1/auth/*` | All users |
| Identity & Access Management | `/api/v1/iam/*` | Administrators |
| Health and Metrics | `/api/v1/health`, `/api/v1/metrics` | Platform probes, administrators |

### S3 Service interfaces

| Interface | Protocol | Security |
|-----------|----------|----------|
| REST API | HTTPS / JSON, OpenAPI 3 | Bearer JWT; scopes per operation |
| Fiori UI | HTTPS, OpenUI5 | Local sign-in or approuter session (XSUAA) + CSRF token |
| Persistence | `IDocumentStore` port: memory, file, PostgreSQL (JSONB), MongoDB | Credentials from config / VCAP_SERVICES, never on the command line |
| Integration | `IIntegrationGateway` port (`cicd-pipeline`, `itsm-incident`) | Destination credentials (future) |

### S4 Service functions

Each entity service provides:

- list, with search, status and field filters, sorting and paging
- read, create, change (PUT/PATCH) and delete
- status distribution

All of them enforce validation, referential integrity, lifecycle rules, lifecycle stamps and auditing. On top of these:

- The release service checks the quality gate when a release is approved.
- The deployment service checks the deployment gate.
- The readiness function returns the gate result and its blockers without changing anything.

### S5 Service states

See the solution, release and deployment state machines and the terminal states of the other objects in [uml.md §5](uml.md#5-state-machines).

### S8 Service policies

| Policy | Rule |
|--------|------|
| Authentication | All business endpoints need a valid JWT. Revoked, expired, malformed or foreign-algorithm tokens are rejected |
| Authorization | Display to read; Edit to change; Approve to approve or roll back a release or to revert a deployment; Admin for identity management and metrics |
| Tenant isolation | Objects of other tenants are invisible (404) |
| Data validity | Annotated rules (required, range, ISO date, currency code) plus entity rules (end ≥ start, finished ≥ started, no task depends on itself, environment URLs are http(s)) |
| Referential integrity | References (`@Ref`) must exist in the same tenant |
| Lifecycle | Solutions, releases and deployments follow their state machines; terminal states are final |
| Quality gate | A release can be approved only when all of the following hold: <ul><li>it has test cases</li><li>no test case has failed</li><li>the pass rate is at least the minimum</li><li>no high or critical defect is open</li></ul> |
| Deployment gate | No deployment of draft, rolled-back or archived releases. Production receives only approved or deployed releases. No deployments into environments that are down or decommissioned |
| Lifecycle stamps | `approvedBy`, `actualGoLive`, `startedAt`, `finishedAt`, `executedBy`, `executedAt`, `raisedAt`, `acknowledgedBy` and `resolvedAt` are set by the service, not by clients |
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
| ALM service | vibe.d backend implementing the services above |
| Identity provider | SAP XSUAA (BTP) or the built-in identity management (local mode) |
| Data store | Memory, file system, PostgreSQL or MongoDB |
| CI/CD pipeline (future) | Builds and transports approved releases |
| ITSM (future) | Receives incidents for failed deployments and critical alerts |

### L2 Logical scenario

```
Contributor ──(Fiori)──► ALM service ──► Data store
   │                         │
Release Manager ──(approve)─►│── quality gate / deployment gate
   │                         │
   │                         ├── domain events ──► Integration gateway ──► CI/CD pipeline
   │                         │                                         └──► ITSM
Administrator ──(IAM)───────►│
Monitoring / pipelines ──(REST: alerts, deployments, test results)──► ALM service
                             └── audit ──► Security audit log
```

### L4 Logical activities

| Activity | Input | Output |
|----------|-------|--------|
| Authenticate | Credentials or XSUAA token | Principal (user, tenant, roles, scopes) |
| Maintain business object | Payload + principal | Validated, stamped, audited object; domain event with previous status |
| Evaluate readiness | Release | Test counts, pass rate, blocking defects, blockers, ready flag |
| Approve release | Status change + Approve scope + passed gate | Approved release with `approvedBy`; CI/CD trigger |
| Execute deployment | Deployment + gate checks | Running / succeeded / failed deployment; release deployed or ITSM incident |
| Compute overview | Tenant | Tiles, attention items, quality figures, upcoming releases with readiness |
| Administer identities | User data + Admin scope | User, audit event |

### L5 Logical states

Solution stage, release and deployment lifecycles, the terminal states of the other objects, and account states (active → locked → unlocked or inactive). See [uml.md](uml.md).

### L6 Logical sequence

See the sign-in, release approval, deployment gate, integration event and approuter sequences in [uml.md §4](uml.md#4-sequence-diagrams).

### L7 Logical information model

| Entity | Key attributes | Relationships |
|--------|----------------|---------------|
| Solution | code, name, owner, business capability, stage, risk level | 1..* Project, TestPlan, Defect, Release, Environment, Alert |
| Project | name, status, delivery lead, planned period, budget + currency | → Solution; 1..* Task |
| Task | title, status, priority, assignee, due date, estimate | → Project, → Solution, → Task (dependency) |
| TestPlan | name, objective, status, owner, planned period | → Solution, → Release; 1..* TestCase |
| TestCase | name, steps, expected result, status, priority, automated, executed by/at | → TestPlan; 0..* Defect |
| Defect | title, severity, status, assignee, root cause | → Solution, → TestCase, → Environment |
| Release | version, name, scope, status, planned/actual go-live, approved by | → Solution; 1..* TestPlan, Deployment |
| Deployment | status, started/finished, executed by, log URL, notes | → Release, → Environment |
| Environment | name, type, status, region, URL, purpose | → Solution; 0..* Deployment, Defect, Alert |
| Alert | summary, source, severity, status, raised/acknowledged/resolved | → Solution, → Environment |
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
| Storage | File system (JSON), PostgreSQL 13+ (JSONB), MongoDB 6+ |
| Identity | SAP XSUAA (BTP) or built-in identity management |

### P2 Resource structure

```
alm/
├── backend/      vibe.d service (source/uim/platform/alm/{domain,ports,application,persistence,infrastructure,presentation})
│   ├── config/   default.json
│   ├── data/     i18n/ (embedded), seed/demo.json, store/ (file storage)
│   └── tests/    use-case tests, smoke.sh
├── frontend/     Fiori 3 app (view, controller, model, i18n, localService, test)
├── approuter/    xs-app.json, xs-security.json, package.json
└── mta.yaml
```

### P3 Resource connectivity

```
┌──────────────────────────── SAP BTP Cloud Foundry ─────────────────────────────┐
│                                                                                │
│  Browser ──HTTPS──► alm-approuter ──HTTPS (JWT forwarded)──► alm-backend ──┐   │
│                           │                                   │            │   │
│                           └──────── alm-xsuaa ◄───────────────┤            │   │
│                                                               ▼            ▼   │
│                                                           alm-db     CI/CD, ITSM │
│                                              (postgresql-db or MongoDB) (future) │
└────────────────────────────────────────────────────────────────────────────────┘

Stand-alone: Browser ──HTTP(S)──► uim-alm-platform-service :8160 ──► file | PostgreSQL | MongoDB
```

### P4 Resource functions

| Resource | Function |
|----------|----------|
| ApiPipeline | Security headers, CORS, language negotiation, JWT verification, error mapping, metrics |
| JwtTokenService | Issue and verify HS256; verify RS256 (XSUAA); revocation list |
| Pbkdf2PasswordHasher | Salted PBKDF2-HMAC-SHA256 |
| Document stores | <ul><li>Memory</li><li>File (atomic rewrite)</li><li>PostgreSQL (JSONB upsert)</li><li>MongoDB (native driver, `update` command with upsert)</li><li>Write-through cache</li></ul> |
| QualityGate + ReleaseReadinessUseCase | Readiness evaluation, approval and deployment rules |
| InProcessEventBus + LoggingIntegrationGateway | Domain events with previous status → CI/CD and ITSM triggers, release go-live |
| Housekeeping worker | Purges expired revocation entries every 10 minutes |

### P7 Data model (physical)

| Store | Layout |
|-------|--------|
| File | `<path>/<collection>.json`: array of documents |
| PostgreSQL | `alm_documents(collection TEXT, id TEXT, tenant_id TEXT, doc JSONB, updated_at TIMESTAMPTZ, PK(collection,id))`, index `(collection, tenant_id)` |
| MongoDB | Collections `alm_solutions`, `alm_projects`, `alm_tasks`, `alm_test_plans`, `alm_test_cases`, `alm_defects`, `alm_releases`, `alm_deployments`, `alm_environments`, `alm_alerts`, `alm_users`. `_id` is the key. Indexes on `tenantId`, unique index on `username` |

### P8 Resource constraints

| Resource | Specification |
|----------|---------------|
| Backend port | 8160/TCP (`PORT` on Cloud Foundry) |
| Liveness / readiness probe | `GET /api/v1/health` (503 if the store is unavailable) |
| Memory | 256 MB per module on BTP (mta.yaml) |
| Build | Release build with LDC2 on a cflinuxfs4-compatible system |
| Secrets | <ul><li>`ALM_JWT_SECRET`, the admin password and database URLs come from the environment or VCAP_SERVICES only.</li><li>`approuter/default-env.json` is git-ignored.</li></ul> |
