# Administration Guide – SIEM

<!-- markdownlint-disable MD013 MD060 -->

This guide is for platform operators and tenant administrators who build, run and operate the SIEM service. The architecture, the configuration reference and the API are described in the [README](../../README.md).

## Build, test and run

```bash
cd backend
dub build --compiler=ldc2                  # build/uim-siem-platform-service
dub test -c defaultTest --compiler=ldc2    # 28 unit and use-case test modules
SIEM_ADMIN_PASSWORD='…' SIEM_JWT_SECRET="$(openssl rand -hex 32)" SIEM_SEED_DEMO=false ./build/uim-siem-platform-service
BASE=http://localhost:8175 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # against a fresh start with demo data and SIEM_DEMO_TENANT=true
```

- `./build/uim-siem-platform-service --check-config` prints the effective configuration, with secrets masked.
- `--hash-password` creates a PBKDF2 hash for seed files.

The message bundles in `data/i18n/` are compiled into the binary, so rebuild after you change them.

## Configuration essentials

| Setting | Recommendation in production |
|---------|------------------------------|
| `SIEM_JWT_SECRET` | always set it (at least 32 characters); otherwise tokens become invalid after a restart and differ between replicas |
| `SIEM_ADMIN_PASSWORD` | set it for the first start, then change the password in the user menu. Without it, a generated password is written to the log once |
| `SIEM_DEMO_PASSWORD`, `SIEM_SEED_DEMO`, `SIEM_DEMO_TENANT` | leave the password unset, and set the other two to `false` |
| `SIEM_STORAGE` | `file` (single node, with a volume), `postgres` or `mongodb` |
| `SIEM_STORAGE_CACHE` | `false` when several instances share a database |
| `SIEM_ALERT_DEDUP_MINUTES` | how long repeated matches extend an open alert (default 60) |
| `SIEM_LOOKBACK_MINUTES` | event history for threshold rules and rule tests (default 1440) |
| `SIEM_NOTIFY_SEVERITY` | minimum alert severity that notifies all analysts (default `high`) |
| `SIEM_PROVIDER_TENANT` | key of the provider tenant (default `default`) |

Precedence: defaults → `backend/config/default.json` (or `SIEM_CONFIG`) → environment → `VCAP_SERVICES`.

## Tenants (platform operators)

The provider tenant is created at the first start, together with the bootstrap administrator. That administrator holds the roles *Administrator* and *PlatformOperator*.

- **Onboard**: in the app, open *Tenants → Onboard Tenant*, or call `POST /api/v1/platform/tenants` with `{id, name, contactEmail, maxUsers, retentionDays, adminUsername, adminPassword}`.
  - The key (`id`) uses lowercase letters, digits and `-`. Users enter it at sign-in.
  - The first administrator of the tenant is created together with the tenant.
- **Edit**: name, description, contact, user limit (`0` means unlimited) and retention of security events (1–3650 days).
- **Suspend / resume**: sign-in to a suspended tenant is refused, and existing tokens are rejected.
- **Offboard**: allowed only for a suspended tenant. It deletes every document of the tenant (events, alerts, incidents, rules, indicators, assets, users, roles, notifications) and returns the number of removed documents.
- The provider tenant cannot be suspended or offboarded.

Tenant data is isolated: every repository call is scoped to the tenant of the token. With XSUAA, the tenant is the `zid` claim. Tokens without `zid` belong to the provider tenant.

## Users and roles (tenant administrators)

- **Local mode**: open *Users and Roles* in the user menu, or use `/api/v1/iam/users` and `/api/v1/iam/roles`.
  - **Users**: create users with an initial password and roles, reset passwords, unlock accounts (5 failed sign-ins lock an account for 15 minutes) and deactivate users. The tenant's user limit applies.
  - **Roles**: the seven built-in roles are read only (changing one returns `409`). Custom roles combine the scopes Display, Edit, Respond, Engineer, Approve and Admin. `TenantAdmin` cannot be granted by a tenant. A custom role can be deleted only when no user holds it.
  - The last administrator cannot be removed or demoted (directly or through a role change), and administrators cannot lock themselves out.
  - The **audit log** (`/api/v1/iam/audit`) records sign-ins, failed attempts, and user, role and tenant changes.
- **Web UI** (`/ui`): administrators see an *Administration* group in the left sidebar:
  - **Users** (`/ui/admin/users`): create users, assign roles with checkboxes, reset passwords, unlock and deactivate accounts.
  - **Roles and authorizations** (`/ui/admin/roles`): a matrix of roles × scopes, plus forms for custom roles. Built-in roles open read only.
  - **Audit log** (`/ui/admin/audit`): a searchable view of sign-ins, IAM changes and file access.
- **SAP BTP (XSUAA)**: assign the role collections `SIEM_Viewer`, `SIEM_SecurityAnalyst`, `SIEM_IncidentResponder`, `SIEM_DetectionEngineer`, `SIEM_SocManager`, `SIEM_Administrator` and `SIEM_PlatformOperator` in the BTP cockpit. Local sign-in, password change and user administration are switched off, and profiles are read-only.

## File storage

- File metadata lives in the document store (collection `siem_files`). File content lives in a blob store under `files.path` (`<path>/<tenant>/<file id>`, written atomically). In `auto` mode the blob store is in memory when `storage.type=memory`, otherwise on the filesystem.
- Limits: `files.maxFileMb` (default 25) per upload and `files.tenantQuotaMb` (default 1024) per tenant. The server's maximum request size follows the upload limit.
- Offboarding a tenant also deletes its file contents.
- **Backup**: back up `files.path` together with the document store. The two belong together.
- With several instances, `files.path` must be shared storage (e.g. an NFS or CSI volume). Without it, use one instance.

## Monitoring

- `GET /api/v1/health` returns `200` with the storage and auth mode, or `503` if the store is unreachable. Use it for liveness and readiness probes.
- `GET /api/v1/metrics` (Admin) returns request counts, latencies and the recent log.
- Integration trigger `ticketing-major-incident`: fires when a critical incident is opened. The default `LoggingIntegrationGateway` only logs it; replace the gateway to connect a ticketing or SOAR system.

## Deployment

- **Container**: `docker build -t uim-platform/siem .` (or `podman build -f Containerfile .`). Mount a volume at `/app/backend/data/store` for the file store.
- **Kubernetes**:
  - `k8s/configmap.yaml` holds the settings.
  - Create the Secret `siem-secrets` with the JWT secret, admin password and database URLs.
  - Then apply `k8s/deployment.yaml` (with its PVC) and `k8s/service.yaml`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-siem_1.0.0.mtar`.
  - The approuter is the single entry point.
  - XSUAA (tenant mode `dedicated`, so tenants are managed inside the application) and the database are bound through `mta.yaml`.

## Upgrading: tenant keys

Objects are now stored per tenant (`tenant:id`), so two tenants can use the same id. The first start of this version moves existing objects once and logs how many. Make a backup and stop all old instances first; earlier versions cannot read the moved objects. With PostgreSQL allow about 0.15 seconds per object; an interrupted move continues at the next start.

## Backup

- `file` store: back up the store directory. It holds one JSON file per collection, and files are replaced atomically.
- `postgres`: back up the table `siem_documents` (columns `collection`, `tenant_id`, `id`, `json`).
- `mongodb`: back up the `siem_*` collections.
