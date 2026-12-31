# Asset Strategy and Performance Management (ASPM)

<!-- markdownlint-disable MD013 MD060 -->

ASPM brings together everything needed to decide how each piece of equipment is maintained. That means the asset register (functional locations, models, equipment), the risk and criticality of every asset, the failure mode and effects analysis (FMEA), the maintenance instructions and the condition readings that show how the assets perform. Decisions such as approving an assessment, accepting a risk or decommissioning equipment are reserved for the asset manager. The feature set is modelled on SAP Asset Strategy and Performance Management.

The project has four parts:

- a D / vibe.d 0.10.7 backend in hexagonal (clean) architecture
- a server-side rendered [tabler.io](https://tabler.io) web UI
- an SAP Fiori 3 / OpenUI5 frontend
- an SAP approuter for SAP BTP / Cloud Foundry

All data is isolated per tenant.

| Document                                               | For                                                  |
| ------------------------------------------------------ | ---------------------------------------------------- |
| [User guide](backend/docs/user-guide.md)               | Technicians, reliability engineers, asset managers   |
| [Administration guide](backend/docs/administration.md) | Operators and tenant administrators                  |
| [NAF v4](naf.md)                                       | Architecture viewpoints                              |
| [UML](uml.md)                                          | Packages, domain model, sequences, state machines    |

## Quick start

```bash
cd backend
dub build
ASP_ADMIN_PASSWORD='Admin-Pass-2026' ASP_DEMO_PASSWORD='Demo-Pass-2026' \
  ./build/uim-asset-strategy-performance-platform-service
```

Open [http://localhost:8105/ui/](http://localhost:8105/ui/) for the web UI or [http://localhost:8105/](http://localhost:8105/) for the Fiori app.

| Tenant                        | Users                                                                                       |
| ----------------------------- | ------------------------------------------------------------------------------------------- |
| empty or `default` (provider) | `admin` (admin password); `technician`, `engineer`, `manager`, `viewer` (demo password)     |
| `acme`                        | `admin`, `engineer` (demo password)                                                         |

The demo data is a power plant in Hamburg. It has 8 functional locations, 5 models, 9 pieces of equipment (feed water pumps, a transformer, a compressor and more), functions, 10 failure modes, 8 assessments, 6 instructions and 9 condition indicators. The `acme` tenant (ACME Utilities) has its own small water utility data set.

The browser loads OpenUI5 1.120 from `sdk.openui5.org`, and tabler.io and htmx from `cdn.jsdelivr.net`. To run the frontend without a backend, open `index.html?mock=true`.

## What it does

- **Functional locations**: the technical structure of a plant (site → area → system).
  - A location cannot be its own ancestor; its level is calculated.
  - The number of equipment installed directly at a location is counted.
  - Lifecycle: under construction → active ↔ inactive → decommissioned. Decommissioning needs the Approve scope and is only possible when no equipment in service is installed there.
- **Models**: equipment types of a manufacturer, with design life, ISO 14224 class and the indicator types they support. Draft → published → obsolete; publishing and making obsolete are decisions. New equipment cannot use an obsolete model.
- **Equipment**: planned → active ↔ in maintenance / standby → decommissioned.
  - The manufacturer defaults to that of the model. Serial numbers are unique per tenant.
  - The next maintenance follows from the last maintenance and the interval. Overdue maintenance is flagged and notified.
  - Calculated values:
    - **criticality** and **risk score**, from the approved assessment
    - **highest RPN** and **open failure modes**, from the FMEA
    - **condition**, the worst state of its indicators
  - Decommissioning is a decision and seals the equipment.
- **Functions** describe what a piece of equipment must do in its operating context, its performance standard and what counts as a functional failure.
- **FMEA**: failure modes rate severity, occurrence and detection from 1 to 10.
  - The risk priority number (S × O × D) and the risk level are calculated. Severity 9 or more is always critical.
  - Identified → analyzed → mitigation planned → mitigated → closed. A planned mitigation needs a description and has a due date; overdue mitigations are flagged.
  - Technicians report and analyse failure modes. Accepting a risk is a decision (Approve); closing needs Edit.
- **Risk & criticality assessments**: likelihood (1–5) and the impacts on safety, environment, production and cost (1–5).
  - The consequence is the worst impact, the score is likelihood × consequence and the risk level follows the 5 × 5 matrix.
  - Criticality *high* follows from a score of 12 or more or from a catastrophic safety or environmental impact; *medium* from a score of 6 or more.
  - Draft → in progress → completed → approved / rejected → archived.
  - Approval needs findings and a next review date. It moves the criticality and score onto the equipment and archives the previous approved assessment.
  - An approved assessment is locked: a changed rating is a new assessment. Reviews that are due are flagged.
- **Maintenance instructions**: for a piece of equipment or a whole model, optionally against a failure mode, with steps, safety notes, tools, an interval and a priority.
  - Draft → in review → released → obsolete. A released instruction needs at least one step and is locked.
  - *Revise* (Approve scope) reopens it for review and moves the revision on: A → B.
- **Condition monitoring**: indicators hold the latest reading and the previous one, with warning and critical thresholds above or below.
  - The status (normal / warning / critical) is calculated and breaches are counted.
  - Entering warning or critical notifies the field team, and the equipment condition is rolled up.
- **Analyses**:
  - **risk profile** of a piece of equipment: failure modes by RPN, indicators, assessments and the instructions that apply
  - **installed equipment** of a location and everything below it
  - **5 × 5 risk matrix** of the equipment in service
- **Application shell**:
  - central search
  - notifications for critical readings, high risks, assessments to approve, released instructions and overdue items
  - context help
  - a user menu with language (English / German), profile, settings and password change
- **Web UI** (`/ui/`): Diet templates with tabler.io and htmx, in English and German.
  - Dashboard, lists, object pages with risk profile, installed equipment and attachments, profile, settings (language, light / dark theme) and help.
  - Users, roles with an authorization matrix, and the audit log for administrators. Tenants are managed in the Fiori app.
- **Fiori app**: launchpad with *Needs Attention*, key figures (availability, critical equipment, open failure modes, average RPN, critical indicators, assessed share), the risk matrix, pending decisions, equipment at risk, and criticality, condition and strategy distributions. List reports, and object pages with lifecycle actions, *Report Failure Mode* / *Assess Risk* and the analyses.
- **File storage**: photos, inspection reports, P&IDs, data sheets and certificates, on their own or attached to any object.
  - Each file has a SHA-256 digest.
  - A size limit and a tenant quota apply.
  - Every access is audited.
  - Downloads are always sent as attachments.
- **Identity**: sign-in with lockout and a password policy, six built-in roles, custom roles per tenant and an audit log.
- **Multi-tenancy**: platform operators onboard, suspend and offboard tenants, with user limits and retention periods.

## Roles

| Role                | Scopes                                      |
| ------------------- | ------------------------------------------- |
| Viewer              | Display                                     |
| Technician          | Display, Collaborate                        |
| ReliabilityEngineer | Display, Collaborate, Edit                  |
| AssetManager        | Display, Collaborate, Edit, Approve         |
| Administrator       | all of the above and Admin                  |
| PlatformOperator    | Display, TenantAdmin (provider tenant only) |

| Scope         | Allows                                                                                                                                    |
| ------------- | ----------------------------------------------------------------------------------------------------------------------------------------- |
| `Display`     | read all asset data                                                                                                                       |
| `Collaborate` | record readings, report and analyse failure modes, perform assessments, upload files and delete own files                                 |
| `Edit`        | maintain locations, models, equipment, functions and instructions; close failure modes; delete failure modes, assessments and indicators  |
| `Approve`     | approve and reject assessments, accept risks, release and revise instructions, publish models, decommission; delete files of others       |
| `Admin`       | users, roles, audit log and metrics of the own tenant                                                                                     |
| `TenantAdmin` | tenant lifecycle; cannot be granted in custom roles                                                                                       |

## API

Paths are relative to `/api/v1/`, with `asset-strategy-performance/` shortened to `aspm/` in this table. Everything except `health`, `openapi.json`, `asset-strategy-performance/$metadata`, `auth/config` and `auth/login` needs `Authorization: Bearer <token>`. The tenant comes from the token. `Accept-Language: de` returns German messages.

| Area            | Endpoints                                                                                                                                                                                  |
| --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| Session         | `GET auth/config`, `POST auth/login`, `POST auth/refresh`, `POST auth/logout`, `GET auth/me`, `GET auth/tenant`, `POST auth/password`, `GET/PUT/PATCH auth/profile`                        |
| Entities        | `GET/POST aspm/{set}` and `GET/PUT/PATCH/DELETE aspm/{set}/{id}` for `locations`, `models`, `equipment`, `functions`, `failure-modes`, `assessments`, `instructions`, `indicators`         |
| Analyses        | `GET aspm/equipment/{id}/risk-profile`, `GET aspm/locations/{id}/equipment`, `GET aspm/risk-matrix`                                                                                        |
| Shell           | `GET aspm/overview`, `GET aspm/search?q=`, `GET/DELETE aspm/notifications`, `POST aspm/notifications/read-all`, `POST aspm/notifications/{id}/read`, `DELETE aspm/notifications/{id}`      |
| Files           | `GET/POST files` (multipart field `file`, optional `description`, `entitySet`, `entityId`), `GET files/usage`, `GET/PUT/PATCH/DELETE files/{id}`, `GET files/{id}/content`                 |
| Users and roles | `GET/POST iam/users`, `GET/PUT/PATCH/DELETE iam/users/{id}`, the same for `iam/roles`, `GET iam/scopes`, `GET iam/directory`, `GET iam/audit`                                              |
| Tenants         | `GET/POST platform/tenants`, `GET/PUT/PATCH/DELETE platform/tenants/{id}`                                                                                                                  |
| System          | `GET health`, `GET metrics`, `GET openapi.json`, `GET aspm/$metadata`                                                                                                                      |

Lists accept these parameters:

- `search`
- `status`
- any field as a filter, e.g. `criticality=high` or `maintenanceOverdue=true`
- `orderby`
- `$top` and `$skip`

A status change is an ordinary `PUT` or `PATCH` with `{"status": "…"}`. The backend checks the lifecycle and the scope. A new reading is a `PATCH` of `currentValue` on the indicator.

```bash
API=localhost:8105/api/v1/asset-strategy-performance
TOKEN=$(curl -s localhost:8105/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"manager","password":"Demo-Pass-2026"}' | jq -r .access_token)
curl -s $API/equipment/EQ-1001/risk-profile -H "Authorization: Bearer $TOKEN"
curl -s -X PATCH $API/assessments/ASM-1005 -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"status":"approved","nextReviewDate":"2027-12-01"}'
```

## Changes for clients of the previous version

This version replaces the earlier flat ASPM service. The entity paths under `/api/v1/asset-strategy-performance/` stay the same, but these points are not compatible:

- Every call needs a token, and the tenant comes from that token.
- Lists return only the objects of the own tenant, as `{count, total, resources}`.
- Status changes must follow the lifecycle and need the right scope. Referenced objects must exist, released instructions and approved assessments are locked (`409`), and objects that are still referenced cannot be deleted (`409`).
- System fields are calculated and ignored in requests. Examples: `riskPriorityNumber`, `riskLevel`, `score`, `consequence`, `criticality` and `riskScore` of equipment, `conditionStatus`, `highestRpn`, `equipmentCount`, `level`, the indicator `status`, `overdue` and `maintenanceOverdue`.
- Errors have the form `{"error": {code, messageKey, message, details}}`.

## Configuration

Settings are read in this order, and later sources win:

1. `backend/config/default.json`, or the file named in `ASP_CONFIG`
2. environment variables
3. `VCAP_SERVICES`

`./build/uim-asset-strategy-performance-platform-service --check-config` prints the result with masked secrets.

| Variable                                                       | Default                                          | Meaning                                                                                                                     |
| -------------------------------------------------------------- | ------------------------------------------------ | --------------------------------------------------------------------------------------------------------------------------- |
| `ASP_HOST`, `ASP_PORT` (`PORT`)                                | `0.0.0.0`, `8105`                                | listener                                                                                                                    |
| `ASP_STORAGE`                                                  | `memory`                                         | `memory` (lost at restart), `file`, `postgres` or `mongodb`; a database bound through `VCAP_SERVICES` is used automatically |
| `ASP_STORAGE_PATH`, `ASP_STORAGE_CACHE`                        | `data/store`, `true`                             | folder of the file store; read cache (turn off for several instances)                                                       |
| `ASP_POSTGRES_URL` (`DATABASE_URL`)                            |                                                  | PostgreSQL connection                                                                                                       |
| `ASP_MONGO_URL` (`MONGODB_URI`), `ASP_MONGO_DB`                |                                                  | MongoDB connection                                                                                                          |
| `ASP_FILES_STORAGE`, `ASP_FILES_PATH`                          | `auto`, `data/files`                             | uploaded files: `memory`, `filesystem`, or `auto` (memory with the memory store, otherwise filesystem)                      |
| `ASP_FILES_MAX_MB`, `ASP_FILES_QUOTA_MB`                       | `25`, `1024`                                     | largest file; all files of a tenant (0 = unlimited)                                                                         |
| `ASP_AUTH_MODE`                                                | `local`                                          | `local` (signed JWT) or `xsuaa`                                                                                             |
| `ASP_JWT_SECRET`, `ASP_JWT_ISSUER`, `ASP_TOKEN_TTL_MINUTES`    | random, `uim-asp`, `60`                          | tokens; set the secret in production                                                                                        |
| `ASP_PASSWORD_ITERATIONS`                                      | `100000`                                         | PBKDF2 rounds of the password hash                                                                                          |
| `ASP_ADMIN_USER`, `ASP_ADMIN_PASSWORD`                         | `admin`, generated                               | first administrator                                                                                                         |
| `ASP_DEMO_PASSWORD`, `ASP_SEED_DEMO`, `ASP_DEMO_TENANT`        | unset, `true`, `true`                            | demo users, demo data, demo tenant `acme` (created only with a demo password)                                               |
| `ASP_PROVIDER_TENANT`                                          | `default`                                        | key of the provider tenant                                                                                                  |
| `ASP_HOUSEKEEPING_MINUTES`                                     | `5`                                              | interval of the overdue checks (maintenance, mitigations, reviews) and housekeeping                                         |
| `ASP_FRONTEND_PATH`, `ASP_CORS_ORIGINS`, `ASP_LOG_LEVEL`       | `../frontend`, `http://localhost:8080`, `info`   | static files, CORS, logging                                                                                                 |

The retention of read notifications is set in the `lifecycle` section of the configuration file (`notificationRetentionDays`). Archived assessments are purged after the retention period of the tenant.

## Structure

```text
mta.yaml                   deployment descriptor for SAP BTP
approuter/                 routes, XSUAA scopes and roles
k8s/                       ConfigMap, Deployment, Service
backend/
  config/                  default settings
  data/i18n, data/seed     messages and web UI texts (English, German), demo data
  views/, public/          Diet templates, stylesheet and script of the web UI (compiled in)
  docs/                    user and administration guide
  tests/                   use-case tests, smoke.sh
  source/uim/platform/asset_strategy_performance/
    domain/                entities, lifecycle rules (StatusPolicy), validation, ASPM engine (RPN, risk matrix, criticality, thresholds, maintenance dates)
    application/           use cases (generic entity interactor, ASPM operations, overview, search, files, IAM, tenants), DTOs, metadata
    ports/                 interfaces: repositories, storages, messaging, gateways, services
    infrastructure/        configuration, security, logging, monitoring, workers, wiring
    persistence/           repositories; memory, file, PostgreSQL and MongoDB stores; blob stores
    presentation/          http (REST, OpenAPI), web (tabler.io pages), command line
frontend/                  views, controllers, models, i18n, mock data, QUnit tests
```

Forms, lists, validation, `$metadata` and the OpenAPI document are generated from the annotated entity structs. To add a field, add it to the entity, then add its label to the i18n files of both the frontend and the backend.

## Tests

```bash
cd backend
dub test                                                             # unit and use-case tests
BASE=http://localhost:8105 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # HTTP checks, once per fresh start with demo data
```

The frontend tests run in the browser at `/test/unit/unitTests.qunit.html`. The mock data in `frontend/localService/` is a snapshot of the demo tenant.

## Deployment

- **Container**: `docker build -t uim-platform/asp .` (or `podman build -f Containerfile .`), with a volume at `/app/backend/data/store` for the file store and the uploaded files.
- **Kubernetes**: create the secret `asp-secrets`, then `kubectl apply -f k8s/`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-asp_1.0.0.mtar`.

The [administration guide](backend/docs/administration.md) covers each of them, including what is still needed for subscriptions from other BTP subaccounts.

## License

Apache-2.0
