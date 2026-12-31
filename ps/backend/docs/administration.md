# Administration Guide – Project System

<!-- markdownlint-disable MD013 MD060 -->

For platform operators and tenant administrators. All settings are listed in the [README](../../README.md#configuration).

## First start

```bash
cd backend
dub build --build=release --compiler=ldc2
PS_STORAGE=file PS_SEED_DEMO=false PS_ADMIN_PASSWORD='…' PS_JWT_SECRET='…' ./build/uim-ps-platform-service
```

The first start creates the provider tenant and its administrator with the roles *Administrator* and *PlatformOperator*. Without `PS_ADMIN_PASSWORD` a generated password is written to the log once.

In production:

- Choose a permanent store with `PS_STORAGE`. The default `memory` loses all data at restart.
- Set `PS_JWT_SECRET` (at least 32 characters, for example from `openssl rand -hex 32`) and keep it. Otherwise all users are signed out at every restart, and several instances reject each other's tokens.
- Leave `PS_DEMO_PASSWORD` unset and set `PS_SEED_DEMO=false`.
- Turn `PS_STORAGE_CACHE` off if several instances share a database.
- Use PostgreSQL or MongoDB for larger amounts of data. The file store suits tests and small installations.
- Set `PS_SECURE_COOKIES=true` as soon as users reach the service through HTTPS. Over plain HTTP the sign-in at `/ui` does not work with this setting.

## Web interface

The pages under `/ui` keep the sign-in in a session on the server; the browser only gets a cookie. Sessions are in memory: they end at a restart, and several instances need sticky sessions. Users, roles and tenants are maintained in the Fiori app.

The browser needs access to `cdn.jsdelivr.net`, from where tabler.io and htmx are loaded.

## Tenants

Open *Tenants* in the user menu, or use `/api/v1/platform/tenants`. This needs the role *PlatformOperator* in the provider tenant.

| Action | Effect |
|--------|--------|
| Onboard | Creates the tenant with key, name, user limit (0 = unlimited), retention of notifications and its first administrator |
| Suspend | Users can no longer sign in, existing tokens are rejected; data is kept |
| Resume | Undoes the suspension |
| Offboard | Only for suspended tenants. Deletes all data, users and roles of the tenant permanently |

The key has 2–36 lower-case letters, digits or hyphens; users enter it at sign-in. The provider tenant can be neither suspended nor deleted.

Every object is stored under its tenant, so two tenants can use the same project numbers.

## Users and roles

Tenant administrators use *Users* and *Roles* in the user menu.

- **Users**: create with roles and an initial password, reset passwords, unlock, deactivate. Five failed sign-ins lock an account for 15 minutes.
- **Roles**: built-in roles are read-only. Custom roles are sets of scopes and can be deleted once no user holds them.
- At least one active administrator must remain, and administrators cannot lock themselves out.
- The **audit log** shows sign-ins and all identity changes since the last start; they are also written to the service log.

Give people who only confirm work and report milestones the role *TeamMember*. They read all projects of the tenant, but change only the work, dates and description of activities and the result of milestones.

Notifications of a project go to the user entered as *Project Manager*. Without a matching user they go to everyone with the Edit scope.

## Overdue check and retention

When the service starts, and then every `PS_HOUSEKEEPING_MINUTES`, it:

- marks projects, WBS elements, activities and milestones whose planned date has passed as overdue and notifies once per object. Objects of locked and closed projects are skipped;
- deletes notifications older than the retention of the tenant (default 90 days).

Project data is never deleted automatically.

## Deployment

### Container and Kubernetes

```bash
podman build -t uim-platform/ps .
kubectl -n uim-platform create secret generic ps-secrets \
  --from-literal=PS_JWT_SECRET="$(openssl rand -hex 32)" --from-literal=PS_ADMIN_PASSWORD='…'
kubectl apply -f k8s/
```

The deployment runs one replica with the file store on a persistent volume. To run more, switch to PostgreSQL or MongoDB and turn the cache off.

### SAP BTP

`mbt build && cf deploy mta_archives/uim-ps_1.0.0.mtar`

- Users sign in through XSUAA. Assign the role collections `PS_Viewer` to `PS_PlatformOperator` in the BTP cockpit. Local users, custom roles and password change are not available in this mode.
- The approuter forwards `/ui` with the token of the user. The Fiori app stays the start page.
- The tenant is the identity zone (`zid`) of the token. Set `PS_PROVIDER_TENANT` to the zone of the provider subaccount; otherwise the tenant administration stays locked.
- `xs-security.json` uses `tenant-mode: shared`. The callbacks of the SAP SaaS Provisioning service are **not implemented**, so subscriptions from other subaccounts need this integration first.
- Users of a zone that is not registered as tenant are accepted, and their data is isolated. Register the zone under *Tenants* to set a retention or to be able to suspend it.

## Monitoring, integration and backup

- `GET /api/v1/health` returns 503 if the store is not reachable; `GET /api/v1/metrics` (Admin) shows request figures and recent log entries.
- The service calls the integration gateway when a project exceeds its budget (`project-budget-exceeded`) and when a billing or payment milestone is reached (`billing-milestone-reached`). The supplied gateway only writes to the log; replace `LoggingIntegrationGateway` to connect finance or billing systems.
- Back up the store directory (one JSON file per collection), or the table or collections of the database.
