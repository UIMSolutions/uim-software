# Administration Guide – Product Lifecycle Management

<!-- markdownlint-disable MD013 MD060 -->

For platform operators and tenant administrators. All settings are listed in the [README](../../README.md#configuration).

## First start

```bash
cd backend
dub build --build=release --compiler=ldc2
PLM_STORAGE=file PLM_SEED_DEMO=false PLM_ADMIN_PASSWORD='…' PLM_JWT_SECRET='…' ./build/uim-plm-platform-service
```

The first start creates the provider tenant and its administrator with the roles *Administrator* and *PlatformOperator*. Without `PLM_ADMIN_PASSWORD` a generated password is written to the log once.

In production:

- Choose a permanent store with `PLM_STORAGE`. The default `memory` loses all data at restart.
- Set `PLM_JWT_SECRET` (at least 32 characters, for example from `openssl rand -hex 32`) and keep it. Otherwise all users are signed out at every restart, and several instances reject each other's tokens.
- Leave `PLM_DEMO_PASSWORD` unset and set `PLM_SEED_DEMO=false`.
- Turn `PLM_STORAGE_CACHE` off if several instances share a database.
- Use PostgreSQL or MongoDB for larger amounts of data. The file store rewrites a whole file after each call, so it suits tests and small installations.

## Tenants

Open *Tenants* in the user menu, or use `/api/v1/platform/tenants`. This needs the role *PlatformOperator* in the provider tenant.

| Action | Effect |
|--------|--------|
| Onboard | Creates the tenant with key, name, user limit (0 = unlimited), retention of closed collaborations and its first administrator |
| Suspend | Users can no longer sign in, existing tokens are rejected; data is kept |
| Resume | Undoes the suspension |
| Offboard | Only for suspended tenants. Deletes all data, users and roles of the tenant permanently |

The key has 2–36 lower-case letters, digits or hyphens; users enter it at sign-in. The provider tenant can be neither suspended nor deleted.

Every object is stored under its tenant, so two tenants can use the same keys and product numbers.

## Users and roles

Tenant administrators use *Administration* in the left navigation of the web UI (`/ui/admin/users`), or *Users* and *Roles* in the user menu of the Fiori app. The web UI shows all roles and scopes in one authorization matrix.

- **Users**: create with roles and an initial password, reset passwords, unlock, deactivate. Five failed sign-ins lock an account for 15 minutes.
- **Roles**: built-in roles are read-only. Custom roles are sets of scopes and can be deleted once no user holds them.
- At least one active administrator must remain, and administrators cannot lock themselves out.
- The **audit log** shows sign-ins, all identity changes and file access since the last start; they are also written to the service log.

Give suppliers and partners their own users with the role *Collaborator*. They can read the product data of the tenant, raise change requests, work on collaborations and upload files such as certificates. They cannot change product data. For finer control, create a custom role, for example *SupplierQuality* with Display and Collaborate.

## File storage

- The metadata is stored in the document store (collection `plm_files`), the content under `PLM_FILES_PATH/<tenant>/<file id>`. With the `memory` store the content is kept in memory too, unless you set `PLM_FILES_STORAGE=filesystem`.
- `PLM_FILES_MAX_MB` limits a single file, `PLM_FILES_QUOTA_MB` all files of a tenant.
- Offboarding a tenant deletes its files. Deleting an object keeps its files.
- Uploads are not scanned for viruses.
- Several instances need a shared volume for `PLM_FILES_PATH`. On Cloud Foundry the local disk is lost at every restart: bind a volume service before you use the file storage there.

## Overdue check and retention

When the service starts, and then every `PLM_HOUSEKEEPING_MINUTES`, it:

- marks change requests and collaborations whose due date has passed as overdue, and notifies their assignees once;
- deletes closed and cancelled collaborations older than the retention of the tenant (default 365 days);
- deletes read notifications older than `lifecycle.notificationRetentionDays` in the configuration file.

Products, BOMs, documents and change requests are never deleted automatically. Make them obsolete or close them instead.

## Deployment

### Container and Kubernetes

```bash
podman build -t uim-platform/plm .
kubectl -n uim-platform create secret generic plm-secrets \
  --from-literal=PLM_JWT_SECRET="$(openssl rand -hex 32)" --from-literal=PLM_ADMIN_PASSWORD='…'
kubectl apply -f k8s/
```

The deployment runs one replica with the file store on a persistent volume. To run more, switch to PostgreSQL or MongoDB and turn the cache off.

### SAP BTP

`mbt build && cf deploy mta_archives/uim-plm_1.0.0.mtar`

- The approuter serves the Fiori app. The web UI (`/ui`) has its own sign-in for local users and is not available with XSUAA.
- Users sign in through XSUAA. Assign the role collections `PLM_Viewer` to `PLM_PlatformOperator` in the BTP cockpit. Local users, custom roles and password change are not available in this mode.
- The tenant is the identity zone (`zid`) of the token. Set `PLM_PROVIDER_TENANT` to the zone of the provider subaccount; otherwise the tenant administration stays locked.
- `xs-security.json` uses `tenant-mode: shared`. The callbacks of the SAP SaaS Provisioning service are **not implemented**, so subscriptions from other subaccounts need this integration first.
- Users of a zone that is not registered as tenant are accepted, and their data is isolated. Register the zone under *Tenants* to set a retention or to be able to suspend it.

## Monitoring and backup

- `GET /api/v1/health` returns 503 if the store is not reachable; `GET /api/v1/metrics` (Admin) shows request figures and recent log entries.
- The service calls the integration gateway when a change request is submitted (`change-submitted`), when one is implemented (`change-implemented`) and when a product is blocked (`product-blocked`). The supplied gateway only writes to the log; replace `LoggingIntegrationGateway` to connect ERP or MES systems.
- Back up the store directory (one JSON file per collection), or the table or collections of the database, together with `PLM_FILES_PATH`.
