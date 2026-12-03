# NAF v4 Architecture Views - Asset Performance Management

NATO Architecture Framework v4 views for UIM Asset Performance Management (APM), version 2.
Grid references follow NAF v4: C = Concepts, S = Service specifications, L = Logical, P = Physical, A = Architecture meta-data.

## A1 - Meta-Data Definitions

| Item | Value |
| --- | --- |
| Architecture | UIM Asset Performance Management (APM) |
| Version | 2.0.0 |
| Scope | Asset data, reliability engineering (FMEA, RCM), risk/criticality assessment, condition monitoring, identity & access management |
| Viewpoint owner | UIM platform architecture |
| Related documents | [README.md](README.md), [uml.md](uml.md), `backend/docs/openapi.json` |
| Frameworks used | NAF v4, Clean / hexagonal architecture, SAP Fiori 3 design guidelines |

## C1 - Capability Taxonomy

```mermaid
graph TB
    APM[Asset Performance Management]
    APM --> ADM[Asset Data Management]
    APM --> REL[Reliability Engineering]
    APM --> RSK[Risk and Criticality Management]
    APM --> CON[Condition Monitoring]
    APM --> WRK[Maintenance Work Definition]
    APM --> INS[Performance Insight]
    APM --> IAM[Identity and Access Management]
    APM --> SUP[User Assistance]

    ADM --> ADM1[Register equipment]
    ADM --> ADM2[Maintain model templates / ISO 14224]
    ADM --> ADM3[Maintain location hierarchy]
    REL --> REL1[Define failure modes FMEA]
    REL --> REL2[Calculate RPN and risk class]
    REL --> REL3[Define RCM functions]
    RSK --> RSK1[Rate equipment criticality]
    RSK --> RSK2[Run risk, FMEA, RCM, checklist assessments]
    RSK --> RSK3[Schedule reviews]
    CON --> CON1[Record indicator values]
    CON --> CON2[Derive status from thresholds]
    WRK --> WRK1[Maintain instructions]
    WRK --> WRK2[Plan maintenance dates]
    INS --> INS1[KPI overview]
    INS --> INS2[Critical items and due dates]
    IAM --> IAM1[Authenticate - local JWT / XSUAA SSO]
    IAM --> IAM2[Authorize by role]
    IAM --> IAM3[Manage users and tenants]
    SUP --> SUP1[Context-sensitive help]
    SUP --> SUP2[English and German]
```

## C2 - Enterprise Vision

Maintenance organisations need to spend effort where failure hurts most. APM supports outcome-based asset operation by

1. **knowing the assets** - a consistent registry of equipment, classes and locations;
2. **understanding risk** - FMEA failure modes with a calculated risk priority number, criticality and assessments;
3. **watching condition** - indicators that turn critical automatically when thresholds are crossed;
4. **acting in time** - an overview of critical indicators, top risks, overdue maintenance and due reviews;
5. **operating securely** - role-based access, tenant separation and single sign-on on SAP BTP;
6. **being easy to use** - a Fiori 3 user experience with in-app help, in English and German.

## C3 - Capability Dependencies

```mermaid
graph LR
    IAM[Identity and Access Management] --> ADM[Asset Data Management]
    IAM --> REL[Reliability Engineering]
    IAM --> CON[Condition Monitoring]
    ADM --> REL
    ADM --> RSK[Risk and Criticality]
    ADM --> CON
    REL --> RSK
    ADM --> WRK[Maintenance Work Definition]
    REL --> WRK
    RSK --> INS[Performance Insight]
    CON --> INS
    WRK --> INS
```

## C4 - Standard Processes

```mermaid
graph LR
    P1[Set up models and locations] --> P2[Register equipment, rate criticality]
    P2 --> P3[Define failure modes, rate S / O / D]
    P3 --> P4[System derives RPN and risk class]
    P4 --> P5[Assess and approve]
    P2 --> P6[Record indicators with thresholds]
    P6 --> P7[System derives indicator status]
    P5 --> P8[Define instructions and maintenance dates]
    P7 --> P9[Overview: act on critical items]
    P8 --> P9
```

## C5 - Effects

| Capability | Effect | Measure (overview KPI) |
| --- | --- | --- |
| Risk and criticality | Maintenance focused on high-risk assets | number of high-risk failure modes, top RPN list |
| Condition monitoring | Failures detected before breakdown | critical / warning indicators |
| Maintenance work | No missed maintenance | overdue and upcoming maintenance (30 days) |
| Assessment | Current risk picture | open assessments, reviews due |
| IAM | Only authorised changes, traceability | audit fields `createdBy/At`, `modifiedBy/At`, domain events |

## C7 - Performance Parameters

