# SIEM Service — UML Diagrams

<!-- markdownlint-disable MD013 MD060 -->

The diagrams use Mermaid. Source root: `backend/source/uim/platform/siem/`.

## 1. Component diagram

```mermaid
flowchart LR
  subgraph Client
    FI[Fiori app<br/>OpenUI5 / sap_horizon]
    WEB[Web UI<br/>Diet + tabler.io]
    API[API clients<br/>agents, SOAR, scripts]
  end
  AR[Approuter<br/>XSUAA] --> HTTP
  FI --> AR
  FI -. local .-> HTTP
  WEB --> SSR
  API --> HTTP
  subgraph Backend[SIEM service]
    HTTP[presentation.http<br/>controllers · pipeline · OpenAPI]
    SSR[presentation.web]
    CLI[presentation.cli]
    APP[application.usecases]
    DOM[domain]
    PORTS[ports]
    INF[infrastructure<br/>container · config · security · logging]
    PER[persistence<br/>repositories · storages]
  end
  HTTP --> APP
  SSR --> APP
  CLI --> INF
  APP --> DOM
  APP --> PORTS
  PER -. implements .-> PORTS
  INF -. implements .-> PORTS
  PER --> DB[(memory · file ·<br/>PostgreSQL · MongoDB)]
```

## 2. Package structure

```text
uim.platform.siem
├── domain
│   ├── entities        SecurityEvent, Alert, Incident, CorrelationRule, ThreatIndicator, Asset,
│   │                   User, RoleDefinition, Tenant, Notification
│   ├── enumerations    Scope, Role, Severity, *Status, RuleType, GroupBy, IndicatorType, TlpLevel, …
│   ├── types           identifiers, annotations (@Required, @System, @LongText, …), Principal
│   ├── services        DetectionEngine (matching, risk score), StatusPolicy, validator, lifecycle stamps
│   └── exceptions      Validation, NotFound, Conflict, AccessDenied, Authentication
├── application
│   ├── usecases        ManageEntitiesUseCase!T, SecurityOperationsUseCase, AuthenticationUseCase,
│   │                   ManageUsersUseCase, ManageRolesUseCase, ManageTenantsUseCase,
│   │                   NotificationsUseCase, OverviewUseCase, GlobalSearchUseCase
│   ├── services        authorization, password policy, role resolver, tenancy, references
│   └── dtos            entity metadata, list query / page
├── ports
│   ├── usecases        IManageEntities!T, ListQuery, Page!T
│   ├── repositories    IRepository!T, IUserRepository, IRoleRepository, ITenantRepository, INotificationRepository
│   ├── storages        IDocumentStore
│   ├── messaging       DomainEvent, IEventPublisher
│   ├── services        ITokenService, IPasswordHasher, IAuditLog, IClock, IIdGenerator
│   └── gateways        IIntegrationGateway
├── infrastructure      configuration (AppConfig, VCAP), security (JWT HS256 / XSUAA RS256, PBKDF2),
│                       logging, monitoring, clients (LoggingIntegrationGateway), container (DI, subscriptions)
├── persistence
│   ├── repositories    DocumentRepository!T, Document{User,Role,Tenant,Notification}Repository
│   ├── storages        Memory-, File-, Postgres-, Mongo-, CachedDocumentStore
│   ├── mappers         toRecord / fromRecord
│   └── records         siem_documents (collection, tenant_id, id, json)
└── presentation
    ├── http            pipeline (auth → tenant → scope), controllers: auth, iam, tenants, entities, system; openapi
    ├── web             SSR pages (/ui): dashboard, lists, detail, help, login
    └── cli             --help, --version, --check-config, --hash-password
```

## 3. Domain class diagram

