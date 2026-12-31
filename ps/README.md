# Project System (PS)

<!-- markdownlint-disable MD013 MD060 -->

PS plans, runs and monitors projects: the work breakdown structure, the network of activities, milestones, costs and budgets. Costs, progress and budget consumption roll up to the project, and budget control rejects postings that exceed the released budget. Decisions such as releasing a project or approving a budget are reserved for the project manager. The feature set is modelled on [SAP S/4HANA Project System](https://help.sap.com/docs/SAP_S4HANA_ON-PREMISE/4dd8cb7b1c484b4b93af84d00f60fdb8/1ad4b65334e6b54ce10000000a174cb4.html?locale=en-US).

The project has four parts:

- a D / vibe.d 0.10.7 backend in hexagonal (clean) architecture
- an SAP Fiori 3 / OpenUI5 frontend in English and German
- a server-rendered web interface (tabler.io, htmx) under `/ui`, in English and German
- an SAP approuter for SAP BTP / Cloud Foundry

All data is isolated per tenant.

| Document                                               | For                                               |
| ------------------------------------------------------ | ------------------------------------------------- |
| [User guide](backend/docs/user-guide.md)               | Project teams, planners, project managers         |
| [Administration guide](backend/docs/administration.md) | Operators and tenant administrators               |
| [Architecture specification](backend/docs/architecture.md) | Developers: web interface, files, data model (phases 1 and 2 of 6 are implemented) |
| [NAF v4](naf.md)                                       | Architecture viewpoints                           |
| [UML](uml.md)                                          | Packages, domain model, sequences, state machines |

## Quick start

```bash
cd backend
dub build
PS_ADMIN_PASSWORD='Admin-Pass-2026' PS_DEMO_PASSWORD='Demo-Pass-2026' ./build/uim-ps-platform-service
```

Open [http://localhost:8121/](http://localhost:8121/) for the Fiori app or [http://localhost:8121/ui/](http://localhost:8121/ui/) for the web interface. Both use the same data, users and rules; they have separate sign-ins.

| Tenant                        | Users                                                                               |
| ----------------------------- | ----------------------------------------------------------------------------------- |
| empty or `default` (provider) | `admin` (admin password); `member`, `planner`, `manager`, `viewer` (demo password)  |
| `acme`                        | `admin`, `planner` (demo password)                                                  |

The demo data has seven projects in every status, from a new production hall in Hamburg to an ERP migration in Switzerland. The `acme` tenant (ACME Engineering) has its own small project.

The browser loads OpenUI5 1.120 from `sdk.openui5.org`, and tabler.io and htmx from `cdn.jsdelivr.net`. To run the frontend without a backend, open `index.html?mock=true`.

## What it does

- **Projects**: customer, overhead cost, capital investment and maintenance projects.
  - Created → released → technically completed → closed. A project can be locked and unlocked.
  - A locked or closed project freezes everything that belongs to it.
  - A project is closed only when all its WBS elements and activities are finished.
- **Work breakdown structure**: a hierarchy of WBS elements. Levels are calculated and cycles rejected. Elements are released after their project and closed after everything below them.
- **Activities**: planned and actual work in hours, dates and predecessors (no cycles).
  - The project team confirms work. Progress follows from actual and planned work and reaches 100 % with the confirmation.
- **Milestones**: project, billing and payment milestones. Reaching a billing or payment milestone notifies the project manager with the amount.
- **Costs**: planned, committed and actual costs by category, on the project, a WBS element or an activity. Actual and committed costs need a released project.
- **Budgets**: for a project or a WBS element with everything below it, optionally for one fiscal year.
  - Current budget = original + supplement − return + transfer.
  - Planned → approved → released ↔ locked. Every step is a decision.
  - With *Budget Control* switched on, postings beyond a released budget are rejected. A locked budget accepts no further costs at all.
  - A project is flagged from 90 % and counts as exceeded above 100 %.
- **Reports**: project structure and cost report on the project page.
- **Launchpad**: what needs attention, key figures, costs and budgets per currency, pending decisions, projects at risk and next milestones.
- **Header**: central search, notifications, help for the current page, and a user menu with language (English / German), profile, settings, password change and sign-out.
- **Identity**: sign-in with lockout and password policy, six built-in roles, custom roles per tenant and an audit log.
- **Web interface** (`/ui`): launchpad, lists, object pages, project structure, cost report, search, notifications, profile, settings and help as HTML pages. Users, roles and tenants are maintained in the Fiori app.
- **Multi-tenancy**: platform operators onboard, suspend and offboard tenants, with user limits and a retention period for notifications.

## Roles

| Role             | Scopes                                      |
| ---------------- | ------------------------------------------- |
| Viewer           | Display                                     |
| TeamMember       | Display, Collaborate                        |
| ProjectPlanner   | Display, Collaborate, Edit                  |
| ProjectManager   | Display, Collaborate, Edit, Approve         |
| Administrator    | all of the above and Admin                  |
| PlatformOperator | Display, TenantAdmin (provider tenant only) |

| Scope         | Allows                                                                                                                 |
| ------------- | ---------------------------------------------------------------------------------------------------------------------- |
| `Display`     | read all project data                                                                                                  |
| `Collaborate` | confirm released activities (work, dates, description) and report milestones                                           |
| `Edit`        | maintain projects, WBS elements, activities, milestones, costs and planned budgets; complete projects                  |
| `Approve`     | release, lock, unlock, reopen and close projects; approve, release and lock budgets, and change them after approval    |
| `Admin`       | users, roles, audit log and metrics of the own tenant                                                                  |
| `TenantAdmin` | tenant lifecycle; cannot be granted in custom roles                                                                    |

## API

Paths are relative to `/api/v1/`. Everything except `health`, `openapi.json`, `ps/$metadata`, `auth/config` and `auth/login` needs `Authorization: Bearer <token>`. The tenant comes from the token. `Accept-Language: de` returns German messages.

| Area            | Endpoints                                                                                                                                                                          |
| --------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Session         | `GET auth/config`, `POST auth/login`, `POST auth/refresh`, `POST auth/logout`, `GET auth/me`, `GET auth/tenant`, `POST auth/password`, `GET/PUT/PATCH auth/profile`                 |
| Entities        | `GET/POST ps/{set}` and `GET/PUT/PATCH/DELETE ps/{set}/{id}` for `projects`, `wbs-elements`, `network-activities`, `milestones`, `costs`, `budgets`                                 |
| Reports         | `GET ps/projects/{id}/structure`, `GET ps/projects/{id}/cost-report`                                                                                                               |
| Shell           | `GET ps/overview`, `GET ps/search?q=`, `GET/DELETE ps/notifications`, `POST ps/notifications/read-all`, `POST ps/notifications/{id}/read`, `DELETE ps/notifications/{id}`           |
| Users and roles | `GET/POST iam/users`, `GET/PUT/PATCH/DELETE iam/users/{id}`, the same for `iam/roles`, `GET iam/scopes`, `GET iam/directory`, `GET iam/audit`                                      |
| Tenants         | `GET/POST platform/tenants`, `GET/PUT/PATCH/DELETE platform/tenants/{id}`                                                                                                          |
| System          | `GET health` (also `/health`), `GET metrics`, `GET openapi.json`, `GET ps/$metadata`                                                                                               |

Lists accept `search`, `status`, any field as a filter (`projectId=PRJ-1001`, `overdue=true`), `orderby`, `$top` and `$skip`.

A status change is an ordinary `PUT` or `PATCH` with `{"status": "…"}`. The backend checks the lifecycle and the scope.

```bash
API=localhost:8121/api/v1
TOKEN=$(curl -s $API/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"manager","password":"Demo-Pass-2026"}' | jq -r .access_token)
curl -s $API/ps/projects/PRJ-1001/cost-report -H "Authorization: Bearer $TOKEN"
curl -s -X PATCH $API/ps/budgets/BDG-4001 -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"status":"approved"}'
```

## Changes for clients of the previous version

The entity paths under `/api/v1/ps/` are the same, but these points are not compatible:

- Every call needs a token. The tenant comes from the token; `X-Tenant-Id` is ignored.
- Lists return `{count, total, resources}` with the objects of the own tenant only.
- Amounts, work and progress are numbers and flags are booleans, no longer strings.
- `budgetStatus` is now `status`; the milestone category `project_` is written `project`.
- Status changes follow the lifecycle and need the right scope. References must exist, and objects that are still referenced cannot be deleted (`409`).
- Calculated fields are ignored in requests: totals, `progress`, `level`, `remainingWork`, `remainingCost`, `currentBudget`, `assignedBudget`, `availableBudget`, `budgetUsage`, `budgetHealth` and `overdue`.
- Errors have the form `{"error": {code, messageKey, message, details}}`.

## Configuration

Settings are read in this order, and later sources win:

1. `backend/config/default.json`, or the file named in `PS_CONFIG`
2. environment variables
3. `VCAP_SERVICES`

`./build/uim-ps-platform-service --check-config` prints the result with masked secrets.

| Variable                                              | Default                                        | Meaning                                                                                                                     |
| ----------------------------------------------------- | ---------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------- |
| `PS_HOST`, `PS_PORT` (`PORT`)                         | `0.0.0.0`, `8121`                              | listener                                                                                                                    |
| `PS_STORAGE`                                          | `memory`                                       | `memory` (lost at restart), `file`, `postgres` or `mongodb`; a database bound through `VCAP_SERVICES` is used automatically |
| `PS_STORAGE_PATH`, `PS_STORAGE_CACHE`                 | `data/store`, `true`                           | folder of the file store; read cache for databases (turn off for several instances)                                         |
| `PS_POSTGRES_URL` (`DATABASE_URL`)                    |                                                | PostgreSQL connection                                                                                                       |
| `PS_MONGO_URL` (`MONGODB_URI`), `PS_MONGO_DB`         | `mongodb://localhost:27017`, `ps`              | MongoDB connection                                                                                                          |
| `PS_AUTH_MODE`                                        | `local`                                        | `local` (signed JWT) or `xsuaa`                                                                                             |
| `PS_JWT_SECRET`, `PS_JWT_ISSUER`, `PS_TOKEN_TTL_MINUTES` | random, `uim-ps`, `60`                      | tokens; set a secret of at least 32 characters in production                                                                |
| `PS_PASSWORD_ITERATIONS`                              | `100000`                                       | PBKDF2 rounds of the password hash                                                                                          |
| `PS_ADMIN_USER`, `PS_ADMIN_PASSWORD`                  | `admin`, generated                             | first administrator                                                                                                         |
| `PS_DEMO_PASSWORD`, `PS_SEED_DEMO`, `PS_DEMO_TENANT`  | unset, `true`, `true`                          | demo users, demo data, demo tenant `acme` (created only with a demo password)                                               |
| `PS_PROVIDER_TENANT`                                  | `default`                                      | key of the provider tenant                                                                                                  |
| `PS_HOUSEKEEPING_MINUTES`                             | `5`                                            | interval of the overdue check and housekeeping                                                                              |
| `PS_FRONTEND_PATH`, `PS_CORS_ORIGINS`, `PS_LOG_LEVEL` | `../frontend`, `http://localhost:8080`, `info` | static files, CORS, logging                                                                                                 |
| `PS_SECURE_COOKIES`                                   | `false`                                        | session cookie of the web interface only over HTTPS; switch on behind TLS                                                   |

## Structure

```text
mta.yaml                   deployment descriptor for SAP BTP
approuter/                 routes, XSUAA scopes and roles
k8s/                       ConfigMap, Deployment, Service
backend/
  config/                  default settings
  data/i18n, data/seed     messages and texts of the web interface (English, German), demo data
  views/, public/          Diet templates, stylesheet and script of the web interface (compiled into the binary)
  docs/                    user and administration guide, architecture specification
  tests/                   use-case tests, smoke.sh, web_smoke.py
  source/uim/platform/ps/
    domain/                entities, lifecycle rules (StatusPolicy), validation, PsEngine (progress, schedule, budgets)
    application/           use cases (generic entity interactor, project operations, overview, search, IAM, tenants), DTOs, metadata
    ports/                 interfaces: repositories, storages, messaging, gateways, services
    infrastructure/        configuration, security, logging, monitoring, workers, wiring
    persistence/           repositories; memory, file, PostgreSQL and MongoDB stores
    presentation/          http (REST, OpenAPI), odata ($metadata), web (pages under /ui), command line
frontend/                  views, controllers, models, controls, i18n, mock data, QUnit tests
```

Forms, lists, validation, `$metadata` and the OpenAPI document are generated from the annotated entity structs. To add a field, add it to the entity and its label to the frontend i18n files. The web interface reads the same labels from there.

## Tests

```bash
cd backend
dub test                                                             # unit and use-case tests
BASE=http://localhost:8121 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # HTTP checks, once per fresh start with demo data
BASE=http://localhost:8121 ADMIN_PW='…' DEMO_PW='…' tests/web_smoke.py   # the same for /ui, on its own fresh start
```

The frontend tests run in the browser at `/test/unit/unitTests.qunit.html`. The mock data in `frontend/localService/` is a snapshot of the demo tenant.

## Deployment

- **Container**: `docker build -t uim-platform/ps .` (or `podman build -f Containerfile .`), with a volume at `/app/backend/data/store` for the file store.
- **Kubernetes**: create the secret `ps-secrets`, then `kubectl apply -f k8s/`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-ps_1.0.0.mtar`.

The [administration guide](backend/docs/administration.md) covers each of them, including what is still needed for subscriptions from other BTP subaccounts.

## License

Apache-2.0
