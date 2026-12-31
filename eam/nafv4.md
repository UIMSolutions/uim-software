# Enterprise Asset Management Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD040 MD060 -->

This document describes the EAM service with the viewpoints of NAFv4. It covers the concept (C), service (S), logical (L) and physical (P) specification. Diagrams are in [uml.md](uml.md); configuration and API are in the [README](README.md).

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture | Enterprise Asset Management (EAM) service of the UIM platform |
| Scope | Plant maintenance: technical objects, spare parts, corrective and preventive maintenance, maintenance monitoring, identity and access management, multi-tenancy |
| Version | 1.0.0 (code base `backend/`, `frontend/`, `approuter/`) |
| Status | As-built |
| Owner | UIM platform team |

### A4 Methodology used

- Domain-driven design: entities are aggregates and cross-aggregate rules are explicit rules and derivations.
- Hexagonal / clean architecture: ports and adapters; the domain has no framework dependencies.
- Metadata-driven presentation: entity annotations produce the API metadata, OpenAPI, Fiori lists and forms, and web UI forms.
- Test-first verification: use-case tests per process, an HTTP smoke test, QUnit tests.

### A8 Standards

| Area | Standard |
|------|----------|
| API | REST/JSON, OpenAPI 3, OData-like error body and `$metadata` |
| Security | JWT (RFC 7519), HS256 / RS256, PBKDF2-SHA256 (RFC 8018), OAuth 2.0 via SAP XSUAA |
| Multi-tenancy | SAP BTP SaaS provisioning (saas-registry callbacks), XSUAA shared tenant mode |
| UI | SAP Fiori 3 design guidelines (OpenUI5 1.120 LTS), tabler.io / htmx |
| i18n | Java-style `.properties`, BCP 47 languages (`en`, `fr`, `de`, `ja`) |
| Deployment | MTA (Cloud Foundry), OCI container image, Kubernetes manifests |

## C - Concept viewpoints

### C1 Capability taxonomy

```
Enterprise Asset Management
├── C1.1 Technical object management
│   ├── Functional location hierarchy (acyclic, decommissioning)
│   ├── Equipment master (criticality, warranty, main work center, installation)
│   └── Work centers (capacity, hourly rate)
├── C1.2 Spare parts management
│   └── Equipment bill of material (item numbering, critical spares)
├── C1.3 Corrective maintenance
│   ├── Malfunction and breakdown reporting (required dates from priority)
│   ├── Order creation from notifications (emergency for breakdowns)
│   ├── Release (supervisor decision), execution, technical completion, closing
│   └── Equipment availability during repair
├── C1.4 Preventive maintenance
│   ├── Calendar-based maintenance plans and items
│   ├── Scheduling with call horizon (idempotent per due date)
│   └── Counter-based plans (manual scheduling)
├── C1.5 Maintenance monitoring
│   ├── Exceptions (breakdowns, overdue orders, decisions pending, plans due, warranties)
│   ├── KPIs (availability, MTTR, backlog, planned share, cost of the year)
│   └── Equipment history
├── C1.6 Identity and access management
│   ├── Sign-in, lockout, password policy, profile, language
│   └── Users, roles, scopes, audit log
└── C1.7 Multi-tenancy
    ├── Tenant isolation of data, users and tokens
    ├── Tenant lifecycle (onboard, suspend, reactivate, offboard)
    └── SaaS subscription (SAP BTP)
```

### C2 Enterprise vision

| Aspect | Description |
|--------|-------------|
| Mission | Keep technical assets available at minimum cost, with every malfunction handled through a traceable process |
| Vision | One maintenance service for many organizations (tenants), each seeing only its own plants, with the same processes and the same user experience |
| Goals | Shorter breakdowns (MTTR), a higher share of planned maintenance, no forgotten preventive tasks, decisions with separation of duties |
| Stakeholders | Technicians, maintenance planners, supervisors, controllers (viewers), tenant administrators, platform operators |

### C3 Capability dependencies

| Capability | Depends on |
|------------|------------|
| C1.3 Corrective maintenance | C1.1 (objects in operation, work center), C1.6 (Edit, Approve) |
| C1.4 Preventive maintenance | C1.1, C1.3 (orders are created through the order interactor and its rules) |
| C1.5 Monitoring | C1.1, C1.3, C1.4 |
| C1.2 Spare parts | C1.1 (equipment) |
| All | C1.7 (tenant scope) and C1.6 (authentication, scopes) |

### C4 Standard processes

