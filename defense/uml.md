# Defense & Security Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/defense/` and `frontend/`.

## 1. Package diagram (hexagonal layers)

Dependencies point inwards. The domain uses neither vibe.d nor JSON.

```mermaid
flowchart TB
    subgraph presentation["presentation (driving adapters)"]
        http["http<br/>ApiPipeline · controllers · OpenAPI · router"]
        cli["cli"]
        odata["odata (extension point)"]
    end
    subgraph persistence["persistence (driven adapters)"]
        storages["storages<br/>Memory · File · Postgres · Mongo · Cached"]
        repos["repositories<br/>DocumentRepository!T · DocumentUserRepository"]
        mappers["mappers · records"]
    end
    subgraph infrastructure["infrastructure"]
        config["configuration<br/>AppConfig · MessageCatalogs · SystemClock · seed"]
        security["security<br/>JWT · PBKDF2 · JwtTokenService · MemoryAuditLog"]
        misc["logging · monitoring · clients · workers"]
        container["container (composition root)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · AuthenticationUseCase<br/>ManageUsersUseCase · OverviewUseCase"]
        appsvc["services<br/>requireScope · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T"]
        p_out["repositories · storages · services · messaging · gateways (driven)"]
    end
    subgraph domain["domain"]
        entities["entities + annotations"]
        dsvc["services<br/>validateEntity · StatusPolicy · ReadinessEvaluator"]
        types["types · enumerations · exceptions"]
    end

    http --> p_in
    http --> usecases
    cli --> config
    usecases --> p_in
    usecases --> p_out
    usecases --> domain
    appsvc --> domain
    dtos --> domain
    repos --> p_out
    storages --> p_out
    repos --> mappers --> dtos
    security --> p_out
    container --> usecases
    container --> persistence
    container --> security
    p_out --> domain
    p_in --> domain
```

## 2. Domain class diagram

```mermaid
classDiagram
    direction LR

    class EntityKey {
        <<mixin>>
        +string id «System»
        +TenantId tenantId «System»
    }
    class AuditTrail {
        <<mixin>>
        +UserId createdBy
        +UserId modifiedBy
        +string createdAt
        +string modifiedAt
    }

    class MissionPlan {
        entitySet = "missions"
        +string reference «Required»
        +string name «Required»
        +string objective
        +string missionType
        +string region
        +MissionStatus status
        +string plannedStart «Date»
        +string plannedEnd «Date»
        +string assignedContingentIds
        +string locationId
        +string downstreamProcessState
    }
    class Exercise {
        entitySet = "exercises"
        +string reference «Required»
        +string name «Required»
        +string exerciseType
        +string exerciseScope
        +ExerciseStatus status
        +string missionPlanId «Ref missions»
        +string plannedStart
        +string plannedEnd
        +string contingencyLevel
        +bool relocationRequired
    }
    class Contingent {
        entitySet = "contingents"
        +string code «Required»
        +string name «Required»
        +string unitType
        +long personnelStrength «Range»
        +long equipmentCount «Range»
        +ContingentStatus status
        +ReadinessStatus readinessStatus
        +TransportMode transportMode
    }
    class ReadinessProfile {
        entitySet = "readiness"
        +string contingentId «Required, Ref»
        +string missionPlanId «Ref»
        +long personnelReadyPercent «0..100»
        +long equipmentReadyPercent «0..100»
        +long supplyReadyPercent «0..100»
        +long maintenanceOpenCount
        +ReadinessStatus status
    }
    class RedeploymentOrder {
        entitySet = "redeployment-orders"
        +string contingentId «Required, Ref»
        +string missionPlanId «Ref»
        +string originLocationId «Required»
        +string destinationLocationId «Required»
        +TransportMode transportType
        +Priority priority
        +RedeploymentStatus status
        +UserId approvedBy
    }
    class MaintenanceTask {
        entitySet = "maintenance-tasks"
        +string contingentId «Required, Ref»
        +string equipmentId «Required»
        +string taskType «Required»
        +Priority priority
        +string dueAt «Date»
        +MaintenanceTaskStatus status
    }
    class BudgetTrigger {
        entitySet = "budget-triggers"
        +string missionPlanId «Required, Ref»
        +double amount «Range»
        +string currency «Code(3)»
        +string triggerReason
        +BudgetTriggerStatus status
        +UserId approvedBy
    }
    class OfflineSyncRecord {
        entitySet = "offline-sync-records"
        +string recordType «Required»
        +string recordId «Required»
        +SyncAction action
        +string payload «Json»
        +OfflineSyncStatus status
        +string lastSyncedAt
    }
    class User {
        +UserId id
        +TenantId tenantId
        +string username
        +string displayName
        +string email
        +string language
        +string passwordHash
        +string[] roles
        +bool active
        +long failedLogins
        +string lockedUntil
        +bool mustChangePassword
        +long sessionEpoch
    }
    class Principal {
        <<value object>>
        +UserId userId
        +string username
        +TenantId tenantId
        +string[] roles
        +Scope[] scopes
        +string tokenId
        +long expiresAt
        +has(Scope) bool
    }

    MissionPlan "1" <-- "*" Exercise : missionPlanId
    MissionPlan "1" <-- "*" BudgetTrigger : missionPlanId
    MissionPlan "1" <-- "*" RedeploymentOrder : missionPlanId
    MissionPlan "1" <-- "*" ReadinessProfile : missionPlanId
    Contingent "1" <-- "*" ReadinessProfile : contingentId
    Contingent "1" <-- "*" RedeploymentOrder : contingentId
    Contingent "1" <-- "*" MaintenanceTask : contingentId
    User ..> Principal : principalOf()
```