| Parameter | Target / setting |
| --- | --- |
| API latency (memory / SQLite storage) | < 50 ms p95 for lists up to 1,000 objects |
| Page size | `$top` ≤ 1,000 |
| Request size | ≤ 1 MiB |
| Token lifetime | 60 min (configurable 1 - 1,440), sliding renewal 2 min before expiry |
| Logon lockout | 5 failures → 5 min |
| Availability | stateless service; scale out with PostgreSQL or MongoDB storage |

## S1 - Service Taxonomy

```mermaid
graph TB
    APM[APM Service API /api/v1]
    APM --> AUTH[Authentication Service]
    APM --> IAMS[Identity & Access Service]
    APM --> ENT[Asset Entity Services]
    APM --> OVS[Overview Service]
    APM --> SYS[System Services]

    AUTH --> A1[config · login · me · refresh · logout · password]
    IAMS --> I1[users CRUD · reset password · roles]
    ENT --> E1[equipment]
    ENT --> E2[models]
    ENT --> E3[locations]
    ENT --> E4[failure-modes]
    ENT --> E5[assessments]
    ENT --> E6[instructions]
    ENT --> E7[functions]
    ENT --> E8[indicators]
    OVS --> O1[overview · events · demo/seed]
    SYS --> S1[health · metrics · help · openapi.json]
```

## S2 - Service Interfaces

| Interface | Protocol | Format | Security |
| --- | --- | --- | --- |
| Fiori UI → backend | HTTPS REST | JSON | Bearer JWT (HS256, local) |
| Approuter → backend | HTTPS REST | JSON | Bearer JWT (RS256, XSUAA), `forwardAuthToken` |
| Browser → approuter | HTTPS | HTML / JSON | XSUAA OAuth2 session |
| Backend → PostgreSQL | libpq | SQL / JSONB | connection URL credentials |
| Backend → MongoDB | MongoDB wire protocol | BSON | connection URI credentials |
| Monitoring → backend | HTTP `GET /health` | JSON | none (no business data) |

## S3 - Service Interactions

```mermaid
sequenceDiagram
    participant UI as Fiori app
    participant AUTH as Authentication
    participant ENT as Entity service
    participant OVS as Overview
    UI->>AUTH: login → JWT
    UI->>OVS: overview (Bearer)
    OVS-->>UI: KPIs, critical items
    UI->>ENT: list / read / create / update / delete (Bearer)
    ENT-->>UI: data or OData-style error (localized)
    UI->>AUTH: refresh before expiry
```

## S4 - Service Functions

| Service | Function | Method | Path | Role |
| --- | --- | --- | --- | --- |
| Authentication | Auth mode | GET | /api/v1/auth/config | – |
| Authentication | Log on | POST | /api/v1/auth/login | – |
| Authentication | Current user | GET | /api/v1/auth/me | any |
| Authentication | Renew token | POST | /api/v1/auth/refresh | any (local) |
| Authentication | Log off | POST | /api/v1/auth/logout | any |
| Authentication | Change password | PUT | /api/v1/auth/password | any (local) |
| IAM | List / create users | GET, POST | /api/v1/iam/users | APM.Admin |
| IAM | Read / update / delete user | GET, PUT, DELETE | /api/v1/iam/users/:id | APM.Admin |
| IAM | Reset password | POST | /api/v1/iam/users/:id/password | APM.Admin |
| IAM | Roles | GET | /api/v1/iam/roles | any |
| Entities (×8) | List with search/filter/sort/paging | GET | /api/v1/asset-performance/{collection} | APM.Display |
| Entities (×8) | Read | GET | /api/v1/asset-performance/{collection}/:id | APM.Display |
| Entities (×8) | Create | POST | /api/v1/asset-performance/{collection} | APM.Edit |
| Entities (×8) | Update (merge) | PUT, PATCH | /api/v1/asset-performance/{collection}/:id | APM.Edit |
| Entities (×8) | Delete | DELETE | /api/v1/asset-performance/{collection}/:id | APM.Edit |
| Overview | KPIs | GET | /api/v1/asset-performance/overview | APM.Display |
| Overview | Recent events | GET | /api/v1/asset-performance/events | APM.Display |
| Overview | Demo data | POST | /api/v1/asset-performance/demo/seed | APM.Admin |
| System | Health | GET | /health, /api/v1/health | – |
| System | Metrics | GET | /api/v1/system/metrics | APM.Admin |
| System | API help (en/de) | GET | /api/v1/help | – |
| System | OpenAPI 3 | GET | /api/v1/openapi.json | – |

`{collection}` ∈ equipment, models, locations, failure-modes, assessments, instructions, functions, indicators.

## S8 - Service Policy

