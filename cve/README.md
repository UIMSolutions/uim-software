# CVE Manager

Manages vulnerabilities (CVE), the assets they affect, and the findings to be fixed.
Backend: D / vibe.d in hexagonal architecture. Frontend: SAP Fiori 3 with OpenUI5.

## Start

```bash
cd backend
dub build
CVE_SEED_DEMODATA=true ./build/uim-cve-platform-service   # http://127.0.0.1:8180
```

The first start prints a random password for `admin`, once. It must be changed at the first sign-in.
Data is stored in `backend/data/store`. The browser loads OpenUI5 from `sdk.openui5.org`.

## Tests

```bash
cd backend
dub test                       # unit and use case tests
dub build && python3 tests/api_smoke.py   # REST API end to end, with a temporary store
```

## Functions

- **Vulnerabilities**: score and severity are calculated from the CVSS 3.0/3.1 vector.
- **Assets** with product, version, owner and criticality.
- **Findings**: a vulnerability on an asset. The due date is derived when it is left empty: critical 7 days,
  high 30, medium 90, otherwise 180; halved for highly critical assets; at most 7 days when the vulnerability is exploited.
- **User management**, own profile, audit log.

| Role | Read | Maintain | Accept risk / false positive | Users, audit log |
|---|---|---|---|---|
| Viewer | x | | | |
| Analyst | x | x | | |
| Manager | x | x | x | |
| Administrator | x | x | x | x |

## Languages

English, the national languages of all 32 NATO members, and Japanese - 30 in total:
bg cnr cs da de el en es et fi fr hr hu is it ja lb lt lv mk nl no pl pt ro sk sl sq sv tr.

There is one catalog per language, `frontend/i18n/i18n_<language>.properties`, used by the app and compiled into
the backend for its error messages. The backend follows `Accept-Language`. OpenUI5 has no texts of its own for
Icelandic, Luxembourgish and Albanian; texts inside its standard controls appear in English there.

To add a language: add the catalog, then the code in `backend/.../configuration/i18n.d`, `frontend/manifest.json`
(twice) and `frontend/model/texts.js`.

## Security

- Passwords: PBKDF2-HMAC-SHA256 with 600,000 rounds, at least 12 characters. Administrators never choose
  passwords for others; the generated one is shown once and must be replaced.
- Sign-in returns an access token (JWT, 10 minutes) that the app keeps in memory only. The refresh token is in an
  `HttpOnly`, `SameSite=Strict` cookie and changes with every use; reuse of an old one ends the session.
- Sign-out, deactivation and role changes take effect with the next request.
- Five failed sign-ins lock the account for 15 minutes. Requests and sign-ins are limited per client address.
- Permissions are checked in the use cases. Clients can set listed fields only. Updates need the current `version`.
- No CORS. Strict Content Security Policy. Errors never contain internal details.
- Security-relevant actions are appended to `audit.jsonl`.

**In production use HTTPS**: set `CVE_SERVER_TLSCERT` and `CVE_SERVER_TLSKEY`, or put a TLS proxy in front and set
`CVE_SERVER_TRUSTPROXY=true`. The proxy must set `X-Forwarded-Proto` and append to `X-Forwarded-For`; the service
must then be reachable through the proxy only.

## API

Base path `/api/v1`, described in `/api/v1/openapi.json`.

```bash
curl -s -H 'Content-Type: application/json' -d '{"username":"admin","password":"..."}' localhost:8180/api/v1/auth/login
curl -s -H "Authorization: Bearer $TOKEN" 'localhost:8180/api/v1/findings?status=active'
```

## Configuration

`backend/config/default.json`, overridden by `CVE_<SECTION>_<NAME>` (for example `CVE_SERVER_PORT`,
`CVE_AUTH_JWTSECRET`, `CVE_STORAGE_TYPE=memory`), overridden by `VCAP_SERVICES`.

With an XSUAA binding (`mta.yaml`, `approuter/`), SAP BTP signs users in and manages their roles; the built-in user
management is then switched off.

## Limits

- One instance: data is held in memory and written to JSON files. There is no database adapter yet; it would
  implement `IStorage` or `IRepository`.
- No tenants, and no import from NVD or other CVE sources.
