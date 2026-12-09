# Administration Guide – Materials Management

<!-- markdownlint-disable MD013 MD060 -->

This guide is for platform administrators who build, run and operate the MM service. Architecture, configuration reference and API are in the [README](../../README.md).

## Build, test and run

```bash
cd backend
dub build --compiler=ldc2                  # build/uim-mm-platform-service
dub test --compiler=ldc2                   # 23 unit and use-case test modules
MM_ADMIN_PASSWORD='…' MM_DEMO_PASSWORD='…' MM_JWT_SECRET="$(openssl rand -hex 32)" ./build/uim-mm-platform-service
BASE=http://localhost:8175 ADMIN_PW='…' DEMO_PW='…' tests/smoke.sh   # against a fresh start with demo data
```

`./build/uim-mm-platform-service --check-config` prints the effective configuration (secrets masked); `--hash-password` creates a PBKDF2 hash for seed files.

## Configuration essentials

| Setting | Recommendation in production |
|---------|------------------------------|
| `MM_JWT_SECRET` | always set (≥ 32 characters); otherwise tokens become invalid after a restart |
| `MM_ADMIN_PASSWORD` | set for the first start; change it afterwards in the user menu |
| `MM_DEMO_PASSWORD`, `MM_SEED_DEMO` | leave unset / `false` |
| `MM_STORAGE` | `file` (single node, with a volume), `postgres` or `mongodb` |
| `MM_STORAGE_CACHE` | `false` when several instances share a database |
| `MM_OVERDELIVERY_TOLERANCE` | agreed tolerance in percent (default 10) |
| `MM_REQUIRE_INFO_RECORD` | `true` if orders may only be placed under agreed conditions |

Precedence: defaults → `backend/config/default.json` (or `MM_CONFIG`) → environment → `VCAP_SERVICES`.

## Users and roles

- **Local mode**: open *Users and Roles* in the user menu (or `/api/v1/iam/users`). Create users with an initial password and roles, reset passwords, unlock locked accounts (5 failed sign-ins lock an account for 15 minutes) and review the audit log. The last administrator cannot be removed or demoted, and administrators cannot lock themselves out.
- **SAP BTP (XSUAA)**: assign the role collections `MM_Viewer`, `MM_WarehouseClerk`, `MM_Buyer`, `MM_PurchasingManager` and `MM_Administrator` in the BTP cockpit. Local sign-in, password change and user administration are switched off; profiles are read-only.

## Monitoring

- `GET /api/v1/health` – `200` with storage and auth mode, `503` if the store is unreachable (use it for liveness / readiness probes).
- `GET /api/v1/metrics` (Admin) – request counts, latencies and the recent log.
- Integration triggers (`erp-material-document`, `erp-material-document-reversal`, `vendor-order-transmission`) are logged by the default gateway; replace `LoggingIntegrationGateway` for a real ERP connection.

## Deployment

- **Container**: `docker build -t uim-platform/mm .`; mount a volume at `/app/backend/data/store` for the file store.
- **Kubernetes**: `k8s/configmap.yaml` (settings), Secret `mm-secrets` (JWT secret, admin password, database URLs), `k8s/deployment.yaml` (with PVC), `k8s/service.yaml`.
- **SAP BTP**: `mbt build && cf deploy mta_archives/uim-mm_1.0.0.mtar`; the approuter is the single entry point, XSUAA and the database are bound through `mta.yaml`.

## Backup

- `file` store: back up the store directory (one JSON file per collection; files are replaced atomically).
- `postgres`: back up the table `mm_documents`.
- `mongodb`: back up the `mm_*` collections.
