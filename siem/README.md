# SIEM – Security Information and Event Management

<!-- markdownlint-disable MD013 MD060 -->

A multi-tenant SIEM service: a **D / vibe.d 0.10.7** backend in hexagonal (clean) architecture, an **SAP Fiori 3 / OpenUI5** frontend, a server-side rendered **tabler.io** web UI and an **SAP approuter** for deployment on SAP BTP / Cloud Foundry.

It ingests security events, correlates them with detection rules and threat intelligence, raises and de-duplicates alerts, and supports the incident response lifecycle. All data is isolated per tenant.

| Guide | For |
|-------|-----|
| [User guide](backend/docs/user-guide.md) | SOC analysts, responders, detection engineers, managers |
| [Administration guide](backend/docs/administration.md) | Operators: build, configuration, tenants, users, deployment |
| [NAFv4](nafv4.md) | Architecture viewpoints (capabilities, services, nodes) |
| [UML](uml.md) | Packages, domain model, sequences, state machines |

## Features

### Security operations

- **Event ingestion**: `POST /api/v1/siem/ingest` accepts single events or batches. Invalid events are reported by index; valid ones are accepted. Sources: syslog, CEF, LEEF, JSON, Windows, Linux, cloud, firewall, endpoint, application.
- **Correlation engine** with three rule types:
  - `singleEvent`: one matching event raises an alert.
  - `threshold`: *n* matching events within a window, grouped by source IP, destination IP, user, host or asset.
  - `threatIntel`: an event that matches an active threat indicator raises an alert.
  
  Rules follow a lifecycle (draft, testing, enabled, disabled, retired). Only SOC managers enable rules. A dry run tests a rule against the event history.
- **Alerts** carry a severity, a risk score (combining rule severity, asset criticality and indicator confidence) and a MITRE ATT&CK tactic and technique. Further matches within the de-duplication window extend an open alert instead of raising a new one. Triage actions: *assign to me*, acknowledge, investigate, resolve (with resolution) and false positive.
- **Incidents**: escalate one or more alerts, then follow the lifecycle open → investigating → contained → eradicated → recovered → closed. Each incident gets an SLA due date based on its severity and a timeline of its alerts, events and status changes. Closing requires a summary, plus lessons learned for high and critical incidents. Closed incidents are sealed, and closing resolves their alerts.
- **Threat indicators**: IP, domain, URL, file hash, e-mail, file name and user agent, each with TLP, confidence, validity and sightings.
- **Assets**: inventory with criticality. Events are linked to assets by host name or IP, and each asset has a live risk score.
- **Launchpad**: SOC KPIs (open alerts, events and alerts in the last 24 h, MTTA, MTTR, SLA compliance, false-positive rate), a severity breakdown, top alerts, top sources and MITRE tactics.

### Platform