```mermaid
classDiagram
  direction LR
  class Tenant {
    +TenantId id
    +string name
    +long maxUsers
    +long retentionDays
    +TenantStatus status
  }
  class User {
    +UserId id
    +TenantId tenantId
    +string username
    +string[] roles
    +string language
    +long failedLogins
    +string lockedUntil
  }
  class RoleDefinition {
    +RoleId id
    +TenantId tenantId
    +string name
    +string[] scopes
  }
  class SecurityEvent {
    +timestamp
    +source / category / eventType / outcome
    +sourceIp / destinationIp / username / hostname
    +EventStatus status
    +assetId / alertId / correlationRuleId
  }
  class CorrelationRule {
    +string ruleCode
    +RuleType ruleType
    +matchCategory / matchField / matchOperator / matchValue
    +GroupBy groupBy
    +long threshold
    +long windowSeconds
    +Severity severity
    +RuleStatus status
    +mitreTactic / mitreTechnique
  }
  class Alert {
    +string alertNumber
    +Severity severity
    +long riskScore
    +long eventCount
    +AlertStatus status
    +assignedTo
    +firstSeenAt / lastSeenAt
    +resolution
  }
  class Incident {
    +string incidentNumber
    +Severity severity
    +IncidentCategory category
    +IncidentStatus status
    +leadAnalyst
    +slaDueAt / slaBreached
    +summary / lessonsLearned
  }
  class ThreatIndicator {
    +string value
    +IndicatorType indicatorType
    +TlpLevel tlp
    +Confidence confidence
    +IndicatorStatus status
    +long hitCount
  }
  class Asset {
    +string assetTag
    +hostname / ipAddress
    +AssetType assetType
    +AssetCriticality criticality
  }
  class Notification {
    +recipient / requiredScope
    +severity / category
    +messageKey / args
    +entitySet / entityId
    +readBy[] / dismissedBy[]
  }
  Tenant "1" o-- "*" User
  Tenant "1" o-- "*" RoleDefinition
  User "*" --> "*" RoleDefinition : roles (built-in or custom)
  SecurityEvent "*" --> "0..1" Asset
  SecurityEvent "*" --> "0..1" Alert
  CorrelationRule "1" --> "*" Alert : raises
  ThreatIndicator "0..1" <-- "*" Alert : indicatorId
  Alert "*" --> "0..1" Asset
  Alert "*" --> "0..1" Incident : escalated to
  Notification "*" ..> Alert : opens
  Notification "*" ..> Incident : opens
```

Every business entity, notification, user and role carries a `tenantId`. Repositories are always called with a tenant, so cross-tenant access is impossible by construction.

## 4. Hexagonal architecture

```mermaid
flowchart TB
  subgraph Driving[Driving adapters]
    C1[AuthController]
    C2[IamController]
    C3[TenantsController]
    C4[EntitiesController]
    C5[SystemController<br/>ingest · escalate · notifications · search]
    W[WebController<br/>FilePages · AdminPages]
    C6[FileController]
  end
  subgraph Core[Application + domain]
    U1[AuthenticationUseCase]
    U2[ManageUsersUseCase / ManageRolesUseCase]
    U3[ManageTenantsUseCase]
    U4[ManageEntitiesUseCase!T]
    U5[SecurityOperationsUseCase<br/>DetectionEngine]
    U6[NotificationsUseCase · OverviewUseCase · GlobalSearchUseCase]
    U7[ManageFilesUseCase]
  end
  subgraph Driven[Driven adapters]
    R[Document*Repository] --> S[IDocumentStore impls]
    B[IBlobStore<br/>MemoryBlobStore · FileSystemBlobStore]
    T[JwtTokenService · PBKDF2 hasher]
    E[InProcessEventBus]
    G[LoggingIntegrationGateway]
  end
  C1 --> U1
  C2 --> U2
  C3 --> U3
  C4 --> U4
  C5 --> U5
  C5 --> U6
  W --> U4
  W --> U6
  W --> U2
  W --> U7
  C6 --> U7
  U7 --> R
  U7 --> B
  U3 -. offboarding purge .-> U7
  U1 --> T
  Core --> R
  U4 --> E
  E --> U5
  E --> U6
  U5 --> G
```

## 5. Sequence: login with tenant

```mermaid
sequenceDiagram
  actor U as User
  participant FE as Fiori app (session.js)
  participant AC as AuthController
  participant AU as AuthenticationUseCase
  participant TR as TenantRepository
  participant UR as UserRepository
  participant TS as JwtTokenService
  U->>FE: tenant, username, password
  FE->>AC: POST /api/v1/auth/login
  AC->>AU: login(tenant, username, password)
  AU->>TR: exists / isActive(tenant)
  alt unknown tenant or wrong password
    AU-->>AC: AuthenticationException (401, same message)
  else tenant suspended
    AU-->>AC: AuthenticationException error.tenantSuspended (401)
  else locked (5 failures, 15 min)
    AU-->>AC: AccountLockedException (423)
  end
  AU->>UR: findByUsername(tenant, username), verify PBKDF2
  AU->>TS: issue(principal: tenant, roles → scopes)
  TS-->>FE: access_token (zid = tenant)
  FE->>AC: GET /auth/me, /auth/tenant
  FE-->>U: launchpad (tenant name in the shell bar)
```

## 6. Sequence: ingestion, correlation and notification