```
Corrective:  report malfunction → create order → release (Approve) → start work [equipment down]
             → complete [equipment up, notification completed, actual cost] → close (Approve)
Preventive:  define plan + items → schedule when due (call horizon) → orders → execution as above
Tenant:      onboard (tenant + first admin) | subscribe (SaaS) → operate → suspend → offboard (purge)
```

### C7 Performance parameters

| Parameter | Target |
|-----------|--------|
| API latency (memory / cached store) | < 50 ms per request for lists up to 1,000 objects |
| Notification refresh | every 60 s per client |
| Token lifetime | 60 min, renewed 2 min before expiry |
| Lockout | 5 failed sign-ins → 15 min |

### C8 Planning assumptions and constraints

- One instance per database when the write-through cache is on; scale out with `EAM_STORAGE_CACHE=false`.
- The web UI keeps its sessions in memory, so it needs sticky sessions when scaled out.
- Counter-based plans need meter readings, which are not part of this version; they are scheduled manually.
- On SAP BTP each consumer tenant is a subaccount; tenant routes are mapped after subscription.

## S - Service specification

### S1 Service taxonomy

| Service | Interface | Consumers |
|---------|-----------|-----------|
| Technical object service | `/api/v1/eam/{functional-locations, equipment, work-centers, material-boms}` | Fiori, web UI, integrations |
| Maintenance execution service | `/api/v1/eam/{maintenance-notifications, maintenance-orders}`, `…/notifications/{id}/order` | Fiori, web UI, mobile clients |
| Preventive maintenance service | `/api/v1/eam/{maintenance-plans, maintenance-items}`, `…/schedule` | Fiori, schedulers |
| Monitoring service | `/api/v1/eam/{overview, notifications, search}`, `equipment/{id}/history` | Fiori shell, web UI |
| Identity service | `/api/v1/auth/*`, `/api/v1/iam/*` | Fiori, web UI |
| Tenant service | `/api/v1/platform/tenants`, `/callback/v1.0/tenants/{id}` | Platform administrators, SAP SaaS registry |
| Metadata service | `/api/v1/eam/$metadata`, `/api/v1/openapi.json` | Fiori (dynamic forms), developers |

### S3 Service interfaces

All interfaces are JSON over HTTPS with bearer JWT. The OpenAPI 3 document is the contract. Errors use `{ error: { code, status, messageKey, message, details[] } }` with localized messages.

### S4 Service functions

| Function | Service | Rule highlights |
|----------|---------|-----------------|
| Create order from notification | Execution | Open notification without an open order; breakdown → emergency; notification in process |
| Release order | Execution | Approve scope; work center required and active; object in operation |
| Start / complete order | Execution | Repair orders change equipment availability; completion completes the notification |
| Close order | Execution | Approve scope; the order is sealed afterwards |
| Schedule plan | Preventive | Active, calendar-based plan with active items; one order per item and due date |
| Decommission object | Technical object | Approve scope; no open orders; final |
| Onboard / suspend / offboard tenant | Tenant | Platform scope in the provider tenant; the provider cannot be suspended; offboarding only when suspended |
| Subscribe / unsubscribe | Tenant | SaaS registry token with Platform scope; idempotent |

### S5 Service states

