# Administration Guide – Asset Strategy and Performance Management

<!-- markdownlint-disable MD013 MD060 -->

For platform operators and tenant administrators. All settings are listed in the [README](../../README.md#configuration).

## First start

```bash
cd backend
dub build --build=release --compiler=ldc2
ASP_STORAGE=file ASP_SEED_DEMO=false ASP_ADMIN_PASSWORD='…' ASP_JWT_SECRET='…' ./build/uim-asset-strategy-performance-platform-service
```

The first start creates the provider tenant and its administrator with the roles *Administrator* and *PlatformOperator*. Without `ASP_ADMIN_PASSWORD` a generated password is written to the log once.

In production:

- Choose a permanent store with `ASP_STORAGE`. The default `memory` loses all data at restart.
- Set `ASP_JWT_SECRET` (at least 32 characters, for example from `openssl rand -hex 32`) and keep it. Otherwise all users are signed out at every restart, and several instances reject each other's tokens.
- Leave `ASP_DEMO_PASSWORD` unset and set `ASP_SEED_DEMO=false`.
- Turn `ASP_STORAGE_CACHE` off if several instances share a database.
- Use PostgreSQL or MongoDB for larger amounts of data. The file store rewrites a whole file after each call, so it suits tests and small installations.

## Tenants

Open *Tenants* in the user menu, or use `/api/v1/platform/tenants`. This needs the role *PlatformOperator* in the provider tenant.

| Action | Effect |
|--------|--------|
| Onboard | Creates the tenant with key, name, user limit (0 = unlimited), retention of archived assessments and its first administrator |
| Suspend | Users can no longer sign in, existing tokens are rejected; data is kept |
| Resume | Undoes the suspension |
| Offboard | Only for suspended tenants. Deletes all data, users and roles of the tenant permanently |

The key has 2–36 lower-case letters, digits or hyphens; users enter it at sign-in. The provider tenant can be neither suspended nor deleted.

Every object is stored under its tenant, so two tenants can use the same keys and equipment numbers.

## Users and roles

Tenant administrators use *Administration* in the left navigation of the web UI (`/ui/admin/users`), or *Users* and *Roles* in the user menu of the Fiori app. The web UI shows all roles and scopes in one authorization matrix.

- **Users**: create with roles and an initial password, reset passwords, unlock, deactivate. Five failed sign-ins lock an account for 15 minutes.
- **Roles**: built-in roles are read-only. Custom roles are sets of scopes and can be deleted once no user holds them. *Copy as new role* on any role page starts a custom role with the same scopes (Tenant Administration is never copied).
- At least one active administrator must remain, and administrators cannot lock themselves out.
- The **audit log** shows sign-ins, all identity changes and file access since the last start; they are also written to the service log.

Give field staff and service partners the role *Technician*. They can read the asset data of the tenant, record readings, report and analyse failure modes, perform assessments and upload files such as photos and inspection reports. They cannot change the asset register or make decisions. For finer control, create a custom role, for example *ShiftLead* with Display and Collaborate.

## File storage

- The metadata is stored in the document store (collection `asp_files`), the content under `ASP_FILES_PATH/<tenant>/<file id>`. With the `memory` store the content is kept in memory too, unless you set `ASP_FILES_STORAGE=filesystem`.
- `ASP_FILES_MAX_MB` limits a single file, `ASP_FILES_QUOTA_MB` all files of a tenant.
- The preview shows only PNG, JPEG, GIF and WebP images and UTF-8 text, recognised by their content, not by the declared type; SVG, HTML and every other file are always sent as downloads. Previews are logged like downloads.
- Offboarding a tenant deletes its files. Deleting an object keeps its files.
- Uploads are not scanned for viruses.
- Several instances need a shared volume for `ASP_FILES_PATH`. On Cloud Foundry the local disk is lost at every restart: bind a volume service before you use the file storage there.

## Overdue check and retention

When the service starts, and then every `ASP_HOUSEKEEPING_MINUTES`, it:

- marks equipment whose next maintenance date has passed, failure modes whose mitigation is past its due date and approved assessments whose review date has passed as overdue, and notifies once per item (the assignee of a failure mode, otherwise the holders of the responsible scope);
- deletes archived assessments older than the retention of the tenant (default 365 days);
- deletes read notifications older than `lifecycle.notificationRetentionDays` in the configuration file.

Locations, models, equipment, failure modes and instructions are never deleted automatically. Decommission, close or make them obsolete instead.

## Deployment

### Container and Kubernetes

```bash
podman build -t uim-platform/asp .
kubectl -n uim-platform create secret generic asp-secrets \
  --from-literal=ASP_JWT_SECRET="$(openssl rand -hex 32)" --from-literal=ASP_ADMIN_PASSWORD='…'
kubectl apply -f k8s/
```

The deployment runs one replica with the file store on a persistent volume. To run more, switch to PostgreSQL or MongoDB and turn the cache off.

### SAP BTP

`mbt build && cf deploy mta_archives/uim-asp_1.0.0.mtar`

- The approuter serves the Fiori app. The web UI (`/ui`) has its own sign-in for local users and is not available with XSUAA.
- Users sign in through XSUAA. Assign the role collections `ASP_Viewer` to `ASP_PlatformOperator` in the BTP cockpit. Local users, custom roles and password change are not available in this mode.
- The tenant is the identity zone (`zid`) of the token. Set `ASP_PROVIDER_TENANT` to the zone of the provider subaccount; otherwise the tenant administration stays locked.
- `xs-security.json` uses `tenant-mode: shared`. The callbacks of the SAP SaaS Provisioning service are **not implemented**, so subscriptions from other subaccounts need this integration first.
- Users of a zone that is not registered as tenant are accepted, and their data is isolated. Register the zone under *Tenants* to set a retention or to be able to suspend it.

## Monitoring and backup

- `GET /api/v1/health` returns 503 if the store is not reachable; `GET /api/v1/metrics` (Admin) shows request figures and recent log entries.
- The service calls the integration gateway when equipment becomes critical (`equipment-critical`), when a failure mode reaches a high or critical risk (`failure-mode-high-risk`) and when an indicator turns critical (`indicator-critical`). The supplied gateway only writes to the log; replace `LoggingIntegrationGateway` to connect EAM, CMMS or IoT systems. Readings from an IoT platform are written with `PATCH /api/v1/asset-strategy-performance/indicators/{id}` and `{"currentValue": …}`.
- Back up the store directory (one JSON file per collection), or the table or collections of the database, together with `ASP_FILES_PATH`.
