# Administration Guide – BW (Business Warehouse)

<!-- markdownlint-disable MD013 MD060 -->

This guide is for platform operators and tenant administrators who build, run and operate the BW service. The architecture, the configuration reference and the API are described in the [README](../../README.md).

## Build, test and run

```bash
cd backend
dub build --compiler=ldc2                  # build/uim-bw-platform-service
dub test --compiler=ldc2                   # 33 unit and use-case test modules (build/bw-test-unittest)
BW_ADMIN_PASSWORD='…' BW_JWT_SECRET="$(openssl rand -hex 32)" BW_SEED_DEMO=false ./build/uim-bw-platform-service
BASE=http://localhost:8290 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # against a fresh start with demo data and BW_DEMO_TENANT=true
```

- `./build/uim-bw-platform-service --check-config` prints the effective configuration, with secrets masked.
- `--hash-password` creates a PBKDF2 hash for seed files.

The message bundles in `data/i18n/` are compiled into the binary, so rebuild after you change them.

## Configuration essentials

| Setting | Recommendation in production |
|---------|------------------------------|
| `BW_JWT_SECRET` | always set it (at least 32 characters); otherwise tokens become invalid after a restart and differ between replicas |
| `BW_ADMIN_PASSWORD` | set it for the first start, then change the password in the user menu. Without it, a generated password is written to the log once |
| `BW_DEMO_PASSWORD`, `BW_SEED_DEMO`, `BW_DEMO_TENANT` | leave the password unset, and set the other two to `false` |
| `BW_STORAGE` | `file` (single node, with a volume), `postgres` or `mongodb` |
| `BW_STORAGE_CACHE` | `false` when several instances share a database |
| `BW_QUERY_RUNTIME_URL` | URL of the remote analytic engine that executes queries (POST with query, provider, rows, columns, variables; answer `{columns, rows}`); empty = built-in simulated engine |
| `BW_QUERY_RUNTIME_BEARER_TOKEN`, `BW_QUERY_RUNTIME_TIMEOUT_SECONDS` | bearer token for the engine (put it into the Secret), timeout (default 15 s) |
| `BW_SCHEDULER_SECONDS` | how often due process chains are started and run logs / notifications are purged (default 60, minimum 10). Run several instances only with one scheduler-owning instance, otherwise a due chain can start twice |
| `BW_PROVIDER_TENANT` | key of the provider tenant (default `default`) |

Precedence: defaults → `backend/config/default.json` (or `BW_CONFIG`) → environment → `VCAP_SERVICES`.

## Tenants (platform operators)

The provider tenant is created at the first start, together with the bootstrap administrator. That administrator holds the roles *Administrator* and *PlatformOperator*.

- **Onboard**: in the app, open *Tenants → Onboard Tenant*, or call `POST /api/v1/platform/tenants` with `{id, name, contactEmail, maxUsers, retentionDays, adminUsername, adminPassword}`.
  - The key (`id`) uses lowercase letters, digits and `-`. Users enter it at sign-in.
  - The first administrator of the tenant is created together with the tenant.
- **Edit**: name, description, contact, user limit (`0` means unlimited) and retention of run logs (1–3650 days).
- **Suspend / resume**: sign-in to a suspended tenant is refused, and existing tokens are rejected.
- **Offboard**: allowed only for a suspended tenant. It deletes every document of the tenant (models, data flows, process chains, run logs, queries, planning objects, users, roles, notifications) and returns the number of removed documents.
- The provider tenant cannot be suspended or offboarded.

Tenant data is isolated: every repository call is scoped to the tenant of the token. With XSUAA, the tenant is the `zid` claim. Tokens without `zid` belong to the provider tenant.

## Users and roles (tenant administrators)