Order, notification, plan, equipment and tenant states are specified in [uml.md §5](uml.md#5-state-machines).

### S8 Service policies

| Policy | Setting |
|--------|---------|
| Separation of duties | Releasing and closing orders, decommissioning and completing plans need Approve |
| Equipment down during repair | `maintenance.equipmentDownDuringRepair` (default on) |
| Notification completed with order | `maintenance.completeNotificationWithOrder` (default on) |
| Work center on release | `maintenance.requireWorkCenterOnRelease` (default on) |
| Warranty warning horizon | `maintenance.warrantyWarningDays` (default 60) |
| Provider tenant | `tenancy.providerTenant` (XSUAA: provider zone id) |
| Platform role confinement | Platform Administrator only in the provider tenant; only granted by platform administrators |

## L - Logical specification

### L1 Node types

| Node | Responsibility |
|------|----------------|
| Browser client | Fiori 3 app or server-rendered web UI |
| Approuter (BTP) | Sign-in, session, CSRF, tenant routing by host |
| EAM backend | Use cases, rules, tenancy, API, web UI |
| Document store | Persistence of tenant-scoped documents |
| Identity provider | XSUAA (BTP) or the built-in identity management |
| SaaS registry (BTP) | Subscription lifecycle of consumer tenants |
| External systems | ERP (order release and confirmation), alerting (breakdowns) |

### L2 Logical scenario

A technician reports a pump breakdown from the plant floor. The notification is due today and appears in the supervisor's notifications. The technician creates the emergency order; the supervisor releases it, and the ERP receives the release. The technician starts work and the pump shows *in maintenance*. On completion the pump is available again, the notification is completed, the actual cost is calculated and the ERP receives the confirmation. The equipment history shows the breakdown in the MTTR. Another organization (tenant) works on the same service at the same time and sees none of this.

### L4 Logical activities

| Activity | Actor | Node |
|----------|-------|------|
| Report malfunction | Technician | Client → backend |
| Plan and release work | Planner, supervisor | Client → backend |
| Execute and confirm | Technician | Client → backend → ERP |
| Schedule preventive maintenance | Planner (or scheduler) | Backend |
| Monitor exceptions | All roles | Client (shell bar, launchpad) |
| Administer users | Tenant administrator | Client → backend |
| Administer tenants | Platform administrator, SaaS registry | Client / registry → backend |

### L5 Logical states

See the state machines in [uml.md §5](uml.md#5-state-machines).

### L6 Logical sequence

See the sequence diagrams in [uml.md §4](uml.md#4-sequence-diagrams).

### L7 Logical information model

| Information element | Key | Relations |
|---------------------|-----|-----------|
| Tenant | tenant key / zone id | owns every other element |
| Functional location | location label | parent location |
| Equipment | equipment number | functional location, main work center |
| Work center | work center code | – |
| Spare part | equipment + item number | equipment |
| Maintenance notification | notification number | equipment / location, order |
| Maintenance order | order number | equipment / location, work center, notification, plan |
| Maintenance plan | plan number | items, orders |
| Maintenance item | id | plan, equipment / location, work center |
| User | tenant + user name | roles |
| Audit entry | – | tenant, actor |

### L8 Logical constraints

- Every element belongs to exactly one tenant; references never cross tenants.
- Business keys are unique per tenant; spare-part item numbers are unique per equipment.
- The location hierarchy is acyclic.
- Terminal states are sealed. *System* fields (release and completion stamps, scheduling counters, a notification's order) cannot be set by clients.

## P - Physical resource specification

### P1 Resource types

| Resource | Technology |
|----------|------------|
| Backend executable | D (ldc2), vibe.d 0.10.7, uim-framework 26.12, OpenSSL 3 |
| Frontend | OpenUI5 1.120 LTS, SAP Quartz themes |
| Web UI | Diet templates, tabler.io 1.0, htmx 2.0 |
| Approuter | `@sap/approuter` (Node.js 20) |
| Stores | memory, file (JSON), PostgreSQL (JSONB), MongoDB |
| Platform services | XSUAA (application plan, shared), saas-registry (application plan), postgresql-db |

### P2 Resource structure

```
mta uim-eam
├── eam-backend      (binary_buildpack, /api, /callback, /ui; requires eam-xsuaa, eam-db)
├── eam-approuter    (approuter.nodejs + Fiori resources; TENANT_HOST_PATTERN; requires eam-xsuaa, eam-backend-api)
├── eam-xsuaa        (xsuaa, shared tenant mode, xs-security.json)
├── eam-registry     (saas-registry; callbacks to eam-backend)
└── eam-db           (postgresql-db)
```

### P3 Resource connectivity

| From | To | Protocol |
|------|----|----------|
| Browser | Approuter / backend | HTTPS |
| Approuter | Backend | HTTPS, destination `eam-backend`, forwarded JWT |
| SaaS registry | Backend | HTTPS, client-credentials JWT with Platform scope |
| Backend | PostgreSQL / MongoDB | TLS (`sslmode=require`) / MongoDB wire protocol |
| Backend | ERP / alerting | Integration gateway (logged by default) |

### P4 Resource functions

| Resource | Functions |
|----------|-----------|
| eam-backend | All S4 functions, web UI, metadata, health, metrics |
| eam-approuter | Authentication, session, CSRF, static Fiori resources, tenant host resolution |
| eam-xsuaa | Token issuance per tenant zone, role collections |
| eam-registry | Subscription UI in the BTP cockpit, provisioning callbacks |

### P7 Data model (physical)

| Store | Layout |
|-------|--------|
| file | One JSON file per collection (`eam_functional_locations.json`, …, `eam_tenants.json`, users) |
| postgres | Table `eam_documents (collection, id, tenant_id, doc jsonb)`, index on `(collection, tenant_id)` |
| mongodb | One collection per entity, `_id` = key, index on `tenantId`, unique `username` per tenant |

### P8 Resource constraints

- 256 MB memory per CF module; 1 MiB request body limit.
- Build the backend on a `cflinuxfs4`-compatible system (Ubuntu 22.04, OpenSSL 3).
- `approuter/default-env.json` holds secrets for local runs only; it is git-ignored and never deployed.
