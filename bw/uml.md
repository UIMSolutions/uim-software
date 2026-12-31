# BW Service — UML Diagrams

<!-- markdownlint-disable MD013 MD060 -->

The diagrams use Mermaid. Source root: `backend/source/uim/platform/bw/`.

## 1. Component diagram

```mermaid
flowchart LR
  subgraph Client
    FI[Fiori app<br/>OpenUI5 / sap_horizon]
    WEB[Web UI<br/>Diet + tabler.io]
    API[API clients<br/>reporting tools, scripts]
  end
  AR[Approuter<br/>XSUAA] --> HTTP
  FI --> AR
  FI -. local .-> HTTP
  WEB --> SSR
  API --> HTTP
  subgraph Backend[BW service]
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
  INF --> ENG[Analytic engine<br/>simulated · remote HTTP]
```

## 2. Package structure

```text
uim.platform.bw
├── domain
│   ├── entities        modeling: InfoArea, InfoObject, Hierarchy, DataStoreObject, CompositeProvider, OpenHubDestination
│   │                   integration: DataSource, Transformation, DataTransferProcess, ProcessChain, DataFlow, RunLog
│   │                   analytics: BwQuery, PlanningObject, ApiDefinition, AnalysisAuthorization
│   │                   platform: User, RoleDefinition, Tenant, Notification, StoredFile
│   ├── enumerations    Scope, Role, ObjectStatus, RunStatus, RunType, ScheduleType, InfoObjectType, BwDataType, …
│   ├── types           identifiers, annotations (@Required, @Ref, @System, @LongText, …), Principal
│   ├── services        StatusPolicy, lifecycle stamps, schedule (nextRunAfter), validator
│   └── exceptions      Validation, NotFound, Conflict, AccessDenied, Authentication
├── application
│   ├── usecases        ManageEntitiesUseCase!T, WarehouseOperationsUseCase, AuthenticationUseCase,
│   │                   ManageUsersUseCase, ManageRolesUseCase, ManageTenantsUseCase, ManageFilesUseCase,
│   │                   NotificationsUseCase, OverviewUseCase, GlobalSearchUseCase
│   ├── services        authorization, password policy, role resolver, tenancy, ReferenceRegistry
│   └── dtos            entity metadata (fields, refs, editScope, versioned), entity JSON, list query / page
├── ports
│   ├── usecases        IManageEntities!T, ListQuery, Page!T
│   ├── repositories    IRepository!T, IUserRepository, IRoleRepository, ITenantRepository, INotificationRepository
│   ├── storages        IDocumentStore, IBlobStore
│   ├── messaging       DomainEvent, IEventPublisher
│   ├── services        ITokenService, IPasswordHasher, IAuditLog, IClock, IIdGenerator
│   └── gateways        IIntegrationGateway, IQueryRuntime (QueryExecution)
├── infrastructure      configuration (AppConfig, WarehouseConfig, VCAP), security (JWT HS256 / XSUAA RS256, PBKDF2),
│                       logging, monitoring, clients (SimulatedQueryRuntime, HttpQueryRuntime, LoggingIntegrationGateway),
│                       workers (housekeeping: due chains, run log and notification purge), container (DI, subscriptions)
├── persistence
│   ├── repositories    DocumentRepository!T, Document{User,Role,Tenant,Notification}Repository
│   ├── storages        Memory-, File-, Postgres-, Mongo-, CachedDocumentStore; blob stores
│   ├── mappers         toRecord / fromRecord
│   └── records         bw_documents (collection, tenant_id, id, json)
└── presentation
    ├── http            pipeline (auth → tenant → scope), controllers: auth, iam, tenants, entities, files, system; openapi
    ├── web             SSR pages (/ui): dashboard, lists, detail, files, admin, help, login
    └── cli             --help, --version, --check-config, --hash-password
```

## 3. Domain class diagram