Every business entity mixes in `EntityKey` and `AuditTrail`. These two mixins are left out of the diagram above so it stays readable.

### Domain services

```mermaid
classDiagram
    class validateEntity~T~ {
        <<function>>
        +FieldError[] validateEntity(T value)
        Required · Range · Code · DateValue · end ≥ start · origin ≠ destination
    }
    class StatusPolicy {
        +allowed(MissionStatus, MissionStatus) bool
        +isTerminal(E) bool
        +needsApproval(E) bool
        +check(T before, T after, Principal actor)
        +checkInitial(T value, Principal actor)
    }
    class ReadinessEvaluator {
        +evaluate(personnel, equipment, supply, openMaintenance) ReadinessStatus
    }
    class DefenseException {
        +ErrorKind kind
        +string messageKey
        +string[] args
        +FieldError[] fieldErrors
    }
    DefenseException <|-- ValidationException
    DefenseException <|-- NotFoundException
    DefenseException <|-- ConflictException
    DefenseException <|-- AuthenticationException
    DefenseException <|-- AccessDeniedException
    DefenseException <|-- AccountLockedException
    DefenseException <|-- StorageUnavailableException
    DefenseException <|-- PasswordChangeRequiredException
    DefenseException <|-- RateLimitException
```

## 3. Ports and adapters (component diagram)

```mermaid
classDiagram
    direction TB
    class IManageEntities~T~ {
        <<driving port>>
        +list(Principal, ListQuery) Page~T~
        +get(Principal, id) T
        +create(Principal, Json) T
        +update(Principal, id, Json) T
        +remove(Principal, id)
        +statusCounts(Principal)
    }
    class IRepository~T~ {
        <<driven port>>
        +findAll(tenant) T[]
        +tryFind(tenant, id, out T) bool
        +exists(tenant, id) bool
        +save(T)
        +remove(tenant, id) bool
    }
    class IDocumentStore {
        <<driven port>>
        +kind() string
        +list(collection, tenant) Json[]
        +find(collection, id) Json
        +upsert(collection, id, Json)
        +remove(collection, id) bool
        +healthy() bool
    }
    class ITokenService {
        <<driven port>>
        +mode() string
        +issue(Principal) IssuedToken
        +verify(token) Principal
        +revoke(jti, exp)
    }
    class IPasswordHasher {
        <<driven port>>
        +hash()
        +verify()
    }
    class IAuditLog {
        <<driven port>>
        +record()
        +recent()
    }
    class IRateLimiter {
        <<driven port>>
        +hit(key) long
        +purge()
    }
    class IEventPublisher {
        <<driven port>>
        +publish(DomainEvent)
    }
    class IDownstreamGateway {
        <<driven port>>
        +trigger(downstreamProcess, tenantId, payload) string
    }

    class ManageEntitiesUseCase~T~
    class EntityController~T~
    class DocumentRepository~T~
    ManageEntitiesUseCase ..|> IManageEntities
    ManageEntitiesUseCase --> IRepository
    ManageEntitiesUseCase --> IEventPublisher
    EntityController --> IManageEntities

    DocumentRepository ..|> IRepository
    DocumentRepository --> IDocumentStore
    MemoryDocumentStore ..|> IDocumentStore
    FileDocumentStore ..|> IDocumentStore
    PostgresDocumentStore ..|> IDocumentStore
    MongoDocumentStore ..|> IDocumentStore
    CachedDocumentStore ..|> IDocumentStore
    CachedDocumentStore o-- IDocumentStore : decorates

    JwtTokenService ..|> ITokenService
    Pbkdf2PasswordHasher ..|> IPasswordHasher
    MemoryAuditLog ..|> IAuditLog
    MemoryRateLimiter ..|> IRateLimiter
    InProcessEventBus ..|> IEventPublisher
    LoggingDownstreamGateway ..|> IDownstreamGateway

    AuthenticationUseCase --> ITokenService
    AuthenticationUseCase --> IPasswordHasher
    AuthenticationUseCase --> IAuditLog
    ManageUsersUseCase --> IPasswordHasher
```

