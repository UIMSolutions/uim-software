# Global Track and Trace (GTT)

<!-- markdownlint-disable MD013 MD060 -->

GTT shows where goods are and whether they arrive in time. Carriers, partners and devices report tracking events; the service matches them with shipments, deliveries, purchase orders and sales orders, moves their status and measures the progress of end-to-end processes. The feature set is modelled on [SAP Business Network Global Track and Trace](https://help.sap.com/docs/business-network-global-track-and-trace?locale=en-US).

It consists of a D / vibe.d 0.10.7 backend in hexagonal (clean) architecture, a server-side rendered [tabler.io](https://tabler.io) web UI, an SAP Fiori 3 / OpenUI5 frontend and an SAP approuter for SAP BTP / Cloud Foundry. All data is isolated per tenant.

| Document | For |
|----------|-----|
| [User guide](backend/docs/user-guide.md) | People who track shipments and orders |
| [Administration guide](backend/docs/administration.md) | Operators and tenant administrators |
| [NAFv4](nafv4.md) | Architecture viewpoints |
| [UML](uml.md) | Packages, domain model, sequences, state machines |

## Quick start

```bash
cd backend
dub build
GTT_ADMIN_PASSWORD='Admin-Pass-2026' GTT_DEMO_PASSWORD='Demo-Pass-2026' \
  ./build/uim-gtt-platform-service
```

Open <http://localhost:8115/ui/> for the web UI or <http://localhost:8115/> for the Fiori app.

| Tenant | Users |
|--------|-------|
| empty or `default` (provider) | `admin` (admin password); `carrier`, `specialist`, `designer`, `manager`, `viewer` (demo password) |
| `acme` | `admin`, `specialist` (demo password) |

The browser loads OpenUI5 1.120 from `sdk.openui5.org`, and tabler.io and htmx from `cdn.jsdelivr.net`. To run the frontend without a backend, open `index.html?mock=true`.

## What it does

- **Documents**: shipments, deliveries, purchase orders and sales orders, each with a lifecycle that the backend enforces. Finished and cancelled documents are sealed.
- **Tracking events**: posted one by one or in batches. An event names its object by key or document number.
  - Late or out-of-order events fill in missing facts, but only the latest one moves status and location.
  - An event for an unknown object is kept and matched as soon as the object exists.
  - Events are evidence: only name, description and sensor data can be corrected.
- **Follow-ups**: a departing shipment takes its deliveries along; an order counts as shipped with its first delivery and as fulfilled when all have arrived.
- **Tracked processes**: progress follows the milestones of the tracking model or, without milestones, the documents that have arrived.
- **Monitoring**: overdue documents are flagged, shipments in transit become *delayed*, and the tracking specialists are notified.
- **Application shell**: central search, notifications, context help, and a user menu with language (English / German), profile, settings and password change.
- **Web UI** (`/ui/`): Diet templates with tabler.io and htmx, in English and German.
  - The left navigation collapses to icons and the right help panel can be hidden; the browser remembers both.
  - Overview, lists, object pages with timeline and attachments, profile, settings (language, light / dark theme) and help.
  - Users, roles with an authorization matrix, and the audit log for administrators. Tenants are managed in the Fiori app.
- **File storage**: proofs of delivery, freight documents and reports, on their own or attached to any object. Each file has a SHA-256 digest; size limit and tenant quota apply; every access is audited. Downloads are always attachments.
- **Identity**: sign-in with lockout and password policy, users, seven built-in roles, custom roles per tenant and an audit log.
- **Multi-tenancy**: platform operators onboard, suspend and offboard tenants with user limits and event retention.

## Roles

| Role | Scopes |
|------|--------|
| Viewer | Display |
| EventReporter | Display, Report |
| TrackingSpecialist | Display, Report, Edit |
| ModelDesigner | Display, Report, Edit, Model |
| ControlTowerManager | Display, Report, Edit, Model, Approve |
| Administrator | all of the above and Admin |
| PlatformOperator | Display, TenantAdmin (provider tenant only) |

| Scope | Allows |
|-------|--------|
| `Display` | read all tracking data |
| `Report` | post tracking events, upload files and delete own files |
| `Edit` | maintain documents, processes and locations; files as with `Report` |
| `Model` | maintain tracking models |
| `Approve` | activate tracking models, cancel documents and processes, delete files of others |
| `Admin` | users, roles, audit log and metrics of the own tenant |
| `TenantAdmin` | tenant lifecycle; cannot be granted in custom roles |

## API

Paths are relative to `/api/v1/`. Everything except `health`, `openapi.json`, `gtt/$metadata`, `auth/config` and `auth/login` needs `Authorization: Bearer <token>`. The tenant comes from the token. `Accept-Language: de` returns German messages.

| Area | Endpoints |
|------|-----------|
| Session | `GET auth/config`, `POST auth/login`, `POST auth/refresh`, `POST auth/logout`, `GET auth/me`, `GET auth/tenant`, `POST auth/password`, `GET/PUT/PATCH auth/profile` |
| Entities | `GET/POST gtt/{set}` and `GET/PUT/PATCH/DELETE gtt/{set}/{id}` for `shipments`, `deliveries`, `purchase-orders`, `sales-orders`, `tracking-events`, `tracked-processes`, `locations`, `tracking-models` |
| Tracking | `POST gtt/ingest`, `POST gtt/tracking-events/{id}/reprocess`, `GET gtt/{set}/{id}/timeline` (documents and processes) |
| Shell | `GET gtt/overview`, `GET gtt/search?q=`, `GET/DELETE gtt/notifications`, `POST gtt/notifications/read-all`, `POST gtt/notifications/{id}/read`, `DELETE gtt/notifications/{id}` |
| Files | `GET/POST files` (multipart field `file`, optional `description`, `entitySet`, `entityId`), `GET files/usage`, `GET/PUT/PATCH/DELETE files/{id}`, `GET files/{id}/content` |
| Users and roles | `GET/POST iam/users`, `GET/PUT/PATCH/DELETE iam/users/{id}`, the same for `iam/roles`, `GET iam/scopes`, `GET iam/directory`, `GET iam/audit` |
| Tenants | `GET/POST platform/tenants`, `GET/PUT/PATCH/DELETE platform/tenants/{id}` |
| System | `GET health`, `GET metrics`, `GET openapi.json`, `GET gtt/$metadata` |

Lists accept `search`, `status`, any field as a filter (`overdue=true`), `orderby`, `$top` and `$skip`.

```bash
TOKEN=$(curl -s localhost:8115/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"carrier","password":"Demo-Pass-2026"}' | jq -r .access_token)
curl -s localhost:8115/api/v1/gtt/ingest -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"eventType":"arrival","trackedObjectType":"shipment","trackedObjectId":"FR-2026-1001","locationId":"LOC-PAR"}'
```

## Changes for clients of the previous version

The paths of the entity sets and the field names are unchanged. These points are not compatible:

- Every call needs a token. The header `X-Tenant-Id` is no longer read; the tenant comes from the token.
- Lists return only the objects of the own tenant, as `{count, total, resources}`.
- `totalAmount` and `completionPercent` are numbers. Numbers sent as text are still accepted.
- Status changes must follow the lifecycle, referenced objects must exist, and objects that are still referenced cannot be deleted (`409`).
- `completionPercent`, `currentMilestone` and the status of an event are calculated and ignored in requests.
- Errors have the form `{"error": {code, messageKey, message, details}}`.

## Configuration

Order of precedence, lowest first: `backend/config/default.json` (or the file in `GTT_CONFIG`), environment variables, `VCAP_SERVICES`. `./build/uim-gtt-platform-service --check-config` prints the result with masked secrets.

| Variable | Default | Meaning |
|----------|---------|---------|
| `GTT_HOST`, `GTT_PORT` (`PORT`) | `0.0.0.0`, `8115` | listener |
| `GTT_STORAGE` | `memory` | `memory` (lost at restart), `file`, `postgres` or `mongodb`; a database bound through `VCAP_SERVICES` is used automatically |
| `GTT_STORAGE_PATH`, `GTT_STORAGE_CACHE` | `data/store`, `true` | folder of the file store; read cache (turn off for several instances) |
| `GTT_POSTGRES_URL` (`DATABASE_URL`) | | PostgreSQL connection |
| `GTT_MONGO_URL` (`MONGODB_URI`), `GTT_MONGO_DB` | | MongoDB connection |
| `GTT_FILES_STORAGE`, `GTT_FILES_PATH` | `auto`, `data/files` | uploaded files: `memory`, `filesystem`, or `auto` (memory with the memory store, otherwise filesystem) |
| `GTT_FILES_MAX_MB`, `GTT_FILES_QUOTA_MB` | `25`, `1024` | largest file; all files of a tenant (0 = unlimited) |
| `GTT_AUTH_MODE` | `local` | `local` (signed JWT) or `xsuaa` |
| `GTT_JWT_SECRET`, `GTT_JWT_ISSUER`, `GTT_TOKEN_TTL_MINUTES` | random, `uim-gtt`, `60` | tokens; set the secret in production |
| `GTT_PASSWORD_ITERATIONS` | `100000` | PBKDF2 rounds of the password hash |
| `GTT_ADMIN_USER`, `GTT_ADMIN_PASSWORD` | `admin`, generated | first administrator |
| `GTT_DEMO_PASSWORD`, `GTT_SEED_DEMO`, `GTT_DEMO_TENANT` | unset, `true`, `true` | demo users, demo data, demo tenant `acme` (created only with a demo password) |
| `GTT_PROVIDER_TENANT` | `default` | key of the provider tenant |
| `GTT_MAX_BATCH`, `GTT_HOUSEKEEPING_MINUTES` | `1000`, `5` | events per call; interval of the overdue check |
| `GTT_FRONTEND_PATH`, `GTT_CORS_ORIGINS`, `GTT_LOG_LEVEL` | `../frontend`, `http://localhost:8080`, `info` | static files, CORS, logging |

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
  source/uim/platform/gtt/
    domain/                entities, lifecycle rules, validation, tracking engine
    application/           use cases, services, DTOs and entity metadata
    ports/                 interfaces: repositories, storages, messaging, gateways, services
    infrastructure/        configuration, security, logging, monitoring, wiring
    persistence/           repositories; memory, file, PostgreSQL and MongoDB stores; blob stores
    presentation/          http (REST, OpenAPI), web (tabler.io pages), command line
frontend/                  views, controllers, models, i18n, mock data, QUnit tests
```

Forms, lists, validation and the OpenAPI document are generated from the annotated entity structs. To add a field, add it to the entity and to the i18n files of the frontend and the backend.

## Tests

```bash
cd backend
dub test -c defaultTest                                        # unit and use-case tests
BASE=http://localhost:8115 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # HTTP checks, once per fresh start with demo data
```

The frontend tests run in the browser at `/test/unit/unitTests.qunit.html`.

## Deployment

- **Container**: `docker build -t uim-platform/gtt .`, with a volume at `/app/backend/data/store` for the file store and the uploaded files.
- **Kubernetes**: create the secret `gtt-secrets`, then `kubectl apply -f k8s/`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-gtt_1.0.0.mtar`.

The [administration guide](backend/docs/administration.md) covers each of them, including what is still needed for subscriptions from other BTP subaccounts.

## License

Apache-2.0