```mermaid
classDiagram
  class WarehouseObject {
    <<mixins>>
    id, tenantId
    technicalName, name
    status : ObjectStatus
    activatedAt, activatedBy
    createdAt/By, modifiedAt/By
  }
  WarehouseObject <|-- InfoArea
  WarehouseObject <|-- InfoObject
  WarehouseObject <|-- Hierarchy
  WarehouseObject <|-- DataStoreObject
  WarehouseObject <|-- CompositeProvider
  WarehouseObject <|-- DataSource
  WarehouseObject <|-- Transformation
  WarehouseObject <|-- DataTransferProcess
  WarehouseObject <|-- ProcessChain
  WarehouseObject <|-- DataFlow
  WarehouseObject <|-- BwQuery
  WarehouseObject <|-- PlanningObject
  WarehouseObject <|-- OpenHubDestination
  WarehouseObject <|-- ApiDefinition
  WarehouseObject <|-- AnalysisAuthorization
  class InfoObject { infoObjectType; dataType; length; decimals; aggregation; unitInfoObjectId }
  class DataStoreObject { adsoType; keyFields; dataFields; recordCount; lastLoadedAt }
  class CompositeProvider { primaryAdsoId; partProviders; joinType }
  class DataSource { sourceSystem; sourceType; deltaMethod; endpoint }
  class Transformation { sourceId; targetId; ruleCount }
  class DataTransferProcess { transformationId; extractionMode; errorHandling; lastRunStatus }
  class ProcessChain { schedule; startTime; steps[]; notifyUser; lastRunStatus; nextRunAt; runCount }
  class RunLog { runNumber; runType; objectSet; objectId; parentRunId; status : RunStatus; records; durationMs; message }
  class BwQuery { providerId; rows; columns; variables; executionCount }
  class AnalysisAuthorization { infoObjectId; operator; lowValue; highValue; assignedUsers; validTo }
  InfoArea "1" o-- "*" InfoObject : infoAreaId
  InfoArea "1" o-- "*" DataStoreObject
  InfoArea "1" o-- "*" CompositeProvider
  InfoObject --> InfoObject : unitInfoObjectId
  CompositeProvider --> DataStoreObject : primaryAdsoId
  Transformation --> DataSource : sourceId
  Transformation --> DataStoreObject : targetId
  DataTransferProcess --> Transformation
  ProcessChain --> DataTransferProcess : steps
  BwQuery --> CompositeProvider : providerId
  ApiDefinition --> BwQuery
  AnalysisAuthorization --> InfoObject
  RunLog --> ProcessChain : objectId
  RunLog --> RunLog : parentRunId
```

All references are `@Ref` fields; the `ReferenceRegistry` derives where-used, lineage, the activation check (referenced objects must be active) and the delete / obsolescence guards from them.

## 4. Hexagonal architecture

```mermaid
flowchart TB
  subgraph Driving[Driving adapters]
    C1[AuthController]
    C2[IamController]
    C3[TenantsController]
    C4[EntitiesController]
    C5[SystemController<br/>execute · run · where-used · lineage · runs · notifications · search]
    W[WebController<br/>FilePages · AdminPages]
    C6[FileController]
    HK[Housekeeping worker<br/>scheduler]
  end
  subgraph Core[Application + domain]
    U1[AuthenticationUseCase]
    U2[ManageUsersUseCase / ManageRolesUseCase]
    U3[ManageTenantsUseCase]
    U4[ManageEntitiesUseCase!T<br/>StatusPolicy · validator · rules]
    U5[WarehouseOperationsUseCase]
    U6[NotificationsUseCase · OverviewUseCase · GlobalSearchUseCase]
    U7[ManageFilesUseCase]
    RR[ReferenceRegistry]
  end
  subgraph Driven[Driven adapters]
    R[Document*Repository] --> S[IDocumentStore impls]
    B[IBlobStore]
    T[JwtTokenService · PBKDF2 hasher]
    E[InProcessEventBus]
    G[LoggingIntegrationGateway]
    Q[IQueryRuntime<br/>Simulated · Http]
  end
  C1 --> U1
  C2 --> U2
  C3 --> U3
  C4 --> U4
  C5 --> U5
  C5 --> U6
  HK --> U5
  W --> U4
  W --> U6
  W --> U2
  W --> U7
  C6 --> U7
  U4 --> RR
  U5 --> RR
  U7 --> B
  U1 --> T
  Core --> R
  U4 --> E
  U5 --> E
  U5 --> Q
  E --> U6
  E --> G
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

## 6. Sequence: process chain run

```mermaid
sequenceDiagram
  actor U as Data engineer / scheduler
  participant SC as SystemController / Housekeeping
  participant WO as WarehouseOperationsUseCase
  participant R as Repositories
  participant EB as InProcessEventBus
  participant N as NotificationsUseCase
  participant G as IntegrationGateway
  U->>SC: POST /bw/process-chains/{id}/run (or chain due)
  SC->>WO: runChain(principal, id)
  WO->>R: chain (must be active / revised, not running)
  WO->>R: RunLog RUN-n (processChain, running)
  loop each step (DTP)
    WO->>R: DTP → transformation → source, target (usable?)
    alt step fails (inactive object, non-file source without endpoint)
      WO->>R: step RunLog failed, remaining steps skipped (warning)
    else
      WO->>R: step RunLog succeeded (records), aDSO recordCount / lastLoadedAt, DTP lastRunStatus
    end
  end
  WO->>R: chain lastRunStatus, lastRunAt, runCount, nextRunAt (schedule)
  WO->>EB: process-chains.run
  alt failed
    EB->>N: broadcast to Integrate + notifyUser
    EB->>G: chain-failure-ticket
  else succeeded
    EB->>N: notify the starter
  end
  SC-->>U: 201 chain run with steps
