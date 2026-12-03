# Asset Performance Management (APM)

Asset criticality analysis, reliability-centred maintenance (RCM), FMEA and condition monitoring for the UIM platform:
a **D / vibe.d 0.10.7** backend in clean hexagonal architecture and an **SAP Fiori 3 / OpenUI5** frontend,
deployable stand-alone, as a container, on Kubernetes or on **SAP BTP Cloud Foundry** behind the SAP approuter.

> An open implementation inspired by SAP Asset Performance Management concepts. It is not an SAP product.

## Features

| Area | What you get |
| --- | --- |
| Asset data | Equipment, models (classes/templates, ISO 14224), functional/spatial locations with hierarchy |
| Reliability | FMEA failure modes with **automatic RPN** (severity × occurrence × detection) and risk class; risk/criticality, FMEA, RCM and checklist assessments; RCM functions |
| Condition | Indicators whose **status is derived** from value and warning/critical thresholds (also inverted scales) |
| Work | Maintenance and inspection instructions |
| Overview | KPI tiles, critical indicators, top risks, overdue/upcoming maintenance, reviews due |
| Identity & access | Local logon with **JWT (HS256)**, **XSUAA (RS256)** single sign-on, roles `APM.Display` / `APM.Edit` / `APM.Admin`, user management, tenant isolation, brute-force lockout |
| Help | Context-sensitive in-app help (17 topics), `/api/v1/help`, generated OpenAPI 3 document |
| i18n | English and German: UI texts, enum values, help and server error messages (`Accept-Language`) |
| Storage | `memory`, `file` (JSON), `sqlite`, `postgres` (JSONB), `mongodb`, selectable at start-up |

## Layout

```
asset-performance/
├── mta.yaml                      # SAP BTP: backend + approuter + XSUAA + database
├── Dockerfile / Containerfile    # one image with backend and frontend
├── k8s/                          # Deployment, Service, HPA, ConfigMap, secret example
├── examples/curl-demo.sh         # REST walk-through
├── backend/                      # vibe.d service (dub project)
│   ├── config/default.json       # defaults, embedded at compile time
│   ├── docs/openapi.json         # generated with --openapi
│   ├── tests/                    # unit and integration tests (dub test)
│   └── source/uim/software/asset_performance/
│       ├── domain/               # entities, types, enumerations, services, exceptions
│       ├── ports/                # repositories, storages, services, usecases, messaging
│       ├── application/          # use cases, application services, DTOs
│       ├── infrastructure/       # configuration, security, logging, monitoring, serialization, system
│       ├── persistence/          # repositories, storages, mappers, records
│       ├── presentation/         # http (controllers, middleware, OpenAPI), cli
│       └── container.d           # composition root
├── frontend/                     # OpenUI5 app (namespace uim.apm)
│   ├── manifest.json  Component.js  index.html  init.js
│   ├── view/  controller/  model/  i18n/  css/  img/
│   ├── localService/             # mock server + mock data (index.html?mock=true)
│   └── test/                     # QUnit + OPA5
└── approuter/                    # @sap/approuter: xs-app.json, xs-security.json
```

### Architecture in short

- **Domain** is pure D: entities (`Equipment`, `Model`, `Location`, `FailureMode`, `Assessment`, `Instruction`,
  `Function`, `Indicator`, `User`), `Principal`, `EntityValidator`, `RiskCalculator`, `IndicatorEvaluator`, `AccessPolicy`.
- **Ports** define what the core needs (`IRepository!T`, `IUserRepository`, `IDocumentStorage`, `ITokenService`,
  `IPasswordHasher`, `IClock`, `IEventPublisher`) and what it offers (`IManageEntity!T`, `IAuthenticate`, `IManageUsers`, `IOverview`).
- **Application**: one generic `ManageEntityUseCase!T` enforces authorization, tenancy, audit fields, derived values,
  validation and domain events for all eight entities; plus `AuthenticateUseCase`, `ManageUsersUseCase`, `OverviewUseCase`, `SeedDemoUseCase`.
