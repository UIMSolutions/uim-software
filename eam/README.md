# Enterprise Asset Management (EAM) Service

<!-- markdownlint-disable MD013 MD033 MD060 -->

A cloud-native, multi-tenant plant maintenance service. It covers:

- **Technical objects:** functional locations (the technical structure of a plant), equipment with warranty and criticality, and the work centers that do the work.
- **Spare parts:** a bill of material per equipment.
- **Corrective maintenance:** a maintenance notification (malfunction, breakdown, request) becomes a maintenance order, which is released, executed, technically completed and closed.
- **Preventive maintenance:** calendar-based maintenance plans with items that create orders on their due dates.
- **Maintenance history** per equipment: open work, breakdowns, mean time to repair, cost of the year, warranty and plans.

Technicians, planners and supervisors see at any time which breakdowns are open, which orders are overdue or wait for a decision, and which plans are due.

| Part | Technology | Folder |
|------|------------|--------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 (i18n), hexagonal / clean architecture | [`backend/`](backend/) |
| Frontend | SAP Fiori 3 on OpenUI5 1.120 LTS (theme SAP Quartz) | [`frontend/`](frontend/) |
| Server-side web UI | Diet templates, tabler.io, htmx at `/ui` | [`backend/views/`](backend/views/) |
| Entry point on SAP BTP | SAP approuter with XSUAA (shared tenant mode), SaaS registry | [`approuter/`](approuter/) |
| Deployment | Multi-target application, container image, Kubernetes | [`mta.yaml`](mta.yaml), [`Dockerfile`](Dockerfile), [`k8s/`](k8s/) |

Related documents: [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NATO Architecture Framework v4 views) · [user guide](backend/docs/user-guide.md) · [administration guide](backend/docs/administration.md).

---

## Features