```

## 7. Sequence: activation and query execution

```mermaid
sequenceDiagram
  actor A as BW architect
  actor Q as Analyst
  participant EC as EntitiesController
  participant ME as ManageEntitiesUseCase!BwQuery
  participant RR as ReferenceRegistry
  participant WO as WarehouseOperationsUseCase
  participant QR as IQueryRuntime
  A->>EC: PUT /bw/queries/{id} {status: active}
  EC->>ME: update (scope Approve for activation)
  ME->>RR: referenced provider active?
  alt dependency draft / obsolete
    ME-->>EC: 400 validation.dependencyInactive
  else
    ME-->>EC: 200 active (activatedAt / By), event objectActivated
  end
  Q->>EC: POST /bw/queries/{id}/execute {variables}
  EC->>WO: executeQuery (scope Analyze)
  WO->>WO: query and provider usable, all variables given
  WO->>QR: execute(QueryExecution)
  QR-->>WO: {columns, rows, meta}
  WO->>WO: RunLog (queryExecution), executionCount++
  WO-->>Q: result rows, runNumber
```

## 8. State machines

### Warehouse object (versions)

```mermaid
stateDiagram-v2
  [*] --> draft : create
  draft --> active : activate (Approve, references active)
  active --> revised : change of a business field (automatic)
  revised --> active : activate (Approve)
  active --> obsolete : mark obsolete (Approve, not used by active objects)
  revised --> obsolete : mark obsolete (Approve)
  obsolete --> [*] : delete (only when no longer referenced)
```

Obsolete objects are sealed: every change except deletion is refused.

### Run (RunStatus)

```mermaid
stateDiagram-v2
  [*] --> never : chain / DTP created
  never --> running : run
  running --> succeeded
  running --> warning : step skipped
  running --> failed
  succeeded --> running : next run
  warning --> running : next run
  failed --> running : next run
```

Run logs themselves are created in a final state and never change.

### Tenant

```mermaid
stateDiagram-v2
  [*] --> active : onboard (with first administrator)
  active --> suspended : suspend (sign-in refused)
  suspended --> active : resume
  suspended --> [*] : offboard (data purged)
```

The provider tenant cannot be suspended or offboarded.

## 9. Frontend structure

```mermaid
flowchart TB
  APP[App.view<br/>ShellBar: search, notifications, user menu] --> R{Router}
  R --> L[Launchpad]
  R --> EL[EntityList · metadata-driven]
  R --> ED[EntityDetail · activate, obsolete, execute query,<br/>run chain, lineage, where-used, runs]
  R --> US[Users · tabs users / roles]
  R --> TE[Tenants]
  R --> HE[Help]
  R --> LO[Login · tenant field]
  R --> SE[Search]
  APP --> F1[UserMenu: Profile · Settings · Language EN/DE · Password · Users and Roles · Tenants · Help · Sign out]
  APP --> F2[Notifications popover: Inbox · Needs Attention]
  M[model/session.js<br/>JWT, tenant, scope flags] --> APP
```