```mermaid
sequenceDiagram
  participant SRC as Log source
  participant SC as SystemController
  participant SO as SecurityOperationsUseCase
  participant ER as Event repository
  participant BUS as Event bus
  participant DE as DetectionEngine
  participant AR as Alert repository
  participant NU as NotificationsUseCase
  SRC->>SC: POST /api/v1/siem/ingest [events]
  SC->>SO: ingest(principal, batch)
  loop each event
    SO->>SO: validate, link asset (hostname / IP)
    SO->>ER: save(event)
    ER->>BUS: security-events.created
    BUS->>SO: correlate(event)
    SO->>DE: match enabled rules of the tenant (+ active indicators)
    alt threshold reached / single event / indicator sighting
      SO->>AR: open alert of rule+group within dedup window?
      alt exists
        SO->>AR: extend (eventCount, lastSeenAt, riskScore)
      else
        SO->>AR: create alert (risk = severity × criticality × confidence)
        AR->>BUS: alerts.created
        BUS->>NU: broadcast to Edit scope if severity ≥ notifySeverity
      end
    end
  end
  SC-->>SRC: 201 {received, accepted, rejected, alerts, errors[index]}
```

## 7. Sequence: escalation and closure

```mermaid
sequenceDiagram
  actor R as Responder
  actor M as SOC manager
  participant SO as SecurityOperationsUseCase
  participant IU as ManageEntitiesUseCase!Incident
  R->>SO: POST alerts/escalate {alertIds, title, category} (Respond)
  SO->>SO: incident (max severity, SLA due by severity), alerts → escalated
  SO-->>R: 201 incident; notification "incident opened"; critical → ticketing gateway
  R->>IU: PUT status contained / eradicated / recovered (Respond)
  M->>IU: PUT status closed + summary (+ lessonsLearned if high/critical) (Approve)
  IU->>SO: incidents.updated (entered closed)
  SO->>SO: escalated alerts → resolved; incident sealed (409 on change)
```

## 8. State machines

### Alert

```mermaid
stateDiagram-v2
  [*] --> open
  open --> acknowledged
  open --> investigating
  acknowledged --> open
  acknowledged --> investigating
  investigating --> acknowledged
  open --> escalated
  acknowledged --> escalated
  investigating --> escalated
  escalated --> investigating
  open --> resolved
  acknowledged --> resolved
  investigating --> resolved
  escalated --> resolved
  resolved --> investigating : reopen
  open --> falsePositive
  acknowledged --> falsePositive
  investigating --> falsePositive
  falsePositive --> [*]
```

`resolved` and `falsePositive` require a resolution. `escalated` requires an incident.

### Incident

```mermaid
stateDiagram-v2
  [*] --> open
  open --> investigating
  investigating --> open
  open --> contained
  investigating --> contained
  contained --> investigating
  contained --> eradicated
  eradicated --> contained
  eradicated --> recovered
  recovered --> eradicated
  open --> closed
  investigating --> closed
  contained --> closed
  eradicated --> closed
  recovered --> closed
  closed --> [*]
```

Closing needs the Approve scope and a summary, plus lessons learned for high and critical incidents.

### Correlation rule

```mermaid
stateDiagram-v2
  [*] --> draft
  draft --> testing
  testing --> draft
  draft --> enabled : Approve
  testing --> enabled : Approve
  enabled --> testing
  enabled --> disabled
  disabled --> draft
  disabled --> testing
  disabled --> enabled : Approve
  draft --> retired
  testing --> retired
  disabled --> retired
  retired --> [*]
```

### Tenant

```mermaid
stateDiagram-v2
  [*] --> active : onboard (with first administrator)
  active --> suspended : suspend (sign-in refused)
  suspended --> active : resume
  suspended --> [*] : offboard (data purged)
```

The provider tenant cannot be suspended or offboarded.

## 9. Correlation rule types

| `ruleType` | Fires when | Group / window |
|------------|------------|----------------|
| `singleEvent` | one event matches category, event type, field condition and minimum severity | dedup by rule + group |
| `threshold` | `threshold` matching events of one group within `windowSeconds` (history limited to `lookbackMinutes`) | `groupBy`: none, sourceIp, destinationIp, username, hostname, assetId |
| `threatIntel` | an event field (IP, domain, URL, hash, e-mail, file name, user agent) equals an active indicator | dedup by indicator; severity from rule and indicator |

## 10. Frontend structure

```mermaid
flowchart TB
  APP[App.view<br/>ShellBar: search, notifications, user menu] --> R{Router}
  R --> L[Launchpad]
  R --> EL[EntityList · metadata-driven]
  R --> ED[EntityDetail · actions per entity]
  R --> US[Users · tabs users / roles]
  R --> TE[Tenants]
  R --> HE[Help]
  R --> LO[Login · tenant field]
  R --> SE[Search]
  APP --> F1[UserMenu: Profile · Settings · Language EN/DE · Password · Users and Roles · Tenants · Help · Sign out]
  APP --> F2[Notifications popover: Inbox · Needs Attention]
  M[model/session.js<br/>JWT, tenant, scope flags] --> APP
```
