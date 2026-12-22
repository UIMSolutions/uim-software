# BW – Business Warehouse

<!-- markdownlint-disable MD013 MD060 -->

A multi-tenant Business Warehouse service: a **D / vibe.d 0.10.7** backend in hexagonal (clean) architecture, an **SAP Fiori 3 / OpenUI5** frontend, a server-side rendered **tabler.io** web UI and an **SAP approuter** for deployment on SAP BTP / Cloud Foundry.

It holds the models of a data warehouse (InfoAreas, InfoObjects, hierarchies, DataStore objects, CompositeProviders), the data flows that load them (DataSources, transformations, data transfer processes, process chains), and the objects that consume them (queries, planning objects, APIs, open hub destinations), with object versions, a scheduler, a run monitor, where-used and lineage. All data is isolated per tenant.

| Guide | For |
|-------|-----|
| [User guide](backend/docs/user-guide.md) | Modelers, data engineers, analysts, planners, architects |
| [Administration guide](backend/docs/administration.md) | Operators: build, configuration, tenants, users, deployment |
| [NAFv4](nafv4.md) | Architecture viewpoints (capabilities, services, nodes) |
| [UML](uml.md) | Packages, domain model, sequences, state machines |

## Features

### Warehouse

- **Modeling**: InfoAreas; InfoObjects (characteristics, key figures, units, time and technical characteristics, with BW data types CHAR, NUMC, DATS, TIMS, CURR, QUAN, DEC, INT4, FLTP); hierarchies; advanced DataStore objects (standard, staging, data mart, direct update); CompositeProviders (union, inner join, left outer join). Amounts and quantities need a unit InfoObject. Technical names are unique per tenant and stored in upper case.
- **Data integration**: DataSources (ODP, SAP HANA, file, OData, JDBC, BW extractor) with full / delta methods, transformations, data transfer processes (DTP) with error handling and package size, data flows as documentation, open hub destinations.
- **Process chains** run DTPs in sequence: manually (*Run Now*) or scheduled hourly, daily, weekly (Monday) or monthly (1st) at a start time. The scheduler starts due chains. When a step fails (for example a non-file source without an endpoint), the remaining steps are skipped and the chain fails. **Loads are simulated** (deterministic record counts); there is no data plane.
- **Run monitor**: every chain run, load and query execution writes a run log (`RUN-000001`, status, records, duration, message); chain runs reference their step runs. Old run logs are purged.
- **Queries** (query, workbook, KPI) on a provider, with characteristics in rows, key figures in columns and required variables. *Execute* returns result rows from the analytic engine. Without `BW_QUERY_RUNTIME_URL` a built-in simulated engine returns deterministic sample rows; otherwise the request is sent to a remote engine over HTTP.
- **Planning objects** (models, aggregation levels, functions, sequences, data slices), **API definitions** (OData V4/V2, REST, InA, SQL; internal / partner / external) and **analysis authorizations** (row-level restrictions on characteristic values, assigned to users, with validity).
- **Object versions** for all models: draft → active (scope Approve) → revised (automatically on a change of an active object) → active again; active / revised → obsolete (Approve; sealed, terminal). An object can only be activated when the objects it references are active. Objects that are still used cannot be deleted, and objects used by active objects cannot be marked obsolete.
- **Where-used and lineage**: every object page lists the objects that reference it. Lineage walks dependencies upstream (uses) and downstream (used by) up to six levels.
- **Launchpad**: needs attention (failed chains and loads, expiring analysis authorizations, chains that never ran, draft InfoObjects, revised providers, locked data slices), operations KPIs of the last 24 hours (chain runs, success rate, loaded records, query executions), recent runs, next scheduled chains, object versions, source systems and top queries.

### Platform