| Area | What you get |
|------|--------------|
| **Business objects** | Functional locations, equipment, work centers, spare parts (material BOM), maintenance notifications, maintenance orders, maintenance plans, maintenance items |
| **Fiori 3 shell** | <ul><li>**Central search** in the shell bar over all objects the user may display, with suggestions while typing and a grouped result page (`#/search/<text>`)</li><li>**Notifications** (bell with counter, refreshed every minute): open breakdowns, overdue orders, urgent notifications, orders to release or close, plans due, expiring warranties</li><li>**User menu**: name, roles and tenant, direct **language switch EN / FR / DE / JA**, *My Profile*, *Settings* (language, theme), *Change Password*, *Users and Roles* (administrators), *Tenants* (platform administrators), *Help*, *Sign Out*</li></ul> |
| **Fiori 3 pages** | <ul><li>Launchpad (maintenance monitor): attention strips; KPI tiles for equipment availability with MTTR, open orders with backlog, open notifications with planned share, and maintenance cost of the year; orders due; preventive maintenance due; *Schedule Due Plans*; tiles grouped as *Technical Objects*, *Execution* and *Preventive Maintenance*</li><li>List reports: search, status filter, sorting, CSV export, deep links such as `#/maintenance-orders?status=created`; amounts with currency, efforts in hours</li><li>Object pages: display, edit and create, with process buttons that appear only in the right state and with the right scope:<ul><li>*Create Order* and *Postpone* for notifications</li><li>*Release*, *Start Work*, *Complete*, *Close* and *Cancel* for orders</li><li>*Schedule*, *Suspend* and *Complete* for plans</li><li>*Decommission* for technical objects</li></ul>Equipment shows its maintenance history and orders show effort and cost progress. Pages also list related objects and offer value help for references.</li><li>Sign-in (with optional tenant), help (19 topics, context-sensitive), password change, user administration and tenant administration</li><li>Responsive phone layout; SAP Quartz Light / Dark and High Contrast themes</li></ul> |
| **Maintenance processes** | <ul><li>**Notification → order** (`POST maintenance-notifications/{id}/order`): object, priority, texts and dates come from the notification. A breakdown becomes an *emergency* order, anything else a *corrective* one. The work center defaults from the equipment and the notification is set *in process*.</li><li>**Execution**:<ul><li>*In progress*: a repair order (corrective, emergency, overhaul) takes the equipment out of operation (*in maintenance*).</li><li>*Completed*: the equipment goes back into operation, the notification is completed and its malfunction end is set.</li><li>A cancelled or deleted order hands its notification back to planning.</li></ul></li><li>**Costs**: the estimate follows planned hours × the work center's hourly rate and the actual cost follows actual hours, unless a value was overridden.</li><li>**Preventive maintenance** (`POST maintenance-plans/{id}/schedule`): creates one order per active item for the next due date and advances the plan by its cycle (days, weeks, months, years; month ends are clamped). The call is idempotent per due date. `POST maintenance-plans/schedule` schedules every plan that is due within its call horizon.</li><li>**Required dates** of a notification follow its priority: very high 0–1 days, high 0–3, medium 0–14, low 0–30.</li></ul> |
| **Business rules** | <ul><li>State machines:<ul><li>orders: *created → released → inProgress → completed → closed*; cancel before work starts; reopen a completed order; reset a released one</li><li>notifications: *outstanding → inProcess → completed*, with *postponed* and *cancelled*</li></ul>Closed and cancelled orders, cancelled notifications and completed plans are sealed.</li><li>Supervisor decisions need the *Approve* scope: releasing and closing orders, decommissioning equipment and locations, completing plans.</li><li>Unique keys per tenant: location label, equipment number, work center code, notification, order and plan numbers; spare-part item numbers per equipment (`0010`, `0020`, … derived).</li><li>The location hierarchy has no cycles. Decommissioned objects take no new notifications, orders, items or installations. Equipment with open orders cannot be decommissioned. A notification with an open order cannot be completed. A released order needs a work center, and inactive work centers take no orders.</li><li>Field rules: notifications, orders and items need an equipment or a functional location; end dates are not before start dates; warranty does not end before installation; spare-part quantities are positive.</li><li>Referential integrity within a tenant; automatic stamps record who released and who completed an order, and when.</li></ul> |
| **Integrations** | Domain events fire on real status transitions: order release → `erp-order-release`, technical completion → `erp-order-confirmation`, new breakdown notification → `breakdown-alert`. The default gateway logs each trigger; plug in an HTTP client for SAP S/4HANA or an alerting system. |
| **Multi-tenancy** | <ul><li>Every business object, user, audit entry and token belongs to one tenant (`zid`); every query is tenant-scoped, and usernames are unique per tenant.</li><li>The **provider tenant** holds the platform administrators. They onboard tenants together with their first administrator, suspend and reactivate tenants, and offboard suspended tenants (all business data and users are purged).</li><li>A suspended tenant cannot sign in, refresh or call the API.</li><li>On SAP BTP the service runs in XSUAA **shared** mode with the **SaaS registry**: subscriptions call `PUT/DELETE /callback/v1.0/tenants/{tenantId}`, and the tenant id is the consumer subaccount's zone id.</li><li>Sign-in needs the tenant key only when the username exists in several tenants.</li></ul> |
| **Sign-in and JWT** | Local sign-in issues HS256 JWTs; XSUAA tokens (RS256) are verified on SAP BTP. Tokens refresh automatically and are revoked on logout or refresh. A deactivated or locked user, or a suspended tenant, loses access immediately. |
| **Identity and access management** | <ul><li>Users, roles (Viewer, Technician, Maintenance Planner, Maintenance Supervisor, Administrator, Platform Administrator) and scopes (Display, Edit, Approve, Admin, Platform)</li><li>Own profile: display name, e-mail and language</li><li>PBKDF2-SHA256 password hashing and a password policy; lockout after failed sign-ins, unlock and reset</li><li>Security audit log per tenant</li><li>Guards:<ul><li>no self-lockout, and the last administrator cannot be removed</li><li>the Platform Administrator role exists only in the provider tenant, and only platform administrators can grant it or change platform accounts</li></ul></li></ul> |
| **Help** | In-app help in all four languages, 19 topics: getting started, sign-in, launchpad, search, notifications, list report and object page, technical objects, spare parts, notifications process, orders, approvals, preventive maintenance, roles, users, tenants, profile, settings, API. Every page has a context help button. The web UI has its own help page. OpenAPI 3 reference. |
| **i18n** | English, French, German and Japanese throughout: Fiori texts, web UI texts, number and date formats, help, and backend error messages (chosen by `Accept-Language`, `?lang=` or the user's language setting). |
| **Storage** | `memory`, `file`, `postgres` or `mongodb`, all behind one storage port. Database stores add a write-through cache. |
| **Operations** | Health and metrics endpoints, a CLI (`--check-config`, `--hash-password`), configuration precedence ending in `VCAP_SERVICES`, container image and Kubernetes manifests. |

---

## Quick start (local)

Prerequisites: `dmd` or `ldc2`, and `dub`. Node.js 20+ is needed only for the approuter and the UI5 tooling.

```bash
cd backend
EAM_ADMIN_PASSWORD='Admin12345x' EAM_DEMO_PASSWORD='Demo12345xy' dub run --compiler=ldc2
```

Open <http://localhost:8120> for the Fiori app, or <http://localhost:8120/ui/> for the server-side web UI.

| User | Password | Role |
|------|----------|------|
| `admin` | value of `EAM_ADMIN_PASSWORD` | Platform Administrator (provider tenant `default`) |
| `technician`, `planner`, `supervisor`, `viewer` | value of `EAM_DEMO_PASSWORD` | Technician, Maintenance Planner, Maintenance Supervisor, Viewer |

- Without `EAM_ADMIN_PASSWORD` the service generates a random admin password and logs it once at the first start.
- Demo users are created only when `EAM_DEMO_PASSWORD` is set.
- Demo business data comes from `backend/data/seed/demo.json` and is loaded into empty stores of the provider tenant. Set `EAM_SEED_DEMO=false` to switch seeding off. The 49 records are:
  - 7 functional locations (Hamburg and Munich plants; the water treatment is under construction)
  - 4 work centers and 8 equipment items (palletizing robot R-2 in maintenance, an old labeller decommissioned)
  - 7 spare parts
  - 7 notifications (an open breakdown with its order in progress)
  - 8 orders (one waiting for release, one ready to close)
  - 4 maintenance plans (quarterly, annual, weekly and a 500-hour counter plan) and 4 items

To try multi-tenancy, sign in as `admin` and open **Tenants** in the user menu. Onboard a tenant (key `acme`, first administrator `admin`), then sign in with tenant `acme`.

[`examples/seed-data.sh`](examples/seed-data.sh) walks through a complete flow over the REST API: location, work center, equipment and spare part → breakdown notification → order → release → work → completion → maintenance plan → scheduling → equipment history.

```bash
BASE_URL=http://localhost:8120 USER_NAME=supervisor PASSWORD='Demo12345xy' examples/seed-data.sh
```

### Frontend only (UI5 tooling)

```bash
cd frontend && npm install
npm start          # http://localhost:8080, proxies /api to http://localhost:8120
npm run start:mock # no backend: in-browser mock with data from localService/
npm test           # QUnit tests
```

You can also add `?mock=true` to the URL served by the backend to use the mock.

### Container

```bash
docker build -t uim-platform/eam .            # or: podman build -t uim-platform/eam -f Containerfile .
docker run -p 8120:8120 -e EAM_ADMIN_PASSWORD='Admin12345x' -e EAM_JWT_SECRET=$(openssl rand -hex 32) uim-platform/eam
```

The image uses the `file` store under `/app/backend/data/store`; mount a volume there to keep data. For Kubernetes, see [`k8s/`](k8s/): a ConfigMap holds the settings, a Secret `eam-secrets` holds the JWT secret, admin password and database URLs, and a PersistentVolumeClaim holds the file store.

---

## Architecture

The backend follows **hexagonal / clean architecture**. Dependencies point inwards only: presentation and persistence depend on application and ports, which depend on the domain. The domain has no framework dependencies; it does not use vibe.d or JSON.

```text
backend/
├── config/default.json   defaults (port, storage, auth, maintenance, tenancy)
├── data/i18n/            backend messages and web UI texts (en, fr, de, ja), compiled in
├── data/seed/demo.json   demo plant maintenance data
├── views/                Diet templates of the web UI (tabler.io, htmx)
├── tests/                use-case tests, test runner, HTTP smoke test
└── source/uim/platform/eam/
    ├── domain/           entities (with field annotations, incl. Tenant), types, enumerations, exceptions,
    │                     services (status policy, validator, maintenance calendar, lifecycle stamps)
    ├── ports/            repositories (incl. tenants, tenant data purger), storages, services, usecases,
    │                     messaging (domain events), gateways (integrations)
    ├── application/      usecases (generic CRUD, maintenance operations, global search, authentication
    │                     and profile, IAM, tenants, overview and notifications),
    │                     services (authorization, tenancy, references, password policy), dtos
    ├── persistence/      storages (memory, file, postgres, mongodb, cache), repositories, mappers, records
    ├── infrastructure/   configuration (config, i18n, clock, ids, seed), security (JWT, PBKDF2, audit),
    │                     logging, monitoring, clients (integration gateway), workers (event bus,
    │                     housekeeping), container (composition root)
    └── presentation/     http (pipeline, controllers incl. tenants and SaaS callbacks, OpenAPI, router),
                          web (SSR with tabler.io and htmx), cli, odata (extension point)
```

Key design decisions:

- **One source of truth for each entity.** Entities are plain structs with annotations such as `@Required`, `@Column`, `@Ref("equipment")`, `@Range`, `@DateValue`, `@LongText` and `@System`. Compile-time reflection derives the following from them, so adding a field is a one-line change:
  - validation and the JSON codec
  - `/api/v1/eam/$metadata` and the OpenAPI document
  - the Fiori list columns, forms and related-object sections, and the web UI forms
  - the MongoDB indexes
- **One generic use case and controller** (`ManageEntitiesUseCase!T`, `EntityController!T`) serve all eight entity sets. They enforce, in this order:
  1. authorization and tenant isolation
  2. lifecycle rules
  3. derivations
  4. validation and references
  5. stamps and cross-aggregate rules

  Domain rules plug in through `addRule` and `addDerivation`.
- **Maintenance logic is split between pure domain services and one application service.**
  - `MaintenanceCalendar` handles cycles, due dates, required-date windows and repair hours.
  - `StatusPolicy` holds the state machines and supervisor decisions.
  - `MaintenanceOperationsUseCase` holds the rules, the derivations and the actions (order from notification, plan scheduling, equipment history). It also does the postings that run on domain events after a change is saved: equipment availability and notification status.
- **Tenancy is a cross-cutting rule, not a filter added per screen.** Repositories take the tenant from the principal and the pipeline rejects suspended tenants. `TenancyPolicy` names the provider tenant, and `requirePlatform` guards tenant administration and the SaaS callbacks.
- **One search over all entity sets.** `GlobalSearchUseCase` runs the entity use cases' search for every set the user may display and labels hits from the metadata (number · text).
- **Storage is a document port** (`IDocumentStore`), so every storage technology stores the same records.
- **Errors are business exceptions with i18n keys**, mapped to status codes with localized messages and field details.
- **Two UIs on the same ports.** The Fiori app uses the REST API; the `/ui` web UI calls the same use cases in-process. Neither contains business rules.

See [uml.md](uml.md) for the package, class, component, sequence, state and deployment diagrams.

---

## Configuration

Settings are applied in this order; later sources override earlier ones:

1. built-in defaults
2. `backend/config/default.json` (or the file named in `EAM_CONFIG`)
3. environment variables
4. `VCAP_SERVICES` (SAP BTP bindings)

Show the effective configuration with `./build/uim-eam-platform-service --check-config`; secrets are masked. Create a password hash for a seed file with `--hash-password`.

| Environment variable | Default | Description |
|----------------------|---------|-------------|
| `EAM_HOST` / `EAM_PORT` (`PORT` on CF) | `0.0.0.0` / `8120` | Bind address and port |
| `EAM_FRONTEND_PATH` | `../frontend` | Folder of the Fiori app served at `/` |
| `EAM_CORS_ORIGINS` | `http://localhost:8080` | Comma-separated allowed origins |
| `EAM_HTTPS` | `false` | Set to `true` when users reach the service through HTTPS (also when TLS ends at a proxy): sends HSTS and marks the `/ui` session cookie `Secure` |
| `EAM_TRUST_PROXY` | `false` | Take the client address from the last `X-Forwarded-For` entry. Set to `true` behind a reverse proxy or ingress; otherwise all users share the proxy's address in the sign-in limit. Never enable it when clients can reach the service directly |
| `EAM_REQUESTS_PER_MINUTE` | `600` | API requests per user and minute, `0` = no limit |
| `EAM_LOGIN_ATTEMPTS_PER_ADDRESS` | `30` | Failed sign-ins per client address within the lock time (15 minutes), `0` = no limit |
| `EAM_LOG_LEVEL` | `info` | `trace`, `debug`, `info`, `warn` or `error` |
| `EAM_STORAGE` | `memory` | `memory`, `file`, `postgres` or `mongodb` |
| `EAM_STORAGE_PATH` | `data/store` | Directory of the file store |
| `EAM_POSTGRES_URL` (`DATABASE_URL`) | – | `postgres://user:pw@host:5432/db?sslmode=require` |
| `EAM_MONGO_URL` (`MONGODB_URI`) / `EAM_MONGO_DB` | `mongodb://localhost:27017` / `eam` | MongoDB connection and database |
| `EAM_STORAGE_CACHE` | `true` | Write-through cache for postgres and mongodb (set `false` when running several instances) |
| `EAM_AUTH_MODE` | `local` | `local` (built-in identity management, HS256) or `xsuaa` (set automatically when XSUAA is bound) |
| `EAM_JWT_SECRET` | random per start | HS256 secret of at least 32 characters. Set it in production |
| `EAM_JWT_ISSUER` | `uim-eam` | `iss` / `aud` of local tokens |
| `EAM_TOKEN_TTL_MINUTES` | `60` | Access token lifetime |
| `EAM_PASSWORD_ITERATIONS` | `600000` | PBKDF2 iterations; weaker hashes are renewed at the next sign-in |
| `EAM_ADMIN_USER` / `EAM_ADMIN_PASSWORD` | `admin` / generated | Bootstrap platform administrator, created when there are no users yet |
| `EAM_DEMO_PASSWORD` | – | Creates the demo users `technician`, `planner`, `supervisor` and `viewer` |
| `EAM_SEED_DEMO` | `true` | Load `data/seed/demo.json` into empty collections |
| `EAM_PROVIDER_TENANT` | `default` (XSUAA: the provider zone id) | Tenant of the platform administrators (`tenancy.providerTenant`) |
| `EAM_PROVIDER_NAME` | `Provider` | Display name of the provider tenant (`tenancy.providerName`) |
| `EAM_EQUIPMENT_DOWN_DURING_REPAIR` | `true` | Repair orders in progress set the equipment *in maintenance* (`maintenance.equipmentDownDuringRepair`) |
| `EAM_COMPLETE_NOTIFICATION_WITH_ORDER` | `true` | Technical completion of an order completes its notification (`maintenance.completeNotificationWithOrder`) |
| `EAM_REQUIRE_WORK_CENTER_ON_RELEASE` | `true` | A released order needs a work center (`maintenance.requireWorkCenterOnRelease`) |
| `EAM_WARRANTY_WARNING_DAYS` | `60` | Horizon of the *warranty expiring* alert (`maintenance.warrantyWarningDays`) |

---

## Storage

| Type | Use for | Notes |
|------|---------|-------|
| `memory` | Development, tests, demos | Volatile |
| `file` | Single node, simple durability | One JSON file per collection in `storage.path`; atomic rewrite |
| `postgres` | Production with a SQL database | One JSONB table `eam_documents (collection, id, tenant_id, doc)`, created automatically |
| `mongodb` | Production with documents | One collection per entity (`eam_equipment`, `eam_maintenance_orders`, …, `eam_tenants`); indexes on `tenantId` derived from the entity list |

Each document carries its `tenantId`. Offboarding a tenant deletes its documents in every business collection and its users. If the store is unreachable, `GET /api/v1/health` returns `503`.

---

## Security, sign-in, identity and tenants

- **Local mode:**
  - `POST /api/v1/auth/login` with `username`, `password` and an optional `tenant` returns an HS256 JWT with the claims `sub`, `user_name`, `zid` (tenant), `roles`, `scope`, `jti`, `exp`, `iss` and `aud`.
  - An ambiguous username without a tenant is rejected with `error.tenantRequired`.
  - A suspended tenant is reported only after the password has been verified, so tenant status is never revealed to unauthenticated callers.
- **XSUAA mode (SAP BTP):**
  - The approuter signs the user in and forwards the JWT.
  - The backend verifies RS256 and the audience (tokens of other applications are rejected) and maps the scopes `<xsappname>.Display|Edit|Approve|Admin|Platform`; the tenant is the `zid` claim.
  - Local sign-in and user administration are switched off.
- **Tokens follow the user record (local mode):** role changes, deactivation and locks take effect with the next request. A password change or reset ends all sessions of the user; `POST /auth/password` returns a new token for the session that made the change.
- **Limits:** 30 failed sign-ins per client address in 15 minutes, 5 wrong passwords per account, 600 API requests per user and minute. Exceeding a limit gives `429` with `Retry-After` (a locked account `423`). The counters are kept in memory per instance.
- **Hardening:** a fixed expected algorithm, constant-time signature comparison, equal timing for unknown users, lockout after 5 failed attempts for 15 minutes, security headers, a 1 MiB body limit, and CSRF tokens behind the approuter and in the web UI.

| Role | Scopes | Typical user | Role collection on BTP |
|------|--------|--------------|------------------------|
| Viewer | Display | Controlling, management, auditors | `EAM_Viewer` |
| Technician | Display, Edit | Maintenance technicians, operators reporting malfunctions | `EAM_Technician` |
| Maintenance Planner | Display, Edit | Work preparation, maintenance planning | `EAM_MaintenancePlanner` |
| Maintenance Supervisor | Display, Edit, Approve | Maintenance leads | `EAM_MaintenanceSupervisor` |
| Administrator | Display, Edit, Approve, Admin | Tenant administrators | `EAM_Administrator` |
| Platform Administrator | all, incl. Platform | Operators of the provider tenant | assigned in the provider subaccount only |

---

## Web UI (tabler.io)

Besides the Fiori app, the backend serves a server-side rendered UI at **`http://localhost:8120/ui/`**: [tabler.io](https://tabler.io) styling, [htmx](https://htmx.org) for live search, sorting and paging, and vibe.d Diet templates from `backend/views/`.

| Page | Route |
|---|---|
| Sign in (with optional tenant) / sign out | `GET,POST /ui/login`, `POST /ui/logout` |
| Dashboard (alerts, maintenance KPIs, orders due, plans due) | `GET /ui/` |
| Search, notifications, profile (with password change), settings | `GET /ui/search`, `GET /ui/notifications`, `GET,POST /ui/profile`, `POST /ui/profile/password`, `GET,POST /ui/settings` |
| Users and security audit log (administrators, local mode) | `GET /ui/admin/users`, `GET,POST /ui/admin/users/new`, `GET,POST /ui/admin/users/<id>`, `POST /ui/admin/users/<id>/delete`, `GET /ui/admin/audit` |
| Help | `GET /ui/help` |
| List report per entity set | `GET /ui/<entity-set>` |
| Create / object page / delete | `GET,POST /ui/<entity-set>/new`, `GET,POST /ui/<entity-set>/<id>`, `POST /ui/<entity-set>/<id>/delete` |

The JWT stays in a server-side session (HttpOnly, SameSite=Strict cookie `eam.session`) and every POST carries a per-session CSRF token. Sessions are in memory: run one instance, or use sticky sessions, when scaling out.

---

## REST API

The OpenAPI 3 description is at `/api/v1/openapi.json`. Send `Authorization: Bearer <token>` with every call, and `Accept-Language: fr` (or `?lang=fr`) to get messages in another language (`en`, `fr`, `de`, `ja`). Request bodies must be `application/json`; anything else gives `415`.

| Method | Path | Scope |
|--------|------|-------|
| GET | `/api/v1/health`, `/health` | public |
| GET | `/api/v1/auth/config` (`mode`, `multiTenant`, `providerTenant`, languages) | public |
| POST | `/api/v1/auth/login` (`username`, `password`, `tenant`) | public |
| POST | `/api/v1/auth/refresh`, `/api/v1/auth/logout` | authenticated |
| POST | `/api/v1/auth/password` (`currentPassword`, `newPassword`) → `200` with a new token; all others become invalid | authenticated |
| GET | `/api/v1/auth/me` (incl. `tenantId`, `tenantName`) | authenticated |
| GET / PUT / PATCH | `/api/v1/auth/profile` | authenticated (local users) |
| GET | `/api/v1/eam/$metadata`, `/api/v1/openapi.json` | public |
| GET | `/api/v1/eam/overview` (alias `/summary`), `/api/v1/eam/notifications`, `/api/v1/eam/search?q=&top=` | Display |
| GET | `/api/v1/eam/equipment/{id}/history` | Display |
| POST | `/api/v1/eam/maintenance-notifications/{id}/order` (optional: `orderType`, `workCenterId`, `plannedHours`, dates, `assignedTo`, `notes`) | Edit |
| POST | `/api/v1/eam/maintenance-plans/{id}/schedule`, `/api/v1/eam/maintenance-plans/schedule` | Edit |
| GET | `/api/v1/eam/{set}?search=&status=&<field>=&orderby=<field> desc&$top=&$skip=` | Display |
| GET / POST / PUT / PATCH / DELETE | `/api/v1/eam/{set}[/{id}]` | Display / Edit (Approve for supervisor decisions) |
| GET / POST / PUT / PATCH / DELETE | `/api/v1/iam/users[/{id}]`; GET `/api/v1/iam/roles`, `/api/v1/iam/audit`, `/api/v1/metrics` | Admin |
| GET / POST / PUT / PATCH / DELETE | `/api/v1/platform/tenants[/{id}]` | Platform (provider tenant) |
| PUT / DELETE | `/callback/v1.0/tenants/{tenantId}`; GET `/callback/v1.0/dependencies` | Platform (SaaS registry) |

`{set}` is one of `functional-locations`, `equipment`, `work-centers`, `material-boms`, `maintenance-notifications`, `maintenance-orders`, `maintenance-plans`, `maintenance-items`.

Onboarding a tenant:

```json
POST /api/v1/platform/tenants
{ "id": "acme", "name": "ACME Corp", "contactEmail": "it@acme.example",
  "adminUsername": "admin", "adminPassword": "…", "adminEmail": "admin@acme.example" }
```

Errors use one shape, for example releasing an order without a work center:

```json
{ "error": { "code": "validation", "status": 400, "messageKey": "error.validation",
             "message": "The data is not valid.",
             "details": [ { "field": "workCenterId", "messageKey": "validation.workCenterOnRelease",
                            "message": "…" } ] } }
```

---

## Internationalization

| Layer | Files |
|-------|-------|
| Fiori texts and help | `frontend/i18n/i18n.properties` (English), `i18n_en.properties`, `i18n_fr.properties`, `i18n_de.properties`, `i18n_ja.properties` (non-ASCII is `\u`-escaped) |
| Web UI texts and help | `backend/data/i18n/ui.properties`, `ui_fr.properties`, `ui_de.properties`, `ui_ja.properties` |
| Backend messages | `backend/data/i18n/messages.properties`, `messages_fr.properties`, `messages_de.properties`, `messages_ja.properties` |

Field labels, enum values and the domain help topics of the Fiori bundles are taken from the web UI catalog, so both UIs use the same terms. Users switch the language in the user menu, under **Settings**, or on the sign-in page.

The French and Japanese texts were machine-translated with SAP plant maintenance terms and have not been reviewed by native speakers.

To add a language: extend `supportedLanguages` (`backend/source/uim/platform/eam/domain/types/languages.d`) and the `Profile` / `User` schemas in `openapi.d`, add `messages_<code>.properties` and `ui_<code>.properties`, then `frontend/i18n/i18n_<code>.properties` with its entry in `frontend/model/languages.js` and `frontend/manifest.json`. `dub test` and `npm run check:i18n` (in `frontend/`) report missing keys and placeholders.

---

## Testing

```bash
cd backend
dub test --compiler=ldc2 --config=defaultTest   # unit and use-case tests (29 modules)
./build/uim-eam-platform-service &              # then, against a fresh start with demo data:
BASE=http://localhost:8120 ADMIN_PW=... DEMO_PW=... tests/smoke.sh   # 88 HTTP checks
(cd ../frontend && npm run check:i18n)          # Fiori texts complete in all languages
```

The smoke test changes the demo data and ends by triggering the sign-in limit of its address; restart the service (memory store) before running it again.

The use-case tests cover:

- **Generic rules:** authorization, validation, unique keys, references, the location hierarchy, decommissioning, spare-part numbering, filters and tenant isolation.
- **Corrective maintenance:** from notification to order, release, execution with equipment availability, completion with costs and notification, closing, history, cancellation, work center on release, decommissioning guards.
- **Preventive maintenance:** scheduling, idempotency, counter-based plans, call horizon, completed plans.
- **Monitoring:** overview, notifications, search and profile.
- **Authentication:** lockout, revocation, IAM guards and password change.
- **Multi-tenancy:**
  - onboarding, ambiguous sign-in, isolation, platform-role guards
  - suspension and offboarding
  - SaaS subscribe and unsubscribe
- **Demo data:** the seed is consistent; every object re-saves unchanged.

Module unit tests cover the validator, state machines, maintenance calendar, JSON codec and metadata, stores, JWT, PBKDF2, configuration and i18n. Frontend QUnit tests are in `frontend/test/unit/`; `frontend/localService/` holds the metadata and mock data exported from the demo seed for `?mock=true`.

---

## Deployment on SAP BTP (Cloud Foundry, multi-tenant)

```bash
mbt build
cf deploy mta_archives/uim-eam_1.0.0.mtar
```

- The backend runs with the binary buildpack; build it on a `cflinuxfs4`-compatible system (Ubuntu 22.04, OpenSSL 3).
- XSUAA runs in **shared** tenant mode. Its `Platform` scope is granted to the SaaS registry, which calls the backend's subscription callbacks. The provider tenant is the zone id of the provider subaccount.
- **To subscribe a consumer subaccount:**
  1. Subscribe to *Enterprise Asset Management* in the BTP cockpit.
  2. Map the route `<subdomain>-<approuter host>` to the approuter (`TENANT_HOST_PATTERN`).
  3. Assign the role collections `EAM_*` in the consumer subaccount.
- To run the approuter locally, fill `approuter/default-env.json` from a service key (the file is git-ignored), run `npm install && npm run start:local` in `approuter/`, and open <http://localhost:5000>.

---

## Reference

Based on the publicly documented capabilities of enterprise asset management and plant maintenance systems (technical objects, notification-to-order process, preventive maintenance). This is an independent implementation and is not affiliated with SAP.