- **Persistence**: `DocumentRepository!T` maps entities to JSON documents in any `IDocumentStorage` adapter.
- **Presentation**: generic `EntityController!T`, auth/IAM/overview/system controllers, a request pipeline
  (security headers, CSP, CORS, metrics, access log) and an OpenAPI document generated from the entity structs.

Diagrams: [uml.md](uml.md). NAF v4 views: [nafv4.md](nafv4.md).

## Quick start

Requirements: `dmd` or `ldc2`, `dub`, `libsqlite3`, `libpq` and OpenSSL (`libcrypto`).

```bash
cd backend
dub build
APM_ADMIN_PASSWORD='Admin12345' ./build/uim-asset-performance-service --seed
```

Open <http://localhost:8105/> and log on as `admin` / `Admin12345`. `--seed` also creates the demo users
`demo.viewer` (display) and `demo.editor` (edit) with the password `Demo2026!`.

Without `APM_ADMIN_PASSWORD`, a random administrator password is generated on first start and written to the log.

Command-line options (`--help`): `--config <file>`, `--storage <kind>`, `--port <n>`, `--seed`, `--print-config`,
`--openapi`, `--create-user <name> --password <pw> --roles APM.Display,APM.Edit [--tenant <t>]`.

### Frontend only (no backend)

Open `index.html?mock=true` (for example via `cd frontend && npm install && npm start`, which uses UI5 Tooling).
Any user name with the password `mock` logs on; `viewer` is read-only. Data comes from `frontend/localService/mockdata`.

## Configuration

Precedence: compiled defaults → `backend/config/default.json` (embedded) → runtime JSON file (`APM_CONFIG`,
default `config/default.json`) → environment variables → `VCAP_SERVICES`.

| Variable | Default | Meaning |
| --- | --- | --- |
| `APM_HOST` / `APM_PORT` (`PORT`) | `0.0.0.0` / `8105` | Listen address |
| `APM_SERVE_FRONTEND` / `APM_FRONTEND_PATH` | `true` / `../frontend` | Serve the Fiori app from the backend |
| `APM_CORS_ORIGINS` | – | Comma-separated allowed origins (`*` for all) |
| `APM_STORAGE` | `memory` | `memory`, `file`, `sqlite`, `postgres`, `mongodb` |
| `APM_STORAGE_PATH` | `data/store` | Directory for `file` storage |
| `APM_SQLITE_PATH` | `data/apm.sqlite` | SQLite database file |
| `APM_POSTGRES_URL` (`DATABASE_URL`) | – | e.g. `postgresql://apm:secret@localhost/apm` |
| `APM_MONGO_URL` (`MONGODB_URI`) / `APM_MONGO_DB` | `mongodb://127.0.0.1:27017` / `uim_apm` | MongoDB |
| `APM_AUTH_MODE` | `local` | `local`, `xsuaa` or `hybrid` |
| `APM_JWT_SECRET` | random per start | HS256 key, ≥ 32 characters; **set in production** and share across replicas |
| `APM_JWT_ISSUER` / `APM_TOKEN_TTL_MINUTES` | `uim-apm` / `60` | Token issuer and lifetime |
| `APM_PBKDF2_ITERATIONS` | `100000` | Password hashing cost |
| `APM_ADMIN_USER` / `APM_ADMIN_PASSWORD` | `admin` / generated | Initial administrator (only if no user exists) |
| `APM_DEFAULT_TENANT` | `default` | Tenant of the bootstrap admin and demo data |
| `APM_SEED_ON_START` | `false` | Load demo data at start-up |
| `APM_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn`, `error` |

`ASSET_PERFORMANCE_HOST`, `ASSET_PERFORMANCE_PORT` and `ASSET_PERFORMANCE_SEED_ON_START` from version 1 are still read.

Bound Cloud Foundry services are picked up automatically: `xsuaa` sets `auth.mode=xsuaa` with the verification key
and `xsappname`; a service whose label contains `postgres` or `mongo` switches the storage, unless `APM_AUTH_MODE` or
`APM_STORAGE` is set explicitly.

### Storage

