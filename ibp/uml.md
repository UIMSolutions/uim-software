# Integrated Business Planning Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/ibp/` and `frontend/`.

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
        storages["storages<br/>Memory · File · Postgres · Mongo (vibe.d driver) · Cached"]
        repos["repositories<br/>DocumentRepository!T · DocumentUserRepository"]
        mappers["mappers · records"]
    end
    subgraph infrastructure["infrastructure"]
        config["configuration<br/>AppConfig · PlanningConfig · MessageCatalogs · SystemClock · seed"]
        security["security<br/>JWT · PBKDF2 · JwtTokenService · MemoryAuditLog"]
        misc["logging · monitoring · clients (LoggingIntegrationGateway) · workers (InProcessEventBus)"]
        container["container (composition root, rule and integration wiring)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · SopReadinessUseCase<br/>AuthenticationUseCase · ManageUsersUseCase · OverviewUseCase"]
        appsvc["services<br/>requireScope · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views · readinessView"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T"]
        p_out["repositories · storages · services · messaging · gateways (driven)"]
    end
    subgraph domain["domain"]
        entities["entities + annotations"]
        dsvc["services<br/>validateEntity · StatusPolicy · ConsensusGate · applyLifecycleStamps"]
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
    misc --> p_out
    container --> usecases
    container --> persistence
    container --> security
    p_out --> domain
    p_in --> domain
```

## 2. Domain class diagram

Every business entity mixes in `EntityKey` (`id`, `tenantId`) and `AuditTrail` (`createdBy`, `modifiedBy`, `createdAt`, `modifiedAt`); both are `@System` fields that clients cannot set. Annotations: `@Required`, `@Column` (list column), `@Ref(set)`, `@Range(min, max)`, `@Code(n)`, `@DateValue`, `@DateTimeValue`, `@LongText`.

```mermaid
classDiagram
    direction LR
    class PlanningArea {
        +string code «Required»
        +string name «Required»
        +string description
        +PlanningAreaStatus status
        +TimeBucket timeBucket
        +string owner
        +string baseUnit «Required»
        +string currency «Code 3»
        +date horizonStart
        +date horizonEnd
    }
    class SopCycle {
        +string name «Required»
        +string planningAreaId «Ref»
        +string cyclePeriod «YYYY-MM»
        +SopStep status
        +string owner
        +date executiveMeeting
        +string decisions
        +string signedOffBy «stamp»
        +datetime signedOffAt «stamp»
    }
    class DemandPlan {
        +string name «Required»
        +string planningAreaId «Ref»
        +string sopCycleId «Ref»
        +string productId «Required»
        +string location
        +string customerRegion
        +date periodStart
        +date periodEnd
        +double statisticalForecast
        +double salesForecast
        +double consensusQuantity
        +string unit
        +double forecastAccuracy «0..100»
        +PlanStatus status
        +string planner
        +string approvedBy «stamp»
        +datetime approvedAt «stamp»
    }
    class SupplyPlan {
        +string name «Required»
        +string planningAreaId «Ref»
        +string demandPlanId «Ref, Required»
        +string productId
        +string location
        +SupplyType supplyType
        +double plannedQuantity
        +double availableCapacity
        +PlanStatus status
        +string approvedBy «stamp»
    }
    class InventoryPlan {
        +string name «Required»
        +string planningAreaId «Ref»
        +string productId
        +string location
        +double safetyStock
        +double reorderPoint
        +double targetStock
        +double projectedStock
        +double serviceLevel «0..100»
        +PlanStatus status
    }
    class ResponsePlan {
        +string orderNumber «Required»
        +string customer
        +string planningAreaId «Ref»
        +string supplyPlanId «Ref»
        +string productId
        +double requestedQuantity
        +double confirmedQuantity
        +date requestedDate
        +date confirmedDate «stamp»
        +Priority priority
        +ResponseStatus status
        +string confirmedBy «stamp»
    }
    class Scenario {
        +string name «Required»
        +string planningAreaId «Ref»
        +string baseDemandPlanId «Ref»
        +string assumptions
        +double demandChangePercent «-100..500»
        +double supplyChangePercent «-100..500»
        +double revenueImpact
        +string currency «Code 3»
        +double projectedServiceLevel
        +ScenarioStatus status
        +datetime simulatedAt «stamp»
        +string adoptedBy «stamp»
    }
    class Workspace {
        +string title «Required»
        +string planningAreaId «Ref»
        +string sopCycleId «Ref»
        +PartnerType partnerType
        +string partner
        +string participants
        +string topic
        +string decision
        +date dueDate
        +WorkspaceStatus status
        +datetime resolvedAt «stamp»
    }
    class User {
        +string username
        +string displayName
        +string email
        +string language
        +string passwordHash
        +string[] roles
        +bool active
        +long failedLogins
        +string lockedUntil
    }
    class Principal {
        <<value object>>
        +UserId userId
        +string username
        +TenantId tenantId
        +string[] roles
        +Scope[] scopes
        +has(Scope) bool
    }

    PlanningArea "1" <-- "*" SopCycle
    PlanningArea "1" <-- "*" DemandPlan
    PlanningArea "1" <-- "*" SupplyPlan
    PlanningArea "1" <-- "*" InventoryPlan
    PlanningArea "1" <-- "*" ResponsePlan
    PlanningArea "1" <-- "*" Scenario
    PlanningArea "1" <-- "*" Workspace
    SopCycle "0..1" <-- "*" DemandPlan
    SopCycle "0..1" <-- "*" Workspace
    DemandPlan "1" <-- "*" SupplyPlan : covers
    DemandPlan "0..1" <-- "*" Scenario : base
    SupplyPlan "0..1" <-- "*" ResponsePlan : confirmed against
    User ..> Principal : authenticates as
```

### Enumerations and security

Role templates grant scopes: Viewer → Display; Planner → Display, Edit; PlanningManager → Display, Edit, Approve; Administrator → all four.

```mermaid
classDiagram
    class SopStep {
        <<enumeration>>
        productReview
        demandReview
        supplyReview
        reconciliation
        executiveReview
        closed
    }
    class PlanStatus {
        <<enumeration>>
        draft
        inReview
        approved
        released
        archived
    }
    class ScenarioStatus {
        <<enumeration>>
        draft
        simulated
        underReview
        adopted
        discarded
    }
    class ResponseStatus {
        <<enumeration>>
        open
        simulated
        confirmed
        partiallyConfirmed
        rejected
        released
    }
    class WorkspaceStatus {
        <<enumeration>>
        open
        inDiscussion
        agreed
        closed
    }
    class PlanningAreaStatus {
        <<enumeration>>
        draft
        active
        locked
        retired
    }
    class TimeBucket {
        <<enumeration>>
        day
        week
        month
        quarter
    }
    class SupplyType {
        <<enumeration>>
        production
        procurement
        transfer
        subcontracting
    }
    class PartnerType {
        <<enumeration>>
        internal
        supplier
        customer
        logistics
    }
    class Priority {
        <<enumeration>>
        low
        medium
        high
        urgent
    }
    class Scope {
        <<enumeration>>
        Display
        Edit
        Approve
        Admin
    }
    class Role {
        <<enumeration>>
        Viewer
        Planner
        PlanningManager
        Administrator
        +scopesOf(Role) Scope[]
    }
    Role ..> Scope : scopesOf()
```

### Domain services

```mermaid
classDiagram
    class validateEntity~T~ {
        <<function>>
        +FieldError[] validateEntity(T value)
        Required · Range · Code · DateValue · period end ≥ start · horizon end ≥ start · YYYY-MM period
        consensus > 0 when approved · safety ≤ target stock · confirmation matches status · decision before agreed
    }
    class StatusPolicy {
        +allowed(SopStep, SopStep) bool
        +allowed(PlanStatus, PlanStatus) bool
        +allowed(ScenarioStatus, ScenarioStatus) bool
        +isTerminal(E) bool
        +needsApproval(E) bool
        +check(T before, T after, Principal actor)
        +checkInitial(T value, Principal actor)
    }
    class ConsensusGate {
        +double minCoverage = 95
        +evaluate(DemandPlan[], SupplyPlan[], InventoryPlan[], Workspace[]) CycleReadiness
        +effectiveSupply(SupplyPlan)$ double
        +isOverloaded(SupplyPlan)$ bool
        +isStockRisk(InventoryPlan)$ bool
    }
    class CycleReadiness {
        <<value object>>
        +long demandPlans
        +long approvedDemandPlans
        +double totalDemand
        +double totalSupply
        +double supplyCoverage
        +long capacityOverloads
        +long stockRisks
        +long openWorkspaces
        +string[] blockers
        +string[] warnings
        +bool ready
    }
    class applyLifecycleStamps~T~ {
        <<function>>
        +applyLifecycleStamps(ref T item, T before, Principal actor, string nowIso)
    }
    class IbpException {
        +ErrorKind kind
        +string messageKey
        +string[] args
        +FieldError[] fieldErrors
    }
    ConsensusGate ..> CycleReadiness : creates
    IbpException <|-- ValidationException
    IbpException <|-- NotFoundException
    IbpException <|-- ConflictException
    IbpException <|-- AuthenticationException
    IbpException <|-- AccessDeniedException
    IbpException <|-- AccountLockedException
    IbpException <|-- StorageUnavailableException
```

The effective supply of a supply plan is its planned quantity, limited by the available capacity when one is set. The gate passes when all of the following hold:

- the cycle has at least one (non-archived) demand plan
- all of them are approved or released
- effective supply ÷ consensus demand ≥ `minCoverage`
- no workspace of the cycle is `open` or `inDiscussion`

Capacity overloads (planned > capacity) and stock risks (projected < safety stock) are warnings only.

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
    class IEventPublisher {
        <<driven port>>
        +publish(DomainEvent)
    }
    class DomainEvent {
        +string topic
        +string tenantId
        +string entityId
        +string actor
        +Json payload
        +string previousStatus
        +enteredStatus(value) bool
    }
    class IIntegrationGateway {
        <<driven port>>
        +trigger(process, tenantId, payload) string
    }
    class EntityRule~T~ {
        <<delegate>>
        (Principal, T before, T after)
    }
    class ManageEntitiesUseCase~T~ {
        +addRule(EntityRule~T~)
    }
    class SopReadinessUseCase {
        +readiness(Principal, id) CycleReadiness
        +evaluate(SopCycle) CycleReadiness
        +cycleRule(...)
        +supplyRule(...)
        +areaRule~T~(...)
    }
    class EntityController~T~
    class DocumentRepository~T~
    ManageEntitiesUseCase ..|> IManageEntities
    ManageEntitiesUseCase --> IRepository
    ManageEntitiesUseCase --> IEventPublisher
    ManageEntitiesUseCase o-- EntityRule
    SopReadinessUseCase --> ConsensusGate
    SopReadinessUseCase --> IRepository
    SopReadinessUseCase ..> EntityRule : provides
    IEventPublisher ..> DomainEvent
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
    InProcessEventBus ..|> IEventPublisher
    InProcessEventBus : +subscribe(prefix, EventHandler)
    LoggingIntegrationGateway ..|> IIntegrationGateway

    AuthenticationUseCase --> ITokenService
    AuthenticationUseCase --> IPasswordHasher
    AuthenticationUseCase --> IAuditLog
    ManageUsersUseCase --> IPasswordHasher
```

The container registers `cycleRule` on `ManageEntitiesUseCase!SopCycle`, `supplyRule` on `ManageEntitiesUseCase!SupplyPlan` and `areaRule` on every entity with a `planningAreaId`. It also subscribes the integration handlers to the event bus (section 4.4).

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
        T-->>A: HS256 JWT (sub, zid, roles, scope, jti, exp)
        A->>L: auth.login ok
        P-->>UI: 200 access_token, user
        UI->>UI: sessionStorage, refresh at exp - 120 s
    end
```

### 4.2 Signing off an S&OP cycle (consensus gate)

```mermaid
sequenceDiagram
    actor M as Planning Manager
    participant UI as Object page (S&OP cycle)
    participant P as ApiPipeline
    participant UC as ManageEntitiesUseCase!SopCycle
    participant SP as StatusPolicy
    participant R as SopReadinessUseCase
    participant G as ConsensusGate
    participant E as InProcessEventBus

    M->>UI: Sign Off
    UI->>P: PUT /api/v1/ibp/sop-cycles/{id} {status: closed}
    P->>UC: update(principal, id, payload)
    UC->>SP: check(executiveReview → closed, actor)
    SP-->>UC: ok (Approve scope present)
    UC->>UC: validateEntity, references
    UC->>UC: applyLifecycleStamps (signedOffBy, signedOffAt)
    UC->>R: cycleRule(actor, before, after)
    R->>R: collect demand plans of cycle, their supply plans,<br/>inventory plans of the area, workspaces of the cycle
    R->>G: evaluate(...)
    alt gate not passed
        G-->>R: blockers (gate.unapprovedDemand, gate.supplyCoverage, ...)
        R-->>UC: IbpException conflict error.consensusGate + details
        P-->>UI: 409 localized message with one detail per blocker
    else gate passed
        UC->>UC: save
        UC->>E: publish sop-cycles.updated (previousStatus executiveReview)
        P-->>UI: 200 cycle
        UI->>P: GET sop-cycles/{id}/readiness (refresh panel)
    end
```

### 4.3 Approving a supply plan (supply sign-off gate)

```mermaid
sequenceDiagram
    actor M as Planning Manager
    participant UC as ManageEntitiesUseCase!SupplyPlan
    participant SP as StatusPolicy
    participant R as SopReadinessUseCase
    participant D as IRepository!DemandPlan
    M->>UC: update(id, {status: approved})
    UC->>SP: check(inReview → approved) needs Approve
    UC->>R: areaRule (planning area not locked / retired)
    UC->>R: supplyRule(before, after)
    R->>D: tryFind(demandPlanId)
    alt demand plan not approved or released
        R-->>UC: ConflictException error.supplyGate.demand
    else
        UC->>UC: stamp approvedBy / approvedAt, save, publish
    end
```

### 4.4 Integration events

```mermaid
sequenceDiagram
    participant UC as ManageEntitiesUseCase
    participant E as InProcessEventBus
    participant H as Handlers (container.wireIntegrations)
    participant DR as Demand / supply repositories
    participant GW as IIntegrationGateway
    UC->>E: sop-cycles.updated (entered closed)
    E->>H: handler
    H->>DR: approved demand plans of the cycle → released
    H->>DR: approved supply plans of those demand plans → released
    H->>GW: trigger("s4-plan-release")
    UC->>E: demand-plans.updated (entered released)
    E->>H: handler
    H->>GW: trigger("s4-demand-release")
    UC->>E: response-plans.updated (entered confirmed / partiallyConfirmed)
    H->>GW: trigger("s4-order-confirmation")
    UC->>E: scenarios.updated (entered adopted)
    H->>GW: trigger("analytics-sync")
```

Handlers react to `enteredStatus(x)` only, so re-saving an object in the same status triggers nothing.

### 4.5 Request through the approuter (SAP BTP)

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

### 5.1 S&OP cycle

```mermaid
stateDiagram-v2
    [*] --> productReview
    productReview --> demandReview
    demandReview --> supplyReview
    supplyReview --> reconciliation
    reconciliation --> executiveReview
    executiveReview --> closed : Sign Off (Approve + consensus gate)
    demandReview --> productReview : send back
    supplyReview --> demandReview : send back
    reconciliation --> supplyReview : send back
    executiveReview --> reconciliation : send back
    closed --> [*]
```

Any open step may go back to any earlier step; skipping forward is not allowed.

### 5.2 Demand, supply and inventory plan

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> inReview : Submit
    draft --> archived
    inReview --> approved : Approve (Approve scope)
    inReview --> draft : Rework
    approved --> released : Release / S&OP sign-off
    approved --> inReview
    released --> archived
    archived --> [*]
```

Extra rules: a demand plan needs `consensusQuantity > 0` to be approved or released; a supply plan needs an approved or released demand plan.

### 5.3 Scenario

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> simulated : Simulate
    draft --> discarded
    simulated --> underReview : Submit
    simulated --> draft
    simulated --> discarded
    underReview --> adopted : Adopt (Approve scope)
    underReview --> simulated
    underReview --> discarded
    adopted --> [*]
    discarded --> [*]
```

Order response, workspaces and planning areas move freely until their terminal states: `released` / `rejected`, `closed` and `retired`.

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart LR
    Component["Component.js<br/>models, route guard, unauthorized handling"]
    subgraph views["view / controller"]
        App["App (ShellBar, notifications, user menu)"]
        Login
        Launchpad["Launchpad (attention strips, open S&OP cycles,<br/>forecast accuracy, grouped tiles)"]
        List["EntityList (list report, deep-link filters,<br/>units and stock-risk highlighting)"]
        Detail["EntityDetail (object page, quick actions,<br/>consensus gate panel, related objects)"]
        Users["Users (IAM, roles, audit)"]
        Help["Help (19 topics, context help)"]
    end
    subgraph model
        api["api.js (fetch, JWT, CSRF, mock)"]
        session["session.js (token, scopes, refresh)"]
        formatter["formatter.js (per-enum value states, units, coverage)"]
        mock["mockServer.js + localService/"]
    end
    i18n["i18n en / de"]
    Component --> App
    Component --> session
    App --> Launchpad & List & Detail & Users & Help & Login
    List & Detail -->|"$metadata drives columns, forms and related sections"| api
    Detail -->|"sop-cycles/{id}/readiness"| api
    Launchpad -->|overview| api
    session --> api
    api -.mock=true.-> mock
    views --> i18n
```

## 7. Deployment diagram

```mermaid
flowchart TB
    browser["Browser<br/>Fiori 3 app"]
    subgraph local["Local / container / Kubernetes"]
        be1["uim-ibp-platform-service :8132<br/>serves /api + ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml)"]
        ar["ibp-approuter<br/>approuter.nodejs + resources/ (Fiori)"]
        be2["ibp-backend<br/>binary_buildpack"]
        xs[["ibp-xsuaa"]]
        db[("ibp-db<br/>postgresql-db")]
        ext["SAP S/4HANA · SAP Analytics Cloud<br/>(destinations)"]
        ar -->|destination ibp-backend, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        be2 --> db
        be2 -.IIntegrationGateway.-> ext
    end
    browser --> be1
    browser --> ar
```
