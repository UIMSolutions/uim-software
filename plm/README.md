# Product Lifecycle Management (PLM)

<!-- markdownlint-disable MD013 MD060 -->

PLM keeps the engineering data of a product in one place, from the first design to obsolescence. That data covers products, product structures, bills of material (BOMs), specifications, recipes and documents. Released versions are locked. Changes go through engineering change requests, and collaborations bring suppliers and partners into design reviews, inquiries and quality issues. The feature set is modelled on SAP S/4HANA Product Lifecycle Management.

The project has four parts:

- a D / vibe.d 0.10.7 backend in hexagonal (clean) architecture
- a server-side rendered [tabler.io](https://tabler.io) web UI
- an SAP Fiori 3 / OpenUI5 frontend
- an SAP approuter for SAP BTP / Cloud Foundry

All data is isolated per tenant.

| Document                                              | For                                               |
| ----------------------------------------------------- | ------------------------------------------------- |
| [User guide](backend/docs/user-guide.md)               | Engineers, change managers, suppliers             |
| [Administration guide](backend/docs/administration.md) | Operators and tenant administrators               |
| [NAF v4](naf.md)                                       | Architecture viewpoints                           |
| [UML](uml.md)                                          | Packages, domain model, sequences, state machines |

## Quick start

```bash
cd backend
dub build
PLM_ADMIN_PASSWORD='Admin-Pass-2026' PLM_DEMO_PASSWORD='Demo-Pass-2026' \
  ./build/uim-plm-platform-service
```

Open [http://localhost:8131/ui/](http://localhost:8131/ui/) for the web UI or [http://localhost:8131/](http://localhost:8131/) for the Fiori app.

| Tenant                          | Users                                                                                           |
| ------------------------------- | ----------------------------------------------------------------------------------------------- |
| empty or `default` (provider) | `admin` (admin password); `supplier`, `engineer`, `manager`, `viewer` (demo password) |
| `acme`                        | `admin`, `engineer` (demo password)                                                         |

The demo data is an e-bike maker: 19 products with a multi-level BOM, structures, specifications, a recipe, documents, change requests and collaborations. The `acme` tenant has its own small data set.

The browser loads OpenUI5 1.120 from `sdk.openui5.org`, and tabler.io and htmx from `cdn.jsdelivr.net`. To run the frontend without a backend, open `index.html?mock=true`.

## What it does

- **Products**: in design → in review → released → phase-out / blocked → obsolete. A finished or semi-finished product needs a released BOM before it can be released. A product that is still used in a BOM, recipe or structure cannot be made obsolete.
- **Released objects**: BOMs, product structures, specifications, recipes and documents run through draft → in review → released → obsolete.
  - A released version is locked: only its status can change.
  - *Revise* (Approve scope) reopens it for review and moves the revision on: A → B, Z → AA, 01 → 02.
  - Obsolete objects are sealed.
- **Bills of material**: components are entered as `PRD-1101:2` or `PRD-1300:0.4 KG`, one per line or separated by commas.
  - The backend checks that each line is valid and that every component exists.
  - It rejects cycles.
  - A BOM can only be released if all its components are released or in phase-out.
- **Analyses**:
  - multi-level **BOM explosion** with cumulated quantities
  - **where-used** list over BOMs, recipes and structures
  - **impact analysis** of a change request: affected objects and the assemblies the change ripples into
- **Change control**: draft → submitted → in review → approved / rejected → implemented → closed.
  - Approval reopens the released objects it affects for revision.
  - Implementation releases them again, in the name of the decider.
  - The product shows how many changes are open.
- **Collaborations**: design reviews, supplier inquiries, quality issues, compliance checks and tasks, each with an assignee and a due date. Quality issues are broadcast to the change managers.
- **Monitoring**: overdue change requests and collaborations are flagged and their assignees are notified. Closed collaborations are purged after the retention period of the tenant.
- **Application shell**:
  - central search
  - notifications for submissions, decisions, releases, assignments and overdue items
  - context help
  - a user menu with language (English / German), profile, settings and password change
- **Web UI** (`/ui/`): Diet templates with tabler.io and htmx, in English and German.
  - Overview, lists, object pages with BOM explosion, where-used, impact and attachments, profile, settings (language, light / dark theme) and help.
  - Users, roles with an authorization matrix, and the audit log for administrators. Tenants are managed in the Fiori app.
- **Fiori app**: launchpad with *Needs Attention*, key figures, pending decisions, change hotspots and the product portfolio. It also has list reports, and object pages with lifecycle actions and the three analyses.
- **File storage**: drawings, CAD files, certificates and test reports, on their own or attached to any object.
  - Each file has a SHA-256 digest.
  - A size limit and a tenant quota apply.
  - Every access is audited.
  - Downloads are always sent as attachments.
- **Identity**: sign-in with lockout and a password policy, six built-in roles, custom roles per tenant and an audit log.
- **Multi-tenancy**: platform operators onboard, suspend and offboard tenants, with user limits and retention periods.

## Roles

| Role             | Scopes                                      |
| ---------------- | ------------------------------------------- |
| Viewer           | Display                                     |
| Collaborator     | Display, Collaborate                        |
| ProductEngineer  | Display, Collaborate, Edit                  |
| ChangeManager    | Display, Collaborate, Edit, Approve         |
| Administrator    | all of the above and Admin                  |
| PlatformOperator | Display, TenantAdmin (provider tenant only) |

| Scope           | Allows                                                                                                                                           |
| --------------- | ------------------------------------------------------------------------------------------------------------------------------------------------ |
| `Display`     | read all product data                                                                                                                            |
| `Collaborate` | raise and edit change requests, work on collaborations, upload files and delete own files                                                        |
| `Edit`        | maintain products, structures, BOMs, specifications, recipes and documents; implement change requests; delete change requests and collaborations |
| `Approve`     | release, revise, block and obsolete objects; decide change requests; delete files of others                                                      |
| `Admin`       | users, roles, audit log and metrics of the own tenant                                                                                            |
| `TenantAdmin` | tenant lifecycle; cannot be granted in custom roles                                                                                              |

## API

Paths are relative to `/api/v1/`. Everything except `health`, `openapi.json`, `plm/$metadata`, `auth/config` and `auth/login` needs `Authorization: Bearer <token>`. The tenant comes from the token. `Accept-Language: de` returns German messages.

| Area            | Endpoints                                                                                                                                                                                                      |
| --------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Session         | `GET auth/config`, `POST auth/login`, `POST auth/refresh`, `POST auth/logout`, `GET auth/me`, `GET auth/tenant`, `POST auth/password`, `GET/PUT/PATCH auth/profile`                            |
| Entities        | `GET/POST plm/{set}` and `GET/PUT/PATCH/DELETE plm/{set}/{id}` for `products`, `product-structures`, `boms`, `specifications`, `recipes`, `documents`, `change-requests`, `collaborations` |
| Analyses        | `GET plm/products/{id}/explosion`, `GET plm/products/{id}/where-used`, `GET plm/change-requests/{id}/impact`                                                                                             |
| Shell           | `GET plm/overview`, `GET plm/search?q=`, `GET/DELETE plm/notifications`, `POST plm/notifications/read-all`, `POST plm/notifications/{id}/read`, `DELETE plm/notifications/{id}`                    |
| Files           | `GET/POST files` (multipart field `file`, optional `description`, `entitySet`, `entityId`), `GET files/usage`, `GET/PUT/PATCH/DELETE files/{id}`, `GET files/{id}/content`                     |
| Users and roles | `GET/POST iam/users`, `GET/PUT/PATCH/DELETE iam/users/{id}`, the same for `iam/roles`, `GET iam/scopes`, `GET iam/directory`, `GET iam/audit`                                                      |
| Tenants         | `GET/POST platform/tenants`, `GET/PUT/PATCH/DELETE platform/tenants/{id}`                                                                                                                                  |
| System          | `GET health`, `GET metrics`, `GET openapi.json`, `GET plm/$metadata`                                                                                                                                   |

Lists accept these parameters:

- `search`
- `status`
- any field as a filter, e.g. `overdue=true` or `productType=component`
- `orderby`
- `$top` and `$skip`

A status change is an ordinary `PUT` or `PATCH` with `{"status": "…"}`. The backend checks the lifecycle and the scope.

```bash
TOKEN=$(curl -s localhost:8131/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"manager","password":"Demo-Pass-2026"}' | jq -r .access_token)
curl -s localhost:8131/api/v1/plm/products/PRD-1000/explosion -H "Authorization: Bearer $TOKEN"
curl -s -X PATCH localhost:8131/api/v1/plm/change-requests/ECR-1000 -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"status":"approved"}'
```

## Changes for clients of the previous version

This version replaces the earlier flat PLM service. These points are not compatible:

- Every call needs a token, and the tenant comes from that token.
- Paths start with `/api/v1/plm/`. Product structures are `product-structures`, bills of material `boms`, change requests `change-requests`.
- Lists return only the objects of the own tenant, as `{count, total, resources}`.
- Status changes must follow the lifecycle. Referenced objects must exist, released versions are locked (`409`), and objects that are still used cannot be deleted or made obsolete (`409`).
- System fields such as `releasedBy`, `componentCount`, `level`, `openChanges`, `decidedAt` and `overdue` are calculated and ignored in requests.
- Errors have the form `{"error": {code, messageKey, message, details}}`.

## Configuration

Settings are read in this order, and later sources win:

1. `backend/config/default.json`, or the file named in `PLM_CONFIG`
2. environment variables
3. `VCAP_SERVICES`

`./build/uim-plm-platform-service --check-config` prints the result with masked secrets.

| Variable                                                          | Default                                              | Meaning                                                                                                                               |
| ----------------------------------------------------------------- | ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------- |
| `PLM_HOST`, `PLM_PORT` (`PORT`)                             | `0.0.0.0`, `8131`                                | listener                                                                                                                              |
| `PLM_STORAGE`                                                   | `memory`                                           | `memory` (lost at restart), `file`, `postgres` or `mongodb`; a database bound through `VCAP_SERVICES` is used automatically |
| `PLM_STORAGE_PATH`, `PLM_STORAGE_CACHE`                       | `data/store`, `true`                             | folder of the file store; read cache (turn off for several instances)                                                                 |
| `PLM_POSTGRES_URL` (`DATABASE_URL`)                           |                                                      | PostgreSQL connection                                                                                                                 |
| `PLM_MONGO_URL` (`MONGODB_URI`), `PLM_MONGO_DB`             |                                                      | MongoDB connection                                                                                                                    |
| `PLM_FILES_STORAGE`, `PLM_FILES_PATH`                         | `auto`, `data/files`                             | uploaded files: `memory`, `filesystem`, or `auto` (memory with the memory store, otherwise filesystem)                          |
| `PLM_FILES_MAX_MB`, `PLM_FILES_QUOTA_MB`                      | `25`, `1024`                                     | largest file; all files of a tenant (0 = unlimited)                                                                                   |
| `PLM_AUTH_MODE`                                                 | `local`                                            | `local` (signed JWT) or `xsuaa`                                                                                                   |
| `PLM_JWT_SECRET`, `PLM_JWT_ISSUER`, `PLM_TOKEN_TTL_MINUTES` | random, `uim-plm`, `60`                          | tokens; set the secret in production                                                                                                  |
| `PLM_PASSWORD_ITERATIONS`                                       | `100000`                                           | PBKDF2 rounds of the password hash                                                                                                    |
| `PLM_ADMIN_USER`, `PLM_ADMIN_PASSWORD`                        | `admin`, generated                                 | first administrator                                                                                                                   |
| `PLM_DEMO_PASSWORD`, `PLM_SEED_DEMO`, `PLM_DEMO_TENANT`     | unset, `true`, `true`                            | demo users, demo data, demo tenant `acme` (created only with a demo password)                                                       |
| `PLM_PROVIDER_TENANT`                                           | `default`                                          | key of the provider tenant                                                                                                            |
| `PLM_HOUSEKEEPING_MINUTES`                                      | `5`                                                | interval of the overdue check and housekeeping                                                                                        |
| `PLM_FRONTEND_PATH`, `PLM_CORS_ORIGINS`, `PLM_LOG_LEVEL`    | `../frontend`, `http://localhost:8080`, `info` | static files, CORS, logging                                                                                                           |

The retention of read notifications is set in the `lifecycle` section of the configuration file (`notificationRetentionDays`).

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
  source/uim/platform/plm/
    domain/                entities, lifecycle rules, validation, PLM engine (lines, revisions, explosion, cycles)
    application/           use cases (generic entity interactor, PLM operations, overview, search, files, IAM, tenants), DTOs, metadata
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
dub test -c defaultTest                                        # unit and use-case tests
BASE=http://localhost:8131 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # HTTP checks, once per fresh start with demo data
```

The frontend tests run in the browser at `/test/unit/unitTests.qunit.html`.

## Deployment

- **Container**: `docker build -t uim-platform/plm .`, with a volume at `/app/backend/data/store` for the file store and the uploaded files.
- **Kubernetes**: create the secret `plm-secrets`, then `kubectl apply -f k8s/`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-plm_1.0.0.mtar`.

The [administration guide](backend/docs/administration.md) covers each of them, including what is still needed for subscriptions from other BTP subaccounts.

## License

Apache-2.0