- **Multi-tenancy**: one provider tenant (`default`) plus customer tenants, with all data isolated per tenant. Platform operators onboard a tenant together with its first administrator, and can suspend, resume and offboard tenants (offboarding purges the tenant's data). Users sign in with a tenant key.
- **Identity and access management**:
  - Local JWT login, password change with a password policy, and account lockout (5 failed attempts lock the account for 15 minutes).
  - User management.
  - **Role management**: eight built-in roles plus custom roles per tenant, built from scopes.
  - An audit log.
  - With XSUAA on SAP BTP, role collections replace local users.
- **File storage**: flat files, mappings and specifications per tenant, uploaded on the *Files* page or attached to any object. Each file stores a SHA-256 digest. Uploads, downloads and deletions are audited. A per-file limit and a tenant quota apply. Downloads are always sent as sandboxed attachments.
- **Notifications**: a personal inbox (chain failed / succeeded for the user who started or is notified, objects activated or obsolete, analysis authorization assigned) with read and dismiss actions, plus the *Needs Attention* list.
- **Central search** in the shell bar across all entity sets (technical name, name, description).
- **User menu**: profile, settings, language (English / German), password change, Users and Roles, Tenants, Help, sign out.
- **In-app help**: context help on every page and a help center with topics in English and German.
- **OpenAPI 3** at `/api/v1/openapi.json`, and entity metadata at `/api/v1/bw/$metadata` (fields, references, edit scope, versioning), which drives the generic list and detail pages.

## Roles and scopes

| Scope | Allows |
|-------|--------|
| `Display` | read all warehouse data |
| `Edit` | modeling: InfoAreas, InfoObjects, hierarchies, DataStore objects, CompositeProviders, queries |
| `Integrate` | DataSources, transformations, DTPs, process chains, data flows, open hub; run chains |
| `Analyze` | execute queries |
| `Plan` | planning objects |
| `Approve` | activate objects, mark them obsolete; change or delete any file |
| `Admin` | users, roles, analysis authorizations, audit log, metrics of the own tenant |
| `TenantAdmin` | tenant lifecycle (provider tenant only; not grantable to custom roles) |

| Built-in role | Scopes |
|---------------|--------|
| Viewer | Display |
| Analyst | Display, Analyze |
| Modeler | Display, Edit, Analyze |
| DataEngineer | Display, Integrate |
| Planner | Display, Analyze, Plan |
| BwArchitect | Display, Edit, Integrate, Analyze, Plan, Approve |
| Administrator | all except TenantAdmin |
| PlatformOperator | Display, TenantAdmin |

## Repository layout

```text
mta.yaml                  MTA descriptor (backend, frontend, approuter, XSUAA, database)
backend/                  D / vibe.d service
  config/default.json     defaults (overridden by environment and VCAP_SERVICES)
  data/i18n/              message and UI bundles (EN / DE, compiled in)
  data/seed/demo.json     demo data per tenant (sales, finance and planning scenario)
  source/uim/platform/bw/
    domain/               entities (modeling, integration, analytics), enumerations, status policy,
                          lifecycle stamps, schedule, validation, exceptions
    application/          use cases (entities, warehouse operations, auth, users, roles, tenants,
                          notifications, search, overview), services (references, authorization), DTOs
    ports/                repositories, storages, messaging (domain events), gateways (query runtime)
    infrastructure/       configuration, security (JWT / XSUAA, PBKDF2), logging, monitoring,
                          clients (analytic engine), workers (scheduler, housekeeping), DI container
    persistence/          document repositories, storages (memory, file, postgres, mongodb, cache), records, mappers
    presentation/         http (REST controllers, pipeline, OpenAPI), web (Diet / tabler.io SSR), cli
  views/                  Diet templates of the web UI (/ui/)
  tests/                  use-case tests, smoke.sh
frontend/                 OpenUI5 app (Fiori 3, sap_horizon)
  view/ controller/       Launchpad, EntityList, EntityDetail, Users (users + roles), Tenants, Help, Login, Search
  view/fragments/         UserMenu, Notifications, Profile, Settings, Password, UserDialog, RoleDialog, TenantDialog
  model/                  session (JWT + tenant), formatter, attention, mock server
  i18n/                   EN / DE
  localService/           metadata and mock data (snapshot of the demo tenant)
  test/                   QUnit tests
approuter/                SAP approuter (xs-app.json, xs-security.json)
examples/                 scripted data flow scenario and quick smoke test
k8s/                      ConfigMap, Deployment, Service
```

## Quick start

```bash
cd backend
dub build
BW_SEED_DEMO=true BW_DEMO_TENANT=true \
BW_ADMIN_PASSWORD='Admin-Pass-2026' BW_DEMO_PASSWORD='Demo-Pass-2026' \
  ./build/uim-bw-platform-service
```

Open <http://localhost:8290/> for the Fiori app or <http://localhost:8290/ui/> for the web UI.

| Tenant | Users (demo password) |
|--------|-----------------------|
| *(empty)* = `default` (provider) | `admin` (admin password, Administrator + PlatformOperator), `modeler`, `engineer`, `analyst`, `planner`, `architect`, `viewer` |
| `acme` | `admin`, `analyst` |

Run the frontend standalone with mock data: `cd frontend && npm install && npm start`, then open `index.html?mock=true`.

## API overview

All endpoints except health, metadata, OpenAPI, `auth/config` and `auth/login` need `Authorization: Bearer <token>`. The tenant comes from the token. `Accept-Language: de` returns German messages.

| Area | Endpoints |
|------|-----------|
| Auth | `GET auth/config`, `POST auth/login {tenant, username, password}`, `POST auth/refresh`, `POST auth/logout`, `GET auth/me`, `GET auth/tenant`, `POST auth/password`, `GET/PUT/PATCH auth/profile` |
| IAM (Admin) | `GET/POST iam/users`, `GET/PUT/PATCH/DELETE iam/users/{id}`, `GET iam/directory`, `GET/POST iam/roles`, `GET/PUT/PATCH/DELETE iam/roles/{id}`, `GET iam/scopes`, `GET iam/audit` |
| Files | `GET/POST files` (multipart field `file`, optional `description`, `entitySet`, `entityId`), `GET files/usage`, `GET/PATCH/DELETE files/{id}`, `GET files/{id}/content` |
| Tenancy (TenantAdmin) | `GET/POST platform/tenants`, `GET/PUT/PATCH/DELETE platform/tenants/{id}` |
| Entities | `GET/POST bw/{set}`, `GET/PUT/PATCH/DELETE bw/{set}/{id}` for `info-areas`, `info-objects`, `hierarchies`, `adsos`, `composite-providers`, `data-sources`, `transformations`, `data-transfer-processes`, `process-chains`, `data-flows`, `run-logs`, `queries`, `planning-objects`, `open-hub-destinations`, `api-definitions`, `analysis-authorizations`. Lists support `search`, `status`, any field as a filter, `orderby`, `$top` and `$skip` |
| Operations | `POST bw/queries/{id}/execute {variables, language}`, `POST bw/process-chains/{id}/run`, `GET bw/{set}/{id}/where-used`, `GET bw/{set}/{id}/lineage?depth=`, `GET bw/{set}/{id}/runs`, `GET bw/api-catalog`, `GET bw/search/models`, `GET bw/data-flows/by-source/{id}`, `GET bw/queries/by-provider/{id}`, `POST bw/query-executions {queryId, …}` |
| Launchpad | `GET bw/overview`, `GET bw/search?q=`, `GET/DELETE bw/notifications`, `POST bw/notifications/read-all`, `POST bw/notifications/{id}/read`, `DELETE bw/notifications/{id}` |
| System | `GET health`, `GET metrics` (Admin), `GET openapi.json`, `GET bw/$metadata` |

Paths are relative to `/api/v1/`. Example:

```bash
TOKEN=$(curl -s -X POST localhost:8290/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"analyst","password":"Demo-Pass-2026"}' | jq -r .access_token)
curl -s -X POST localhost:8290/api/v1/bw/queries/Q-SALES/execute -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"variables":{"VAR_YEAR":"2026"}}'
```

## Configuration

Precedence: `backend/config/default.json` (or `BW_CONFIG`) → environment → `VCAP_SERVICES`.

| Variable | Default | Description |
|----------|---------|-------------|
| `BW_HOST` / `BW_PORT` (`PORT`) | `0.0.0.0` / `8290` | bind address and port |
| `BW_STORAGE` (`BW_REPOSITORY`) | `file` | `memory`, `file`, `postgres`, `mongodb` |
| `BW_STORAGE_PATH`, `BW_STORAGE_CACHE` | `data/store`, `true` | file store location, read cache (disable for several instances) |
| `BW_POSTGRES_URL` (`DATABASE_URL`), `BW_MONGO_URL` (`MONGODB_URI`), `BW_MONGO_DB` | | database connections |
| `BW_FILES_STORAGE`, `BW_FILES_PATH` | `auto`, `data/files` | file content store: `memory`, `filesystem`, or `auto` (memory with the memory store, else filesystem) |
| `BW_FILES_MAX_MB`, `BW_FILES_QUOTA_MB` | `25`, `1024` | largest upload, storage quota per tenant (`0` = unlimited); the HTTP request limit follows the upload limit |
| `BW_AUTH_MODE` | `local` | `local` (JWT HS256) or `xsuaa` |
| `BW_JWT_SECRET`, `BW_JWT_ISSUER`, `BW_TOKEN_TTL_MINUTES` | random per start, `uim-bw`, `60` | token settings; always set the secret in production |
| `BW_ADMIN_USER`, `BW_ADMIN_PASSWORD` | `admin`, generated | bootstrap administrator of the provider tenant |
| `BW_DEMO_PASSWORD`, `BW_SEED_DEMO` | unset, `true` | demo users (only with a demo password) and demo data (into empty collections) |
| `BW_PROVIDER_TENANT`, `BW_DEMO_TENANT` | `default`, `false` | provider tenant key, demo tenant `acme` |
| `BW_QUERY_RUNTIME_URL`, `BW_QUERY_RUNTIME_BEARER_TOKEN`, `BW_QUERY_RUNTIME_TIMEOUT_SECONDS` | empty, empty, `15` | remote analytic engine for query execution (empty URL = built-in simulated engine) |
| `BW_SCHEDULER_SECONDS` | `60` | interval of the scheduler (due process chains, run log and notification housekeeping; minimum 10) |
| `BW_FRONTEND_PATH`, `BW_CORS_ORIGINS`, `BW_LOG_LEVEL` | | static frontend, CORS, log level |

`./build/uim-bw-platform-service --check-config` prints the effective configuration (with secrets masked).

## Tests

```bash
cd backend
dub test                                                                        # 33 modules: domain, use cases (tests/), config, web models
BASE=http://localhost:8290 ADMIN_PW=… DEMO_PW=… tests/smoke.sh                  # ~69 HTTP checks against a fresh start
BASE_URL=http://localhost:8290 PASSWORD=… ../examples/smoke-test.sh             # scripted data flow scenario
```

The frontend QUnit tests are in `frontend/test/` (`test/unit/unitTests.qunit.html`).

## Deployment

- **Container**: `docker build -t uim-platform/bw .`; mount a volume at `/app/backend/data/store` for the file store.
- **Kubernetes**: `kubectl apply -f k8s/` (configure `k8s/configmap.yaml` and create the Secret `bw-secrets` first).
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-bw_1.0.0.mtar`. The approuter is the single entry point. XSUAA (`approuter/xs-security.json`) defines the scopes, role templates and role collections `BW_Viewer`, `BW_Analyst`, `BW_Modeler`, `BW_DataEngineer`, `BW_Planner`, `BW_Architect`, `BW_Administrator` and `BW_PlatformOperator`. The tenant of a request is the token's `zid`.

## License

Apache-2.0 – Copyright © 2018-2026, Ozan Nurettin Süel
