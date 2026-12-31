# ETD - Enterprise Threat Detection

Security monitoring and incident response, inspired by SAP Enterprise Threat Detection, Cloud Edition.

| Part | Technology |
|---|---|
| `backend/` | D, vibe.d 0.10.7, uim-framework; REST API and static file server |
| `frontend/` | SAP Fiori 3 with OpenUI5 1.120, loaded from `sdk.openui5.org` |
| `approuter/` | XSUAA sign-in and routing on SAP BTP |
| `mta.yaml` | Deployment of all three parts |

More: [UML diagrams](uml.md), [NAFv4 description](nafv4.md).

## Run locally

Needs a D compiler, dub and OpenSSL 3. Run from `backend/`, because the paths in the configuration are relative to it:

```bash
cd backend
ETD_ADMIN_PASSWORD='choose-Your-0wn' dub run
```

Open <http://localhost:8168> and sign in as `admin`.

- Without `ETD_ADMIN_PASSWORD` the service generates a password, writes it to the log once, and requires a new one at the first sign-in.
- With `ETD_DEMO_PASSWORD` it also creates the users `analyst`, `lead` and `viewer`. Do not set it in production.
- The default storage is `memory`: all data is lost at restart. Set `ETD_STORAGE` to keep it.

`./build/uim-etd-platform-service --help` lists the administrative commands, for example `--check-config`.

The frontend also runs without a backend: `npm run start:mock` in `frontend/`.

## Users, roles and sign-in

| Role | Display | Edit | Approve | Admin |
|---|---|---|---|---|
| Viewer | x | | | |
| Analyst | x | x | | |
| SecurityLead | x | x | x | |
| Administrator | x | x | x | x |

*Approve* covers activating detection rules and closing high or critical incidents. *Admin* covers users, the audit log and metrics.

Administrators manage users under **Users and Roles**. In local mode (`auth.mode=local`):

- New users, and users whose password an administrator reset, must choose a new password before they can do anything else. API clients can switch this off with `"mustChangePassword": false`.
- Passwords need at least 10 characters with upper case, lower case and digits, and must not contain the user name.
- Five failed sign-ins lock the account for 15 minutes.
- Role changes apply at once, also to sessions that are already open.
- Changing a password, deactivating a user or **End all sessions** invalidates the tokens issued before.

With XSUAA (`auth.mode=xsuaa`, chosen automatically when the service is bound) users and passwords live in the identity provider, and roles come from the token.

## API

Base path `/api/v1`. The running service describes itself at `/api/v1/openapi.json`.

| Endpoint | Purpose |
|---|---|
| `POST /auth/login` | Sign in, returns the bearer token |
| `POST /auth/refresh`, `POST /auth/logout` | Replace or end the current token |
| `GET /auth/me`, `PATCH /auth/me` | Own profile; change the language |
| `POST /auth/password` | Change the own password, returns a new token |
| `/iam/users`, `/iam/users/:id` | Manage users (Admin) |
| `POST /iam/users/:id/revoke-sessions` | End all sessions of a user (Admin) |
| `GET /iam/roles`, `GET /iam/audit` | Roles, audit log (Admin) |
| `/etd/incidents`, `/etd/alerts`, `/etd/detection-rules`, `/etd/threat-indicators`, `/etd/security-events`, `/etd/log-sources` | `GET`, `POST`; with `/:id` also `PUT`, `PATCH`, `DELETE` |
| `GET /etd/incidents/:id/assessment` | Can the incident be closed, and what is missing |
| `POST /etd/alerts/:id/escalate` | Turn an alert into an incident |
| `POST /etd/threat-indicators/:id/sync` | Update an indicator from threat intelligence (stub) |
| `GET /etd/overview`, `GET /etd/$metadata` | Key figures, OData metadata |
| `GET /health`, `GET /metrics` | Health (public), metrics (Admin) |

```bash
API=http://localhost:8168/api/v1
TOKEN=$(curl -s $API/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"choose-Your-0wn"}' | python3 -c 'import json,sys; print(json.load(sys.stdin)["access_token"])')
curl -s $API/etd/incidents -H "Authorization: Bearer $TOKEN" -H 'Accept-Language: ja'
```

### Protection

- Every endpoint needs a token except sign-in, `/auth/config`, `/health`, `/openapi.json` and `/etd/$metadata`.
- Request bodies must be `application/json`; anything else gets 415.
- Rate limits per client address: 600 requests and 20 sign-ins per minute. Beyond that the answer is 429 with `Retry-After`. IPv6 clients are counted per /64 network.
- Passwords are stored as PBKDF2-HMAC-SHA256 with 600,000 iterations. Hashes with fewer iterations are renewed at the next sign-in.
- Responses carry a content security policy and the usual hardening headers, plus HSTS when TLS is on.
- Sign-ins, refused requests and user administration are written to the audit log.

