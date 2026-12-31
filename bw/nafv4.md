# BW Service — NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD060 -->

## Overview

This document describes the multi-tenant BW (Business Warehouse) service through the viewpoints of the **NATO Architecture Framework version 4 (NAFv4)**. The viewpoints are adapted to a cloud-native data warehouse application with a D / vibe.d backend, an SAP Fiori 3 / OpenUI5 frontend and an SAP approuter.

---

## C1 — Capability Taxonomy

### C1.1 Capabilities

| Capability | Sub-capability | Realised by |
|------------|----------------|-------------|
| Data Modeling | Master data and key figures | InfoAreas, InfoObjects (BW data types, units, texts, hierarchies, time dependency), hierarchies |
| Data Modeling | Persistence and virtual providers | advanced DataStore objects, CompositeProviders (union / join) |
| Data Integration | Extraction | DataSources (ODP, SAP HANA, file, OData, JDBC, BW extractor), full / delta |
| Data Integration | Transformation and load | transformations, data transfer processes (error handling, package size), data flows |
| Data Integration | Orchestration | process chains with schedules (hourly, daily, weekly, monthly), scheduler, *Run Now* |
| Operations | Run monitoring | run logs of chains, loads and query executions; success rate, records, durations |
| Analytics | Query execution | queries on providers with variables, simulated or remote analytic engine (`IQueryRuntime`) |
| Analytics | Data distribution | API definitions (OData, REST, InA, SQL), open hub destinations |
| Planning | Integrated planning | planning models, aggregation levels, functions, sequences, data slices (locking) |
| Governance | Object lifecycle | versions draft → active → revised → obsolete, four-eyes activation (scope Approve), sealing |
| Governance | Impact analysis | where-used, lineage up to six levels, delete and obsolescence guards |
| Governance | Data access control | analysis authorizations on characteristic values with validity |
| Platform | Multi-tenancy | provider and customer tenants, isolation, onboarding, suspension, offboarding |
| Platform | Identity and access | local JWT or XSUAA, password policy, lockout, users, built-in and custom roles, audit log |
| Platform | Situational awareness | notification inbox, *Needs Attention* list, central search |
| Platform | File storage | tenant file store with attachments to warehouse objects, SHA-256 integrity, quota, audited access |
| Platform | User experience | Fiori launchpad, user menu (profile, settings, EN / DE), help center, SSR web UI |

### C1.2 Capability dependencies

```text
Platform (Multi-tenancy, IAM) ──► every capability (tenant isolation, scopes)

Data Modeling ──► Data Integration ──► Operations (run monitor)
      │                  │
      └──────────────────┴──► Analytics / Planning ──► consumers (APIs, open hub)
Governance (versions, where-used, lineage, analysis authorizations) ──► all warehouse objects
```

---

## C2 — Enterprise Vision

BW provides a **shared data warehouse platform**. A provider operates the platform and serves its own organisation and its customer tenants. Each tenant models, loads and analyses its data in isolation, with its own users and roles.

### Strategic objectives

1. Keep productive models stable: changes become effective only after approval (activation), and the active version stays in use while a revision is prepared.
2. Make the impact of a change visible before it is made (where-used, lineage).
3. Make loads reliable and measurable: scheduled process chains, run logs, success rate and notifications on failure.
4. Control data access per characteristic value (analysis authorizations) and keep an audit trail.
5. Onboard a new customer warehouse in minutes (tenant with its first administrator), without operating a separate deployment.

---

## C3 — Capability to Organisation (roles)

| Organisational role | Built-in role | Scopes | Typical work |
|---------------------|---------------|--------|--------------|
| Auditor / stakeholder | Viewer | Display | read models, runs and queries |
| Business analyst | Analyst | Display, Analyze | execute queries |
| Data modeler | Modeler | Display, Edit, Analyze | InfoObjects, DataStore objects, providers, queries |
| Data engineer | DataEngineer | Display, Integrate | sources, transformations, DTPs, process chains; run loads |
| Planner | Planner | Display, Analyze, Plan | planning objects |
| BW architect | BwArchitect | all warehouse scopes + Approve | activate objects, mark them obsolete |
| Tenant administrator | Administrator | all except TenantAdmin | users, custom roles, analysis authorizations, audit, metrics |
| Platform operator | PlatformOperator | Display, TenantAdmin | tenant lifecycle (provider tenant only) |