## 4. Sequence diagrams

### 4.1 Local sign-in (JWT HS256)

```mermaid
sequenceDiagram
    actor U as User
    participant UI as Fiori app (Login)
    participant P as ApiPipeline
    participant A as AuthenticationUseCase
    participant R as IUserRepository
    participant H as Pbkdf2PasswordHasher
    participant T as JwtTokenService
    participant L as IAuditLog

    U->>UI: user name + password
    UI->>P: POST /api/v1/auth/login
    Note over P: over the sign-in limit: 429 + Retry-After
    P->>A: login(username, password)
    A->>R: tryFindByUsername
    alt unknown user
        A->>H: verify(dummy hash) (same response time)
        A->>L: auth.login failed
        A-->>P: AuthenticationException
        P-->>UI: 401 localized message
    else locked
        A-->>P: AccountLockedException
        P-->>UI: 423
    else wrong password
        A->>R: save(failedLogins + 1, lock after 5)
        A-->>P: AuthenticationException
        P-->>UI: 401
    else success
        A->>R: save(lastLoginAt, failedLogins = 0)
        A->>T: issue(principal)
        T-->>A: HS256 JWT (sub, zid, roles, scope, ver, jti, exp)
        A->>L: auth.login ok
        P-->>UI: 200 access_token, user
        UI->>UI: sessionStorage, refresh at exp - 120 s
    end
```

### 4.1a Authenticated request and session invalidation

```mermaid
sequenceDiagram
    participant C as Client
    participant P as ApiPipeline
    participant A as AuthenticationUseCase
    participant T as JwtTokenService
    participant R as IUserRepository

    C->>P: request with Bearer token
    P->>A: authenticate(token)
    A->>T: verify(signature, exp, iss, aud, revoked jti)
    A->>R: load user
    alt over the request limit (also counted for rejected tokens)
        P-->>C: 429 + Retry-After
    else inactive, locked or token ver differs from sessionEpoch
        P-->>C: 401 / 423
    else mustChangePassword and not an auth route
        P-->>C: 403 error.passwordChangeRequired
    else allowed
        A-->>P: Principal with the stored roles and scopes
        P-->>C: response
    end
```

### 4.2 Create with validation, references and lifecycle

