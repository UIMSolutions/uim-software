# Administration Guide – Global Track and Trace

<!-- markdownlint-disable MD013 MD060 -->

For platform operators and tenant administrators. All settings are listed in the [README](../../README.md#configuration).

## First start

```bash
cd backend
dub build --build=release --compiler=ldc2
GTT_STORAGE=file GTT_SEED_DEMO=false GTT_ADMIN_PASSWORD='…' GTT_JWT_SECRET='…' ./build/uim-gtt-platform-service
```

The first start creates the provider tenant and its administrator with the roles *Administrator* and *PlatformOperator*. Without `GTT_ADMIN_PASSWORD` a generated password is written to the log once.

In production:

- Choose a permanent store with `GTT_STORAGE`. The default `memory` loses all data at restart.
- Set `GTT_JWT_SECRET` (at least 32 characters, for example from `openssl rand -hex 32`) and keep it. Otherwise all users are signed out at every restart, and several instances reject each other's tokens.
- Leave `GTT_DEMO_PASSWORD` unset and set `GTT_SEED_DEMO=false`.
- Turn `GTT_STORAGE_CACHE` off if several instances share a database.
- Use PostgreSQL or MongoDB for larger amounts of data. The file store rewrites a whole file after each call, so it suits tests and small installations. Partners should post events in batches (`gtt/ingest`).

## Tenants

Open *Tenants* in the user menu, or use `/api/v1/platform/tenants`. This needs the role *PlatformOperator* in the provider tenant.

| Action | Effect |
|--------|--------|
| Onboard | Creates the tenant with key, name, user limit (0 = unlimited), event retention and its first administrator |
| Suspend | Users can no longer sign in, existing tokens are rejected; data is kept |
| Resume | Undoes the suspension |
| Offboard | Only for suspended tenants. Deletes all data, users and roles of the tenant permanently |

The key has 2–36 lower-case letters, digits or hyphens; users enter it at sign-in. The provider tenant can be neither suspended nor deleted.

Every document is stored under its tenant, so two tenants can use the same keys and document numbers.

## Users and roles

Tenant administrators use *Administration* in the left navigation of the web UI (`/ui/admin/users`), or *Users* and *Roles* in the user menu of the Fiori app. The web UI shows all roles and scopes in one authorization matrix.

- **Users**: create with roles and an initial password, reset passwords, unlock, deactivate. Five failed sign-ins lock an account for 15 minutes.
- **Roles**: built-in roles are read-only. Custom roles are sets of scopes and can be deleted once no user holds them.
- At least one active administrator must remain, and administrators cannot lock themselves out.
- The **audit log** shows sign-ins, all identity changes and file access since the last start; they are also written to the service log.

Give each carrier or device its own user with the role *EventReporter*. It can read the tracking data of the tenant, post events and upload files such as proofs of delivery, but not change documents.

## File storage

- The metadata is stored in the document store (collection `gtt_files`), the content under `GTT_FILES_PATH/<tenant>/<file id>`. With the `memory` store the content is kept in memory too, unless you set `GTT_FILES_STORAGE=filesystem`.
- `GTT_FILES_MAX_MB` limits a single file, `GTT_FILES_QUOTA_MB` all files of a tenant.
- Offboarding a tenant deletes its files. Deleting an object keeps its files.
- Uploads are not scanned for viruses.
- Several instances need a shared volume for `GTT_FILES_PATH`. On Cloud Foundry the local disk is lost at every restart: bind a volume service before you use the file storage there.

## Overdue check and retention

At start and every `GTT_HOUSEKEEPING_MINUTES`, the service

- marks documents whose planned date has passed as overdue, sets shipments in transit to *delayed* and notifies the users with the scope Edit;
- deletes tracking events older than the retention of the tenant (default 365 days), but only if their object is finished or no longer exists;
- deletes old notifications.

## Deployment

### Container and Kubernetes

```bash
podman build -t uim-platform/gtt .
kubectl -n uim-platform create secret generic gtt-secrets \
  --from-literal=GTT_JWT_SECRET="$(openssl rand -hex 32)" --from-literal=GTT_ADMIN_PASSWORD='…'
kubectl apply -f k8s/
```

The deployment runs one replica with the file store on a persistent volume. To run more, switch to PostgreSQL or MongoDB and turn the cache off.

### SAP BTP

`mbt build && cf deploy mta_archives/uim-gtt_1.0.0.mtar`

- The approuter serves the Fiori app. The web UI (`/ui`) has its own sign-in for local users and is not available with XSUAA.
- Users sign in through XSUAA. Assign the role collections `GTT_Viewer` to `GTT_PlatformOperator` in the BTP cockpit. Local users, custom roles and password change are not available in this mode.
- The tenant is the identity zone (`zid`) of the token. Set `GTT_PROVIDER_TENANT` to the zone of the provider subaccount; otherwise the tenant administration stays locked.
- `xs-security.json` uses `tenant-mode: shared`. The callbacks of the SAP SaaS Provisioning service are **not implemented**, so subscriptions from other subaccounts need this integration first.
- Users of a zone that is not registered as tenant are accepted, and their data is isolated. Register the zone under *Tenants* to set a retention or to be able to suspend it.

## Monitoring and backup

- `GET /api/v1/health` returns 503 if the store is not reachable; `GET /api/v1/metrics` (Admin) shows request figures and recent log entries.
- When a document reports an exception, the service calls the integration gateway (`shipments-exception` and so on). The supplied gateway only writes to the log; replace `LoggingIntegrationGateway` to call another system.
- Back up the store directory (one JSON file per collection), or the table or collections of the database, together with `GTT_FILES_PATH`.