A tenant can define custom roles from all scopes except `TenantAdmin`. The last administrator of a tenant cannot be removed or demoted.

---

## C4 — Standard Profiles

| Standard | Application |
|----------|-------------|
| SAP BW/4HANA modeling concepts | InfoObjects, aDSO, CompositeProvider, transformation, DTP, process chain, analysis authorization |
| ODP, OData V2 / V4, InA, SQL | source and API protocols described by DataSources and API definitions |
| HTTP/REST, JSON (RFC 8259), OpenAPI 3.0.3 | service API (`/api/v1/openapi.json`), remote analytic engine |
| JWT (RFC 7519), OAuth 2.0 / XSUAA | local HS256 tokens or RS256 tokens issued by XSUAA |
| PBKDF2-HMAC-SHA256 | password hashing |
| SAP Fiori 3 design (sap_horizon), OpenUI5 1.120 | frontend |
| MTA, Cloud Foundry, OCI, Kubernetes | deployment |
| ISO/IEC 27001, SOC 2 | audit trail and access control requirements |

---

## C7 — Service View

### C7.1 Services provided

| Service | Interface (`/api/v1/…`) | Required scope | Consumer |
|---------|------------------------|----------------|----------|
| Authentication | `auth/login`, `auth/refresh`, `auth/logout`, `auth/me`, `auth/tenant`, `auth/password`, `auth/profile`, `auth/config` | — / any | Fiori app, web UI, scripts |
| Identity and access | `iam/users`, `iam/roles`, `iam/scopes`, `iam/directory`, `iam/audit` | Admin | tenant administrators |
| File storage | `files`, `files/{id}`, `files/{id}/content`, `files/usage` | Display / contributor scopes / Approve | modelers, engineers |
| Tenant management | `platform/tenants` | TenantAdmin | platform operators |
| Entity services | `bw/{info-areas, info-objects, hierarchies, adsos, composite-providers, data-sources, transformations, data-transfer-processes, process-chains, data-flows, run-logs, queries, planning-objects, open-hub-destinations, api-definitions, analysis-authorizations}` | Display / Edit / Integrate / Plan / Admin; Approve for activation | Fiori app, web UI, integrations |
| Warehouse operations | `bw/queries/{id}/execute`, `bw/process-chains/{id}/run`, `bw/{set}/{id}/where-used`, `bw/{set}/{id}/lineage`, `bw/{set}/{id}/runs`, `bw/api-catalog`, `bw/search/models` | Analyze / Integrate / Display | users, reporting tools |
| Launchpad | `bw/overview`, `bw/search`, `bw/notifications` | Display | Fiori launchpad, shell bar |
| Metadata | `bw/$metadata`, `openapi.json` | — | generic UI, API clients |
| Operations | `health`, `metrics` | — / Admin | probes, monitoring |

### C7.2 Service dependencies

```text
BW service
  ├── consumes  identity (local IAM or SAP XSUAA via approuter, tenant = zid)
  ├── consumes  analytic engine (IQueryRuntime: built-in simulation or remote HTTP engine, BW_QUERY_RUNTIME_URL)
  ├── uses      storage: memory | file | PostgreSQL (bw_documents) | MongoDB
  ├── provides  integration trigger "chain-failure-ticket" (IIntegrationGateway, default: log)
  └── provides  notifications and KPIs to warehouse users
```

---

## C8 — Motivation View

### C8.1 Drivers

| Driver | Category | Description |
|--------|----------|-------------|
| Data governance | external | changes to productive models need approval and an audit trail |
| Reporting reliability | internal | failed loads must be visible and reported immediately |
| Managed analytics business | internal | the provider serves several customers: multi-tenancy with isolation |
| Change impact | internal | modelers must see what a change affects before it is made |
| Operability | internal | a single binary, configurable storage, BTP and Kubernetes deployment |