```mermaid
sequenceDiagram
    participant UI as Object page (create)
    participant P as ApiPipeline
    participant C as EntityController~T~
    participant UC as ManageEntitiesUseCase~T~
    participant D as Domain services
    participant RR as ReferenceRegistry
    participant Repo as DocumentRepository~T~
    participant S as IDocumentStore
    participant E as InProcessEventBus

    UI->>P: POST /api/v1/defense/redeployment-orders (Bearer, Accept-Language: de)
    P->>P: verify JWT, check user still active, negotiate language
    P->>C: create(ctx)
    C->>UC: create(principal, json)
    UC->>UC: requireScope(Edit), applyJson (ignores @System fields)
    UC->>D: validateEntity(item)
    UC->>RR: exists("contingents", tenant, contingentId)
    UC->>D: StatusPolicy.checkInitial (approval needs Approve)
    alt invalid
        UC-->>P: ValidationException(fieldErrors)
        P-->>UI: 400 { error: details[field, message(de)] }
        UI->>UI: mark fields, show message popover
    else valid
        UC->>Repo: save(item)
        Repo->>S: upsert(collection, id, record)
        UC->>E: publish("redeployment-orders.created")
        P-->>UI: 201 Location + entity
    end
```

### 4.3 Request through the approuter (SAP BTP)

```mermaid
sequenceDiagram
    actor U as User
    participant AR as Approuter
    participant X as XSUAA
    participant B as Backend (ApiPipeline)
    U->>AR: GET /index.html
    AR->>X: OAuth2 login (redirect)
    X-->>AR: JWT (RS256)
    AR-->>U: Fiori app (session cookie)
    U->>AR: PUT /api/... + X-CSRF-Token
    AR->>B: forward with Authorization: Bearer <XSUAA JWT>
    B->>B: verify RS256 with verificationkey, map <xsappname>.Scope
    B-->>AR: 200
    AR-->>U: 200
```

## 5. State machines

### 5.1 Mission lifecycle (`StatusPolicy.allowed`)

```mermaid
stateDiagram-v2
    [*] --> planned
    planned --> preparing
    planned --> cancelled
    preparing --> ready
    preparing --> planned
    preparing --> cancelled
    ready --> deploying
    ready --> preparing
    ready --> cancelled
    deploying --> inOperation
    deploying --> disconnected
    deploying --> cancelled
    inOperation --> redeploying
    inOperation --> disconnected
    inOperation --> completed
    redeploying --> inOperation
    redeploying --> disconnected
    redeploying --> completed
    disconnected --> syncing
    syncing --> inOperation
    syncing --> redeploying
    syncing --> deploying
    syncing --> completed
    completed --> [*]
    cancelled --> [*]
```

### 5.2 Approval lifecycle (redeployment orders, budget triggers)

```mermaid
stateDiagram-v2
    [*] --> requested
    requested --> approved : Approve scope
    requested --> cancelled : reject
    approved --> executing : redeployment
    executing --> completed
    approved --> executed : budget trigger, Approve scope
    executed --> [*]
    completed --> [*]
    cancelled --> [*]
    note right of approved
        approvedBy is stamped;
        triggers transport planning / budgeting
        through IDownstreamGateway
    end note
```

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart LR
    Component["Component.js<br/>models, route guard, unauthorized handling"]
    subgraph views["view / controller"]
        App["App (ShellBar, alerts, user menu)"]
        Login
        Launchpad["Launchpad (KPI tiles)"]
        List["EntityList (list report)"]
        Detail["EntityDetail (object page)"]
        Users["Users (IAM, roles, audit)"]
        Help["Help (18 topics, context help)"]
    end
    subgraph model
        api["api.js (fetch, JWT, CSRF, mock)"]
        session["session.js (token, scopes, refresh)"]
        formatter["formatter.js"]
        languages["languages.js (language list, matching)"]
        mock["mockServer.js + localService/"]
    end
    i18n["i18n (30 languages)"]
    Component --> App
    Component --> session
    App --> Launchpad & List & Detail & Users & Help & Login
    List & Detail -->|"$metadata drives columns and forms"| api
    session --> api
    api -.mock=true.-> mock
    views --> i18n
```

## 7. Deployment diagram

```mermaid
flowchart TB
    browser["Browser<br/>Fiori 3 app"]
    subgraph local["Local / stand-alone"]
        be1["uim-defense-platform-service :8130<br/>serves /api + ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml)"]
        ar["defense-approuter<br/>approuter.nodejs + resources/ (Fiori)"]
        be2["defense-backend<br/>binary_buildpack"]
        xs[["defense-xsuaa"]]
        db[("defense-db<br/>postgresql-db")]
        ar -->|destination defense-backend, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        be2 --> db
    end
    browser --> be1
    browser --> ar
```