| Policy | Rule |
| --- | --- |
| Authentication | Bearer JWT required for all business endpoints; HS256 (local) and/or RS256 (XSUAA) per `APM_AUTH_MODE`; `alg: none` and unknown algorithms rejected; `exp`/`nbf` checked with 30 s leeway |
| Authorization | Role hierarchy APM.Admin ⊃ APM.Edit ⊃ APM.Display, enforced in every use case (`AccessPolicy`) |
| Revocation | Local users are re-validated on every request (inactive or deleted users lose access immediately) |
| Tenancy | Tenant taken from the token (`zid`); all reads and writes are tenant-scoped |
| Credentials | PBKDF2-HMAC-SHA256 with salt; minimum 8 characters, letters and digits; lockout after 5 failures |
| IAM safeguards | No self-deletion, no self-lockout, at least one active administrator per tenant |
| Data integrity | Server-managed fields (tenant, audit, RPN class, indicator status) cannot be set by clients; domain validation before persistence |
| Errors | OData-style `{error: {code, message, details[]}}`; message in English or German (`Accept-Language`, `sap-language`) |
| Transport | CSP, `X-Frame-Options: DENY`, `nosniff`, `Referrer-Policy: no-referrer`, `Cache-Control: no-store` on API responses, CORS allow-list |
| Secrets | `APM_JWT_SECRET`, admin password and DB credentials via environment, Kubernetes secret or `VCAP_SERVICES`; never logged (`--print-config` redacts) |

## L1 - Node Types

```mermaid
graph TB
    subgraph Logical["Logical nodes"]
        UIN[User interface node]
        GWN[Gateway / logon node]
        APN[Application node]
        IDN[Identity node]
        DTN[Data node]
    end
    subgraph Realisation
        UI5[Browser: OpenUI5 1.148 Fiori 3 app]
        ARN[SAP approuter - optional]
        BE[vibe.d service]
        XS[SAP XSUAA - optional]
        ST[memory / file / SQLite / PostgreSQL / MongoDB]
    end
    UIN --> UI5
    GWN --> ARN
    APN --> BE
    IDN --> XS
    IDN -. local IAM .-> BE
    DTN --> ST
```

## L2 - Logical Scenario

```mermaid
sequenceDiagram
    actor RE as Reliability engineer
    actor MM as Maintenance manager
    actor AD as Administrator
    participant APM as APM
    AD->>APM: Create users, assign roles
    RE->>APM: Log on (JWT)
    RE->>APM: Create model, locations, equipment
    RE->>APM: Define failure modes (S/O/D)
    APM-->>RE: RPN and risk class
    RE->>APM: Record indicators and thresholds
    APM-->>RE: Indicator status
    MM->>APM: Open overview
    APM-->>MM: Critical indicators, top risks, overdue maintenance
    MM->>APM: Approve assessment, plan maintenance
```

## L4 - Logical Activities

| Activity | Input | Processing | Output |
| --- | --- | --- | --- |
| Authenticate | user name, password | lockout check, PBKDF2 verify, issue JWT | token, user, permissions |
| Authorize request | bearer token | verify signature/expiry, re-validate user, map scopes | principal |
| Maintain entity | JSON body | read-only filter, tenant + audit fields, derive values, validate, persist, event | entity / validation errors |
| Derive risk | severity, occurrence, detection | RPN = S × O × D, classify | riskPriorityNumber, riskClass |
| Derive condition | value, thresholds | compare, inverted scale if critical < warning | indicator status |
| Build overview | tenant data | count, group, filter by due dates (30 days) | KPI document |
| Manage users | user data, password | validate, uniqueness, safeguards, hash | user (without hash) |

## L5 - Logical States

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> inProgress
    inProgress --> completed
    completed --> approved : approvedBy set
    completed --> rejected
    approved --> archived
    rejected --> draft