- **Local mode**: open *Users and Roles* in the user menu, or use `/api/v1/iam/users` and `/api/v1/iam/roles`.
  - **Users**: create users with an initial password and roles, reset passwords, unlock accounts (5 failed sign-ins lock an account for 15 minutes) and deactivate users. The tenant's user limit applies.
  - **Roles**: the eight built-in roles are read only (changing one returns `409`). Custom roles combine the scopes Display, Edit, Integrate, Analyze, Plan, Approve and Admin. `TenantAdmin` cannot be granted by a tenant. A custom role can be deleted only when no user holds it.
  - The last administrator cannot be removed or demoted (directly or through a role change), and administrators cannot lock themselves out.
  - The **audit log** (`/api/v1/iam/audit`) records sign-ins, failed attempts, and user, role and tenant changes.
- **Web UI** (`/ui`): administrators see an *Administration* group in the left sidebar:
  - **Users** (`/ui/admin/users`): create users, assign roles with checkboxes, reset passwords, unlock and deactivate accounts.
  - **Roles and authorizations** (`/ui/admin/roles`): a matrix of roles × scopes, plus forms for custom roles. Built-in roles open read only. `/ui/admin/roles/new?from=<role>` copies any role into a new custom role (`TenantAdmin` is dropped). The user form previews the effective scopes of the selected roles.
  - **Audit log** (`/ui/admin/audit`): a searchable view of sign-ins, IAM changes and file access.
- **SAP BTP (XSUAA)**: assign the role collections `BW_Viewer`, `BW_Analyst`, `BW_Modeler`, `BW_DataEngineer`, `BW_Planner`, `BW_Architect`, `BW_Administrator` and `BW_PlatformOperator` in the BTP cockpit. Local sign-in, password change and user administration are switched off, and profiles are read-only.

## File storage

- File metadata lives in the document store (collection `bw_files`). File content lives in a blob store under `files.path` (`<path>/<tenant>/<file id>`, written atomically). In `auto` mode the blob store is in memory when `storage.type=memory`, otherwise on the filesystem.
- Limits: `files.maxFileMb` (default 25) per upload and `files.tenantQuotaMb` (default 1024) per tenant. The server's maximum request size follows the upload limit.
- Offboarding a tenant also deletes its file contents.
- **Backup**: back up `files.path` together with the document store. The two belong together.
- With several instances, `files.path` must be shared storage (e.g. an NFS or CSI volume). Without it, use one instance.

## Monitoring

- `GET /api/v1/health` returns `200` with the storage and auth mode, or `503` if the store is unreachable. Use it for liveness and readiness probes.
- `GET /api/v1/metrics` (Admin) returns request counts, latencies and the recent log.
- `GET /api/v1/health` also reports the analytic engine (`queryRuntime`: `simulated` or `remote`).
- Integration trigger `chain-failure-ticket`: fires when a process chain fails. The default `LoggingIntegrationGateway` only logs it; replace the gateway to connect a ticketing or alerting system.

## Deployment

- **Container**: `docker build -t uim-platform/bw .` (or `podman build -f Containerfile .`). Mount a volume at `/app/backend/data/store` for the file store.
- **Kubernetes**:
  - `k8s/configmap.yaml` holds the settings.
  - Create the Secret `bw-secrets` with the JWT secret, admin password and database URLs.
  - Then apply `k8s/deployment.yaml` (with its PVC) and `k8s/service.yaml`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-bw_1.0.0.mtar`.
  - The approuter is the single entry point.
  - XSUAA (tenant mode `dedicated`, so tenants are managed inside the application) and the database are bound through `mta.yaml`.

## Upgrading from BW 1.x

Version 2 replaces the data model of the earlier BW service (generic BW objects in an in-memory or MongoDB repository) with typed, tenant-scoped collections (`tenant:id` keys). Existing 1.x stores are **not migrated**: start version 2 with an empty store, or export the old objects and load them through the REST API (see `examples/seed-data.sh` for the order: dependencies first, then activation).

## Backup

- `file` store: back up the store directory. It holds one JSON file per collection, and files are replaced atomically.
- `postgres`: back up the table `bw_documents` (columns `collection`, `tenant_id`, `id`, `json`).
- `mongodb`: back up the `bw_*` collections.