### C8.2 Goals and objectives

| Goal | Measurable objective |
|------|----------------------|
| Stable productive models | only users with Approve activate; active objects referencing drafts cannot be activated |
| Reliable loads | chain success rate on the launchpad; every failure notifies integrators and appears under *Needs Attention* |
| Impact transparency | where-used on every object page; used objects cannot be deleted or marked obsolete |
| Isolation | no endpoint returns data of another tenant (covered by use-case tests and the smoke test) |
| Accountability | logins, user, role and tenant changes and activations are recorded |

### C8.3 Constraints

| Constraint | Type | Description |
|------------|------|-------------|
| No data plane | technical | the service manages metadata and orchestration; loads are simulated, query results come from the simulated or a remote engine |
| Document store | technical | objects are stored as JSON documents per tenant |
| Scheduler | technical | runs in-process; with several instances only one should schedule |
| XSUAA tenant mode | deployment | `dedicated`: tenants are managed in the application; SaaS subscription callbacks are not implemented |
| Languages | UX | English and German |

---

## L — Logical View

### L1 — Logical nodes

```text
┌──────────────┐   ┌──────────────────────────────────────────────────────────────────────────────┐
│   Browser    │   │ BW service (one process, vibe.d)                                             │
│ Fiori app /  │──►│ presentation:  http (REST, pipeline: auth → tenant → scope, i18n errors)     │
│ web UI       │   │                web (Diet / tabler.io SSR)   cli (--check-config …)           │
└──────────────┘   │ application:   ManageEntities<T> · WarehouseOperations · Authentication      │
       ▲           │                ManageUsers · ManageRoles · ManageTenants · Notifications     │
       │           │                Overview · Search · ReferenceRegistry                         │
┌──────┴───────┐   │ domain:        entities · enumerations · status policy · schedule · validator│
│  Approuter   │   │ ports:         repositories · storages · messaging · gateways (query runtime)│
│  (XSUAA)     │   │ infrastructure: config · JWT/XSUAA · PBKDF2 · clients · workers · container  │
└──────────────┘   │ persistence:   tenant-scoped document repositories · storages · mappers      │
                   └───────────────┬──────────────────────────────────────┬───────────────────────┘
                                   ▼                                      ▼
                  memory | file | PostgreSQL | MongoDB        analytic engine (simulated | HTTP)
```

### L2 — Information flow: from source to query

```text
model (InfoObjects, aDSO, provider) ──► activate (Approve; dependencies active)
data flow (DataSource ──► transformation ──► DTP) ──► process chain (schedule) ──► activate
scheduler / Run Now ──► steps load in order ──► run logs ──► chain status, aDSO record count
      ├── failure ──► remaining steps skipped ──► notification + "chain-failure-ticket" + Needs Attention
      └── success ──► notification to the starter
query (variables) ──► analytic engine ──► result rows ──► run log, execution count, KPIs
```

---

## P — Physical Resource View

| Resource | Specification | Notes |
|----------|---------------|-------|
| Container image | Alpine 3.20, LDC build, multi-stage | `Dockerfile` / `Containerfile` |
| Port | 8290/TCP | `BW_PORT` / `PORT` |
| CPU request / limit | 100m / 500m | `k8s/deployment.yaml` |
| Memory request / limit | 64 Mi / 256 Mi | `k8s/deployment.yaml` |
| Volume | 1 Gi PVC for the file store | `/app/backend/data/store` |
| Probes | `GET /api/v1/health` (liveness 10 s / 30 s, readiness 5 s / 10 s) | `503` if storage is unavailable |
| Secrets | `bw-secrets`: `BW_JWT_SECRET`, `BW_ADMIN_PASSWORD`, database URLs, `BW_QUERY_RUNTIME_BEARER_TOKEN` | Kubernetes Secret or BTP service bindings |
| SAP BTP | MTA `uim-bw`: backend, frontend, approuter, XSUAA (`application` plan), PostgreSQL | `mbt build && cf deploy` |