```

Indicator status: `unknown` (no numeric value) → `normal` / `warning` / `critical`, recalculated on every change.

## L7 - Logical Data Model

```mermaid
erDiagram
    TENANT ||--o{ USER : has
    TENANT ||--o{ EQUIPMENT : owns
    MODEL ||--o{ EQUIPMENT : classifies
    LOCATION ||--o{ EQUIPMENT : hosts
    LOCATION ||--o{ LOCATION : parent_of
    MODEL ||--o{ FAILURE_MODE : defines
    EQUIPMENT ||--o{ FAILURE_MODE : has
    EQUIPMENT ||--o{ ASSESSMENT : assessed_by
    EQUIPMENT ||--o{ INDICATOR : measured_by
    EQUIPMENT ||--o{ FUNCTION : performs
    MODEL ||--o{ INSTRUCTION : specifies
    EQUIPMENT ||--o{ INSTRUCTION : maintained_by
```

Physically every entity is a JSON document addressed by `(collection, tenant, id)`.

## L8 - Logical Constraints

| Constraint | Rule |
| --- | --- |
| Identifier | 1 - 64 characters `[A-Za-z0-9._-]`; generated as `<prefix>-<12 hex>` when omitted |
| Name | required, ≤ 255 characters (all business entities) |
| Equipment | serial number required; commissioning ≥ installation; next maintenance ≥ last maintenance |
| Failure mode | model or equipment required; occurrence and detection 0 - 10 |
| Assessment | score 0 - 100; status `approved` requires `approvedBy` |
| Indicator | equipment required; value and thresholds numeric if given |
| Dates | ISO 8601 (`YYYY-MM-DD`) |
| User | user name 3 - 64 characters, unique across tenants, language `en` or `de`, roles from the role catalogue |

## P1 - Resource Types

```mermaid
graph TB
    subgraph Compute
        BIN[uim-asset-performance-service binary - D / vibe.d]
        NODE[Node.js approuter]
        IMG[Container image Alpine 3.20]
    end
    subgraph Data
        PG[(PostgreSQL)]
        MG[(MongoDB)]
        SQ[(SQLite file)]
        FS[(JSON files)]
    end
    subgraph Platform
        K8S[Kubernetes]
        CF[SAP BTP Cloud Foundry]
        XS[XSUAA service]
    end
    IMG --> BIN
    K8S --> IMG
    CF --> BIN
    CF --> NODE
    NODE --> XS
    BIN --> PG & MG & SQ & FS
```

## P2 - Resource Structure

```mermaid
graph TB
    subgraph K8s["Kubernetes namespace uim-platform"]
        CM[ConfigMap asset-performance-config]
        SEC[Secret asset-performance-secrets]
        DEP[Deployment asset-performance]
        HPA[HPA 1 - 4 replicas]
        SVC[Service ClusterIP :8105]
        subgraph Pod
            C[container: backend + frontend<br/>non-root, read-only root FS]
            VOL[(emptyDir /app/backend/data)]
        end
        CM -.-> Pod
        SEC -.-> Pod
        DEP --> Pod
        HPA --> DEP
        SVC --> Pod
        C --> VOL
    end
    subgraph BTP["SAP BTP space (mta.yaml)"]
        AR[uim-apm-approuter]
        BE[uim-apm-backend<br/>binary_buildpack]
        XSU[(uim-apm-xsuaa)]
        DB[(uim-apm-db postgresql-db)]
        AR -- destination apm-backend --> BE
        AR --> XSU
        BE --> XSU
        BE --> DB
    end
    Pod --> MDB[(MongoDB / PostgreSQL service)]
```

## P3 - Resource Connectivity

| From | To | Port / protocol |
| --- | --- | --- |
| Browser | Service / approuter | 443 HTTPS (8105 HTTP in development) |
| Approuter | Backend | HTTPS route, destination `apm-backend` |
| Backend | PostgreSQL | 5432 (libpq) |
| Backend | MongoDB | 27017 |
| Kubelet | Backend | 8105 `GET /health` (liveness, readiness, startup) |

## P4 - Resource Constraints

| Resource | Constraint |
| --- | --- |
| Pod | requests 64 Mi / 0.1 CPU, limits 256 Mi / 0.5 CPU; runs as UID 10001 |
| Replicas > 1 | require shared storage (PostgreSQL or MongoDB) and an identical `APM_JWT_SECRET` |
| `file` / `sqlite` storage | single instance with a persistent volume |
| Cloud Foundry | backend binary built for the cflinuxfs4 stack (glibc) |
| Browser | evergreen browsers supported by OpenUI5 1.148; CSP allows `sdk.openui5.org` |

## P5 - Resource Configuration

| Setting | Source |
| --- | --- |
| Defaults | `backend/config/default.json` (embedded at build time) |
| Runtime overrides | `APM_CONFIG` file, environment variables (`APM_*`) |
| Kubernetes | `k8s/configmap.yaml`, secret per `k8s/secret.example.yaml` |
| SAP BTP | `mta.yaml` properties, `VCAP_SERVICES` (xsuaa, postgresql, mongodb) |
| Frontend | `manifest.json`, language and theme in browser `localStorage` |

## P6 - Resource Lifecycle

| Phase | Activity |
| --- | --- |
| Build | `dub build -b release` (backend), optional `ui5 build` (frontend), `docker build`, `mbt build` |
| Test | `dub test` (incl. storage contract against MongoDB/PostgreSQL when configured), QUnit + OPA5 |
| Deploy | `kubectl apply -k k8s/` or `cf deploy` |
| Start-up | load configuration → connect storage and create schema → bootstrap admin → optional demo data |
| Operate | `/health`, `/api/v1/system/metrics`, structured access and event logs |
| Retire | export documents from the chosen storage (JSON per document) |