### Before production

- Turn on TLS (`ETD_TLS_CERT`, `ETD_TLS_KEY`) or run behind a TLS proxy.
- Set `ETD_TRUST_PROXY=true` only behind a proxy that sets `X-Forwarded-For`. Otherwise clients could forge their address and avoid the rate limits.
- Set `ETD_JWT_SECRET`. Without it a secret is generated at every start, which ends all sessions, and several instances would not accept each other's tokens.
- The audit log, the list of signed-out tokens and the rate limit counters are held in memory per process. They are lost at restart and not shared between instances. Collect the service log if you need a lasting audit trail.

## Configuration

Later sources win: `backend/config/default.json`, then environment variables, then `VCAP_SERVICES`.

| Variable | Meaning | Default |
|---|---|---|
| `ETD_CONFIG` | Configuration file | `config/default.json` |
| `ETD_HOST`, `ETD_PORT` | Listen address | `0.0.0.0`, `8168` |
| `ETD_FRONTEND_PATH` | Folder of the UI5 app | `../frontend` |
| `ETD_CORS_ORIGINS` | Allowed origins | `http://localhost:8080` |
| `ETD_TLS_CERT`, `ETD_TLS_KEY` | PEM files; both set turns TLS on | off |
| `ETD_TRUST_PROXY` | Take the client address from the proxy | `false`, on Cloud Foundry `true` |
| `ETD_REQUESTS_PER_MINUTE`, `ETD_LOGINS_PER_MINUTE` | Rate limits | `600`, `20` |
| `ETD_STORAGE` | `memory`, `file`, `postgres` or `mongodb` | `memory` |
| `ETD_STORAGE_PATH`, `ETD_POSTGRES_URL`, `ETD_MONGO_URL`, `ETD_MONGO_DB`, `ETD_STORAGE_CACHE` | Storage details | see `default.json` |
| `ETD_AUTH_MODE` | `local` or `xsuaa` | `local` |
| `ETD_JWT_SECRET`, `ETD_JWT_ISSUER`, `ETD_TOKEN_TTL_MINUTES` | Local tokens | generated, `uim-etd`, `60` |
| `ETD_PASSWORD_ITERATIONS` | PBKDF2 iterations | `600000` |
| `ETD_ADMIN_USER`, `ETD_ADMIN_PASSWORD` | First administrator | `admin`, generated |
| `ETD_DEMO_PASSWORD` | Creates the demo users | none |
| `ETD_SEED_DEMO` | Loads demo data into empty storage | `true` |
| `ETD_LOG_LEVEL` | Log level | `info` |

## Languages

The user interface and the API messages come in 30 languages: the national official languages of the NATO members, and Japanese.

`bg` `cnr` `cs` `da` `de` `el` `en` `es` `et` `fi` `fr` `hr` `hu` `is` `it` `ja` `lb` `lt` `lv` `mk` `nb` `nl` `pl` `pt` `ro` `sk` `sl` `sq` `sv` `tr`

The user picks the language on the sign-in page or under *Settings*; otherwise the browser decides. The API follows `Accept-Language`.

Known gaps:

- The translations other than English and German are machine-made and not yet reviewed by native speakers.
- The long help articles exist in English and German only. Other languages show the English text with a note.
- OpenUI5 has no Albanian, Icelandic or Luxembourgish texts for its own controls; these appear in English.
- Norwegian is Bokmål; Nynorsk (`nn`) is mapped to it.

To add a language, extend `backend/source/uim/platform/etd/domain/types/languages.d`, `frontend/init.js` and `supportedLocales` in `frontend/manifest.json`, and add `backend/data/i18n/messages_<lang>.properties` and `frontend/i18n/i18n_<lang>.properties`. OpenUI5 expects some other codes: the Norwegian file is `i18n_no.properties`.

## Tests

```bash
cd backend
dub test --config=defaultTest      # unit and use-case tests (plain `dub test` skips the use-case tests)
dub build                          # build the service again: the test configuration shares its target name

ETD_ADMIN_PASSWORD=Admin12345x ETD_DEMO_PASSWORD=Demo12345xy ./build/uim-etd-platform-service &
ADMIN_PW=Admin12345x DEMO_PW=Demo12345xy tests/smoke.sh

cd ../frontend && npm run test:i18n   # completeness of all language files
```

The smoke test ends by exhausting the sign-in limit; wait a minute before running it again.

## Deployment

`mbt build`, then `cf deploy` with the generated archive. XSUAA and PostgreSQL are taken from the service bindings.