| Kind | Use for | Notes |
| --- | --- | --- |
| `memory` | tests, demos | data is lost on restart |
| `file` | single instance, edge | one JSON file per collection, atomic rewrite |
| `sqlite` | single instance | table `apm_documents`, WAL mode |
| `postgres` | production, several replicas | table `apm_documents` with JSONB body and GIN index, created automatically |
| `mongodb` | production, several replicas | collections `apm_<entity>`, unique index `(tenantId, id)` |

The schema is created on start-up. All storages implement the same `IDocumentStorage` contract, which is tested
for each adapter in `backend/tests/storage_test.d`.

## Security, identity and access management

- **Logon**: `POST /api/v1/auth/login` returns a signed **JWT** (HS256, claims `sub`, `user_name`, `zid` tenant,
  `scope` roles, `exp`, `jti`). The frontend keeps it in `sessionStorage` only and renews it with `/auth/refresh`.
- **Single sign-on**: behind the approuter, XSUAA tokens (RS256) are verified with the bound verification key;
  scopes `<xsappname>.APM.*` map to roles. Tokens with other algorithms (including `none`) are rejected.
- **Passwords**: PBKDF2-HMAC-SHA256 with a random salt; policy of at least 8 characters with letters and digits;
  5 failed logons lock the user name for 5 minutes.
- **Revocation**: every request re-checks that a local user still exists and is active, so locking a user or changing
  roles takes effect immediately.
- **Roles**: `APM.Display` (read) ⊂ `APM.Edit` (write) ⊂ `APM.Admin` (IAM, demo data, metrics). Checked in every use case.
- **Tenancy**: every document is stored per tenant; the tenant comes from the token, never from the request body.
- **Hardening**: CSP, `X-Frame-Options`, `nosniff`, `no-store` for API responses, 1 MiB body limit, read-only audit fields.

## API

All endpoints except `/health`, `/api/v1/help`, `/api/v1/openapi.json`, `/api/v1/auth/config` and
`/api/v1/auth/login` require `Authorization: Bearer <token>`.

| Area | Endpoints |
| --- | --- |
| Auth | `GET /api/v1/auth/config`, `POST /api/v1/auth/login`, `GET /api/v1/auth/me`, `POST /api/v1/auth/refresh`, `POST /api/v1/auth/logout`, `PUT /api/v1/auth/password` |
| IAM (Admin) | `GET/POST /api/v1/iam/users`, `GET/PUT/DELETE /api/v1/iam/users/:id`, `POST /api/v1/iam/users/:id/password`, `GET /api/v1/iam/roles` |
| Entities | `GET/POST /api/v1/asset-performance/{collection}`, `GET/PUT/PATCH/DELETE /api/v1/asset-performance/{collection}/:id` for `equipment`, `models`, `locations`, `failure-modes`, `assessments`, `instructions`, `functions`, `indicators` |
| Overview | `GET /api/v1/asset-performance/overview`, `GET /api/v1/asset-performance/events`, `POST /api/v1/asset-performance/demo/seed` (Admin) |
| System | `GET /health`, `GET /api/v1/system/metrics` (Admin), `GET /api/v1/help`, `GET /api/v1/openapi.json` |

List endpoints accept `$search`, `$top` (≤ 1000), `$skip`, `$orderby=<field> [desc]` and field filters (`?status=active`).
`PUT` and `PATCH` both merge the given fields. Errors use an OData-style body:

```json
{ "error": { "code": "validation", "message": "Einige Felder enthalten ungültige Werte.",
             "details": [ { "target": "serialNumber", "code": "required" } ] } }
```

See [examples/curl-demo.sh](examples/curl-demo.sh) and `backend/docs/openapi.json`.

## Web UI (tabler.io)

A server-side rendered interface at **`/ui/`**, built from vibe.d Diet templates (`backend/views/`) with
tabler.io and htmx. It is a driving adapter in `presentation/web/` and calls the same use cases as the REST API.

- **Languages:** English and German. The UI starts in the browser's language (`Accept-Language`); the switch in
  the top bar stores the choice in the session. Texts live in `presentation/web/i18n.d`; the help text is in
  `views/help_en.dt` and `views/help_de.dt`.
- **Pages:** sign-in, overview (KPIs, top risks, condition alerts, due maintenance and reviews), list and object
  page for each entity set (search, filter, sorting and paging through htmx), **Help** (`/ui/help`, also
  available without signing in) and **Change password** (`/ui/password`, local accounts only).
