# Administration Guide – Enterprise Asset Management

<!-- markdownlint-disable MD013 MD060 -->

This guide is for administrators who build, run and operate the EAM service and for platform administrators who manage its tenants. Architecture, configuration reference and API are in the [README](../../README.md).

## Build, test and run

```bash
cd backend
dub build --compiler=ldc2                                  # build/uim-eam-platform-service
dub test --compiler=ldc2 --config=defaultTest              # 29 unit and use-case test modules
EAM_ADMIN_PASSWORD='…' EAM_DEMO_PASSWORD='…' EAM_JWT_SECRET="$(openssl rand -hex 32)" ./build/uim-eam-platform-service
BASE=http://localhost:8120 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # against a fresh start with demo data
```

`./build/uim-eam-platform-service --check-config` prints the effective configuration, including the tenancy and maintenance settings, with secrets masked. `--hash-password` creates a PBKDF2 hash for seed files.

## Configuration essentials

| Setting | Recommendation in production |
|---------|------------------------------|
| `EAM_JWT_SECRET` | Always set (≥ 32 characters); otherwise tokens become invalid after a restart |
| `EAM_HTTPS` | `true` when users reach the service through HTTPS (HSTS, `Secure` cookies) |
| `EAM_TRUST_PROXY` | `true` behind a reverse proxy or ingress that sets `X-Forwarded-For`. Without it all users share one address, and 30 failed sign-ins in 15 minutes block sign-in for everyone |
| `EAM_ADMIN_PASSWORD` | Set for the first start; change it afterwards in the user menu |
| `EAM_DEMO_PASSWORD`, `EAM_SEED_DEMO` | Leave unset / `false` |
| `EAM_STORAGE` | `file` (single node, with a volume), `postgres` or `mongodb` |
| `EAM_STORAGE_CACHE` | `false` when several instances share a database |
| `EAM_PROVIDER_TENANT`, `EAM_PROVIDER_NAME` | Key and name of the provider tenant; on SAP BTP the key defaults to the provider subaccount's zone id |
| `EAM_EQUIPMENT_DOWN_DURING_REPAIR` | `true` if availability figures should reflect repairs |
| `EAM_COMPLETE_NOTIFICATION_WITH_ORDER` | `true` unless notifications are closed separately by the reporter |
| `EAM_REQUIRE_WORK_CENTER_ON_RELEASE` | `true` so that every released order has a responsible work center |
| `EAM_WARRANTY_WARNING_DAYS` | How far ahead expiring warranties are reported (default 60) |

Precedence: defaults → `backend/config/default.json` (or `EAM_CONFIG`) → environment → `VCAP_SERVICES`.

## Tenants (platform administrators)

The bootstrap administrator `admin` is a **Platform Administrator** of the provider tenant. Open *Tenants* in the user menu (or use `/api/v1/platform/tenants`):

- **Onboard** a tenant: enter a key (2–36 lower-case letters, digits or hyphens; it cannot be changed), a name, an optional subdomain and contact, and the first administrator's user name and password. Give the key to that administrator: users sign in with it when their user name also exists in another tenant.
- **Suspend** a tenant to block its users immediately. This covers sign-in, token refresh and every API call. The provider tenant cannot be suspended.
- **Reactivate** a suspended tenant.
- **Offboard** a suspended tenant. This deletes all of its technical objects, notifications, orders, plans and users, then the tenant itself. It cannot be undone; back up first if you need the data.

Guards:

- The Platform Administrator role exists only in the provider tenant.
- Only platform administrators can grant that role or change, reset or delete platform accounts. A provider-tenant Administrator without the Platform scope cannot.

On **SAP BTP** tenants come from the SaaS registry. When a consumer subaccount subscribes, `PUT /callback/v1.0/tenants/{zoneId}` registers the tenant with source *Subscription* and returns the tenant URL `https://<subdomain>-<approuter host>`. Unsubscribing calls `DELETE` and purges the tenant's data. Map the tenant route to the approuter after each subscription (`cf map-route eam-approuter <domain> --hostname <subdomain>-<approuter host>`).

## Users and roles (tenant administrators)

- **Local mode:** open *Users and Roles* in the user menu, *Users* in the web UI (`/ui/admin/users`) or use `/api/v1/iam/users`. You can:
  - create users with an initial password and roles; user names are unique within the tenant
  - reset passwords (ends all sessions of the user)
  - change roles or deactivate users; this takes effect with their next request
  - unlock accounts; 5 failed sign-ins lock an account for 15 minutes
  - review the tenant's audit log

  The last administrator cannot be removed or demoted, and administrators cannot lock themselves out.
- **SAP BTP (XSUAA):** assign these role collections in each subaccount's BTP cockpit:
  - `EAM_Viewer`
  - `EAM_Technician`
  - `EAM_MaintenancePlanner`
  - `EAM_MaintenanceSupervisor`
  - `EAM_Administrator`

  The `PlatformAdministrator` role template is assigned only in the provider subaccount. Local sign-in, password change and user administration are switched off; profiles are read-only.

| Role | May |
|------|-----|
| Viewer | Display everything |
| Technician, Maintenance Planner | Additionally maintain technical objects, spare parts and plans, report malfunctions, create, start and complete orders, schedule plans |
| Maintenance Supervisor | Additionally release and close orders, decommission equipment and locations, complete plans |
| Administrator | Additionally manage users and view the audit log and metrics |
| Platform Administrator | Additionally manage tenants (provider tenant only) |

## Monitoring

- `GET /api/v1/health`: `200` with storage and auth mode, or `503` if the store is unreachable. Use it for liveness and readiness probes.
- `GET /api/v1/metrics` (Admin): request counts, latencies and the recent log.
- The default gateway logs the integration triggers `erp-order-release`, `erp-order-confirmation` and `breakdown-alert`. For a real ERP or alerting connection, replace `LoggingIntegrationGateway`.

## Deployment

- **Container:** `docker build -t uim-platform/eam .`. Mount a volume at `/app/backend/data/store` for the file store.
- **Kubernetes:**
  - `k8s/configmap.yaml` holds the settings, including tenancy and maintenance policy.
  - Secret `eam-secrets` holds the JWT secret, admin password and database URLs.
  - `k8s/deployment.yaml` defines the deployment with its PVC; `k8s/service.yaml` the service.
- **SAP BTP:** run `mbt build && cf deploy mta_archives/uim-eam_1.0.0.mtar`.
  - The approuter is the single entry point.
  - XSUAA (shared mode), the SaaS registry and the database are bound through `mta.yaml`.

## Backup

- `file` store: back up the store directory (one JSON file per collection, including `eam_tenants`).
- `postgres`: back up the table `eam_documents`.
- `mongodb`: back up the `eam_*` collections.

Every document carries its `tenantId`, so you can restore or export a single tenant by filtering on it.