- **Multi-tenancy**: one provider tenant (`default`) plus customer tenants, with all data isolated per tenant. Platform operators onboard a tenant together with its first administrator, and can suspend, resume and offboard tenants (offboarding purges the tenant's data). Users sign in with a tenant key.
- **Identity and access management**:
  - Local JWT login, password change with a password policy, and account lockout (5 failed attempts lock the account for 15 minutes).
  - User management.
  - **Role management**: seven built-in roles plus custom roles per tenant, built from scopes.
  - An audit log.
  - With XSUAA on SAP BTP, role collections replace local users.
- **File storage**: evidence, reports and documents per tenant, uploaded on the *Files* page or attached to any incident, alert, event, rule, indicator or asset. Each file stores a SHA-256 digest. Uploads, downloads and deletions are audited. A per-file limit and a tenant quota apply. Downloads are always sent as sandboxed attachments. Content is kept in memory or on the filesystem (`files.type`).
- **Notifications**: a personal inbox (alert raised or assigned, incident opened or assigned, rule changes) with read and dismiss actions, plus a *Needs Attention* list (critical, high or unassigned alerts, active incidents, SLA breaches).
- **Central search** in the shell bar across all entity sets.
- **User menu**: profile, settings, language (English / German), password change, Users and Roles, Tenants, Help, sign out.
- **In-app help**: context help on every page and a help center with topics in English and German.
- **OpenAPI 3** at `/api/v1/openapi.json`, and entity metadata at `/api/v1/siem/$metadata`, which drives the generic list and detail pages.

## Roles and scopes

| Scope | Allows |
|-------|--------|
| `Display` | read all SIEM data |
| `Edit` | ingest events, triage alerts, maintain assets and indicators |
| `Respond` | escalate alerts, work on incidents |
| `Engineer` | maintain and test correlation rules |
| `Approve` | SOC decisions: enable rules, close incidents, suppress events |
| `Admin` | users, roles, audit log, metrics of the own tenant |
| `TenantAdmin` | tenant lifecycle (provider tenant only; not grantable to custom roles) |

| Built-in role | Scopes |
|---------------|--------|
| Viewer | Display |
| SecurityAnalyst | Display, Edit |
| IncidentResponder | Display, Edit, Respond |
| DetectionEngineer | Display, Edit, Engineer |
| SocManager | Display, Edit, Respond, Engineer, Approve |
| Administrator | all except TenantAdmin |
| PlatformOperator | Display, TenantAdmin |

## Repository layout

```text
mta.yaml                  MTA descriptor (backend, frontend, approuter, XSUAA, database)
backend/                  D / vibe.d service
  config/default.json     defaults (overridden by environment and VCAP_SERVICES)
  data/i18n/              message and UI bundles (EN / DE, compiled in)
  data/seed/demo.json     demo data per tenant
  source/uim/platform/siem/
    domain/               entities, enumerations, validation, risk scoring, exceptions
    application/          use cases (entities, security operations, auth, users, roles, tenants,
                          notifications, overview), services (password policy), DTOs (metadata)
    ports/                repositories, storages, messaging (domain events), gateways
    infrastructure/       configuration, security (JWT / XSUAA, PBKDF2), logging, monitoring, clients, DI container
    persistence/          document repositories, storages (memory, file, postgres, mongodb, cache), records, mappers
    presentation/         http (REST controllers, pipeline, OpenAPI), web (Diet / tabler.io SSR), cli
  views/                  Diet templates of the web UI (/ui/)
  tests/                  use-case tests, smoke.sh
frontend/                 OpenUI5 app (Fiori 3, sap_horizon)
  view/ controller/       Launchpad, EntityList, EntityDetail, Users (users + roles), Tenants, Help, Login, Search
  view/fragments/         UserMenu, Notifications, Profile, Settings, Password, UserDialog, RoleDialog, TenantDialog
  model/                  session (JWT + tenant), formatter, attention, mock server
  i18n/                   EN / DE
  localService/           metadata and mock data for standalone development
  test/                   QUnit tests
approuter/                SAP approuter (xs-app.json, xs-security.json)
examples/                 scripted demo scenario and quick smoke test
k8s/                      ConfigMap, Deployment, Service
```

## Quick start

```bash
cd backend
dub build
SIEM_SEED_DEMO=true SIEM_DEMO_TENANT=true \
SIEM_ADMIN_PASSWORD='Admin-Pass-2026' SIEM_DEMO_PASSWORD='Demo-Pass-2026' \
  ./build/uim-siem-platform-service
```

Open <http://localhost:8175/> for the Fiori app or <http://localhost:8175/ui/> for the web UI.

| Tenant | Users (demo password) |
|--------|-----------------------|
| *(empty)* = `default` (provider) | `admin` (admin password, Administrator + PlatformOperator), `analyst`, `responder`, `engineer`, `manager`, `viewer` |
| `acme` | `admin`, `analyst` |

Run the frontend standalone with mock data: `cd frontend && npm install && npm start`, then open `index.html?mock=true`.

## API overview

All endpoints except health, metadata, OpenAPI, `auth/config` and `auth/login` need `Authorization: Bearer <token>`. The tenant comes from the token. `Accept-Language: de` returns German messages.

| Area | Endpoints |
|------|-----------|
| Auth | `GET auth/config`, `POST auth/login {tenant, username, password}`, `POST auth/refresh`, `POST auth/logout`, `GET auth/me`, `GET auth/tenant`, `POST auth/password`, `GET/PUT/PATCH auth/profile` |
| IAM (Admin) | `GET/POST iam/users`, `GET/PUT/PATCH/DELETE iam/users/{id}`, `GET iam/directory`, `GET/POST iam/roles`, `GET/PUT/PATCH/DELETE iam/roles/{id}`, `GET iam/scopes`, `GET iam/audit` |
| Files | `GET/POST files` (multipart field `file`, optional `description`, `entitySet`, `entityId`), `GET files/usage`, `GET/PATCH/DELETE files/{id}`, `GET files/{id}/content`. Display reads; Edit uploads and changes or deletes own files; Approve changes or deletes any file |
| Tenancy (TenantAdmin) | `GET/POST platform/tenants`, `GET/PUT/PATCH/DELETE platform/tenants/{id}` |
| Entities | `GET/POST siem/{set}`, `GET/PUT/PATCH/DELETE siem/{set}/{id}` for `security-events`, `alerts`, `incidents`, `correlation-rules`, `threat-indicators`, `assets`. Lists support `search`, `status`, any field as a filter, `orderby`, `$top` and `$skip` |
| Operations | `POST siem/ingest`, `POST siem/alerts/{id}/assign`, `POST siem/alerts/escalate`, `GET siem/incidents/{id}/timeline`, `GET siem/assets/{id}/risk`, `POST siem/correlation-rules/{id}/test`, `GET siem/threat-indicators/{id}/sightings` |
| Launchpad | `GET siem/overview`, `GET siem/search?q=`, `GET/DELETE siem/notifications`, `POST siem/notifications/read-all`, `POST siem/notifications/{id}/read`, `DELETE siem/notifications/{id}` |
| System | `GET health`, `GET metrics` (Admin), `GET openapi.json`, `GET siem/$metadata` |

Paths are relative to `/api/v1/`. Example:

```bash
TOKEN=$(curl -s -X POST localhost:8175/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"tenant":"acme","username":"analyst","password":"Demo-Pass-2026"}' | jq -r .access_token)
curl -s -X POST localhost:8175/api/v1/siem/ingest -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"timestamp":"2026-12-10T10:00:00Z","message":"Failed password","category":"authentication","outcome":"failure","sourceIp":"203.0.113.9"}'
```

## Configuration

Precedence: `backend/config/default.json` (or `SIEM_CONFIG`) → environment → `VCAP_SERVICES`.

| Variable | Default | Description |
|----------|---------|-------------|
| `SIEM_HOST` / `SIEM_PORT` (`PORT`) | `0.0.0.0` / `8175` | bind address and port |
| `SIEM_STORAGE` | `file` | `memory`, `file`, `postgres`, `mongodb` |
| `SIEM_STORAGE_PATH`, `SIEM_STORAGE_CACHE` | `data/store`, `true` | file store location, read cache (disable for several instances) |
| `SIEM_POSTGRES_URL` (`DATABASE_URL`), `SIEM_MONGO_URL` (`MONGODB_URI`), `SIEM_MONGO_DB` | | database connections |
| `SIEM_FILES_STORAGE`, `SIEM_FILES_PATH` | `auto`, `data/files` | file content store: `memory`, `filesystem`, or `auto` (memory with the memory store, else filesystem) |
| `SIEM_FILES_MAX_MB`, `SIEM_FILES_QUOTA_MB` | `25`, `1024` | largest upload, storage quota per tenant (`0` = unlimited); the HTTP request limit follows the upload limit |
| `SIEM_AUTH_MODE` | `local` | `local` (JWT HS256) or `xsuaa` |
| `SIEM_JWT_SECRET`, `SIEM_JWT_ISSUER`, `SIEM_TOKEN_TTL_MINUTES` | random per start, `uim-siem`, `60` | token settings; always set the secret in production |
| `SIEM_ADMIN_USER`, `SIEM_ADMIN_PASSWORD` | `admin`, generated | bootstrap administrator of the provider tenant |
| `SIEM_DEMO_PASSWORD`, `SIEM_SEED_DEMO` | unset, `true` | demo users (only with a demo password) and demo data (into empty collections) |
| `SIEM_PROVIDER_TENANT`, `SIEM_DEMO_TENANT` | `default`, `false` | provider tenant key, demo tenant `acme` |
| `SIEM_ALERT_DEDUP_MINUTES` | `60` | window in which repeated matches extend an open alert |
| `SIEM_LOOKBACK_MINUTES` | `1440` | event history used by threshold rules and rule tests |
| `SIEM_NOTIFY_SEVERITY` | `high` | minimum alert severity that notifies all analysts |
| `SIEM_FRONTEND_PATH`, `SIEM_CORS_ORIGINS`, `SIEM_LOG_LEVEL` | | static frontend, CORS, log level |

`./build/uim-siem-platform-service --check-config` prints the effective configuration (with secrets masked).

## Tests

```bash
cd backend
dub test -c defaultTest                                                         # 28 modules: domain, use cases, config, web models
BASE=http://localhost:8175 ADMIN_PW=… DEMO_PW=… tests/smoke.sh                  # ~65 HTTP checks against a fresh start
BASE_URL=http://localhost:8175 PASSWORD=… ../examples/smoke-test.sh             # scripted detection scenario
```

The frontend QUnit tests are in `frontend/test/` (`test/unit/unitTests.qunit.html`).

## Deployment

- **Container**: `docker build -t uim-platform/siem .`; mount a volume at `/app/backend/data/store` for the file store.
- **Kubernetes**: `kubectl apply -f k8s/` (configure `k8s/configmap.yaml` and create the Secret `siem-secrets` first).
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-siem_1.0.0.mtar`. The approuter is the single entry point. XSUAA (`approuter/xs-security.json`) defines the scopes, role templates and role collections `SIEM_Viewer` … `SIEM_PlatformOperator`. The tenant of a request is the token's `zid`.

## License

Apache-2.0 – Copyright © 2018-2026, Ozan Nurettin Süel