- **Read-only:** objects are created and changed in the Fiori app or through the API.
- **Security:** the JWT stays in a server-side session (`apm.session` cookie: HttpOnly, SameSite=Lax), every POST
  carries a CSRF token, `next` redirects are limited to `/ui/`, and the token is renewed while the user is active.
  Sessions are held in memory, so with several instances you need sticky sessions.

## Frontend (Fiori 3)

OpenUI5 1.148 (LTS) with the Horizon theme (Quartz and high-contrast themes selectable in the profile):
`sap.tnt.ToolPage` with `sap.f.ShellBar` and role-aware side navigation, `sap.f.DynamicPage` list reports with
search, sorting and semantic status colours, `sap.uxap.ObjectPageLayout` object pages with display/edit mode, footer
actions, field-level validation messages, value helps for references and related-object sections, an overview page
with KPI tiles, user management, profile (language, theme, password), illustrated empty/not-found states and
context-sensitive help. Entity screens are generated from `frontend/model/entities.js`.

**i18n**: `frontend/i18n/i18n.properties` (English default), `i18n_en.properties`, `i18n_de.properties`. Keep the keys of
all three files in sync. The language follows the browser and can be switched on the logon page or in the profile;
the backend answers in the same language via `Accept-Language`.

## Tests

```bash
cd backend && dub test                      # domain, security (incl. RS256 via openssl), use cases, storages, config
APM_TEST_MONGO_URL=mongodb://127.0.0.1:27017 dub test        # additionally MongoDB
APM_TEST_POSTGRES_URL=postgresql://user:pw@localhost/db dub test   # additionally PostgreSQL
```

Frontend: open `frontend/test/testsuite.qunit.html` (served by the backend or `npm test`): QUnit unit tests and an OPA5
logon journey against the mock server.

## Deployment

**Container**

```bash
docker build -t uim-platform/asset-performance:2.0.0 .
docker run -p 8105:8105 -e APM_JWT_SECRET="$(openssl rand -base64 48)" -e APM_ADMIN_PASSWORD='Admin12345' \
  -v apm-data:/app/backend/data uim-platform/asset-performance:2.0.0
```

The image defaults to `file` storage in the `/app/backend/data` volume.

**Kubernetes**: create the secret as described in `k8s/secret.example.yaml`, adjust `k8s/configmap.yaml`
(storage `mongodb` or `postgres` for more than one replica), then `kubectl apply -k k8s/`.

**SAP BTP Cloud Foundry**

```bash
mbt build && cf deploy mta_archives/uim-asset-performance_2.0.0.mtar
```

`mta.yaml` deploys the backend (binary buildpack), the approuter (serving the Fiori app from `approuter/resources`)
and creates the XSUAA (`approuter/xs-security.json`) and PostgreSQL services. Assign the role collections
`APM_Viewer`, `APM_Editor` or `APM_Administrator` in the BTP cockpit. The backend binary must be built for the
Cloud Foundry stack (glibc), for example on a Linux CI runner.

Local approuter: copy `approuter/default-env.example.json` to `approuter/default-env.json`, fill in the XSUAA
credentials, copy the frontend into `approuter/resources`, run `npm install && npm start` and open <http://localhost:5000>.

## Changes from version 1

- New layout `backend/`, `frontend/`, `approuter/`, `mta.yaml`; module namespace `uim.software.asset_performance`.
- The backend depends on `uim-framework` 26.12.1 and `vibe-d` 0.10.7 directly (no longer on the sibling `core` package).
- All API endpoints require a bearer token; the `X-Tenant-Id` header is no longer used.
- `riskPriorityNumber`, `occurrenceProbability`, `detectability` (failure modes) and `score` (assessments) are numbers;
  `criticality` (equipment) is an enumeration (`low`, `medium`, `high`, `veryHigh`; input is case-insensitive).
- Failure mode `riskClass` and indicator `status` are derived by the server; indicators gained `PUT`/`PATCH`.
- List responses contain `count` (total after filtering), `skip`, `top` and `resources`; `DELETE` returns `204`.
