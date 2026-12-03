# Manufacturing Execution System Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/mes/` and `frontend/`.

## 1. Package diagram (hexagonal layers)

Dependencies point inwards. The domain uses neither vibe.d nor JSON.

```mermaid
flowchart TB
    subgraph presentation["presentation (driving adapters)"]
        http["http<br/>ApiPipeline · controllers (auth, iam, entities, system) · OpenAPI · router"]
        web["web<br/>WebController · forms · WebPage translator · session (tabler.io, htmx, Diet)"]
        cli["cli"]
        odata["odata (extension point)"]
    end
    subgraph persistence["persistence (driven adapters)"]
        storages["storages<br/>Memory · File · Postgres · Mongo (vibe.d driver) · Cached"]
        repos["repositories<br/>DocumentRepository!T · DocumentUserRepository"]
        mappers["mappers · records"]
    end
    subgraph infrastructure["infrastructure"]
        config["configuration<br/>AppConfig · OperationsConfig · MessageCatalogs (messages + ui) · SystemClock · ids · seed"]
        security["security<br/>JWT (HS256, RS256) · PBKDF2 · JwtTokenService · MemoryAuditLog"]
        misc["logging · monitoring (RequestMetrics) · clients (LoggingIntegrationGateway) · workers (InProcessEventBus, housekeeping)"]
        container["container (composition root: rules, derivations, event subscriptions)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · ProductionOperationsUseCase<br/>AuthenticationUseCase · ManageUsersUseCase · OverviewUseCase"]
        appsvc["services<br/>requireScope · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T · ListQuery · Page!T"]
        p_out["repositories · storages · services · messaging · gateways (driven)"]
    end
    subgraph domain["domain"]
        entities["entities + annotations"]
        dsvc["services<br/>validateEntity · StatusPolicy · CompletionGate · ProductionLedger · Genealogy · applyLifecycleStamps"]
        types["types · enumerations · exceptions"]
    end

    http --> p_in
    http --> usecases
    web --> p_in
    web --> usecases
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
```

## 2. Domain class diagram

Every business entity mixes in `EntityKey` (`id`, `tenantId`) and `AuditTrail` (`createdBy`, `createdAt`, `modifiedBy`, `modifiedAt`). Fields marked `system` are set by derivations, postings or lifecycle stamps and are read-only in the UIs.

```mermaid
classDiagram
    direction LR
    class WorkCenter {
        +string workCenterCode «unique»
        +string name
        +string plant
        +WorkCenterCategory category
        +string costCenter
        +double hoursPerShift = 8
        +long shiftsPerDay = 1
        +double idealRatePerHour
        +string responsible
        +WorkCenterStatus status
    }
    class Material {
        +string materialNumber «unique»
        +string name
        +MaterialType materialType
        +string materialGroup
        +string baseUnit = "EA"
        +bool batchManaged
        +long shelfLifeDays
        +double scrapAllowancePercent
        +MaterialStatus status
    }
    class ProductionOrder {
        +string orderNumber «unique»
        +string materialId
        +string workCenterId
        +double plannedQuantity
        +string unit
        +string plannedStart
        +string plannedEnd
        +Priority priority
        +double confirmedQuantity «system»
        +double scrapQuantity «system»
        +string holdReason
        +string actualStart «system»
        +string actualEnd «system»
        +string releasedBy «system»
        +string outputBatchId «system»
        +OrderStatus status
    }
    class Operation {
        +string productionOrderId
        +string operationNumber «unique per order»
        +string name
        +string workCenterId
        +double plannedQuantity
        +double confirmedQuantity «system»
        +double scrapQuantity «system»
        +double setupMinutes
        +double runMinutesPerUnit
        +string startedAt «system»
        +string completedAt «system»
        +OperationStatus status
    }
    class ProductionConfirmation {
        +string operationId
        +string productionOrderId «derived»
        +string workCenterId «derived»
        +double yieldQuantity
        +double scrapQuantity
        +string scrapReason
        +double laborMinutes
        +double machineMinutes
        +bool finalConfirmation
        +string postedAt «system»
        +string reversalReason
        +ConfirmationStatus status
    }
    class MaterialConsumption {
        +string productionOrderId
        +string operationId
        +string batchId
        +string materialId «derived»
        +double quantity
        +string postedAt «system»
        +string reversalReason
        +ConsumptionStatus status
    }
    class Batch {
        +string batchNumber «unique per material»
        +string materialId
        +string productionOrderId
        +double quantity
        +string manufactureDate
        +string expiryDate
        +string supplier
        +string supplierBatch
        +string blockReason
        +string releasedBy «system»
        +BatchStatus status
    }
    class QualityInspection {
        +string characteristic
        +string productionOrderId
        +string operationId
        +string batchId
        +string materialId «derived»
        +InspectionType inspectionType
        +double targetValue
        +double lowerLimit
        +double upperLimit
        +long sampleSize
        +double measuredValue
        +long defectCount
        +bool withinTolerance «derived»
        +string decisionBy «system»
        +InspectionStatus status
    }
    class Nonconformance {
        +string title
        +string productionOrderId
        +string operationId
        +string workCenterId
        +string batchId
        +string inspectionId
        +Severity severity
        +string defectCode
        +double quantity
        +Disposition disposition
        +string rootCause
        +string assignedTo
        +NonconformanceStatus status
    }
    class DowntimeEvent {
        +string workCenterId
        +string productionOrderId
        +DowntimeReason reason
        +string startedAt
        +string endedAt
        +double durationMinutes «derived»
        +DowntimeStatus status
    }
    class User {
        +string username «unique»
        +string displayName
        +string email
        +string language  (empty = browser)
        +string[] roles
        +string passwordHash
        +bool active
        +long failedLogins
        +string lockedUntil
    }

    ProductionOrder "*" --> "1" Material : produces
    ProductionOrder "*" --> "0..1" WorkCenter : lead work center
    ProductionOrder "1" o-- "*" Operation : routing
    Operation "*" --> "1" WorkCenter : runs on
    ProductionConfirmation "*" --> "1" Operation : confirms
    MaterialConsumption "*" --> "1" ProductionOrder : issued to
    MaterialConsumption "*" --> "1" Batch : from
    ProductionOrder "0..1" --> "0..1" Batch : output batch
    Batch "*" --> "1" Material : of
    QualityInspection "*" --> "0..1" ProductionOrder
    QualityInspection "*" --> "0..1" Batch
    Nonconformance "*" --> "0..1" QualityInspection : raised by
    Nonconformance "*" --> "0..1" Batch
    DowntimeEvent "*" --> "1" WorkCenter : stops
```

### Enumerations and security

```mermaid
classDiagram
    direction LR
    class OrderStatus {
        <<enumeration>>
        created
        released
        inProcess
        onHold
        completed
        closed
        cancelled
    }
    class OperationStatus {
        <<enumeration>>
        queued
        active
        onHold
        completed
        cancelled
    }
    class InspectionStatus {
        <<enumeration>>
        planned
        inInspection
        recorded
        accepted
        rejected
        cancelled
    }
    class NonconformanceStatus {
        <<enumeration>>
        open
        underReview
        dispositioned
        closed
        cancelled
    }
    class BatchStatus {
        <<enumeration>>
        qualityHold
        released
        blocked
        consumed
    }
    class WorkCenterStatus {
        <<enumeration>>
        active
        maintenance
        blocked
        retired
    }
    class MaterialStatus {
        <<enumeration>>
        active
        blocked
        discontinued
    }
    class PostingStatus {
        <<ConfirmationStatus · ConsumptionStatus>>
        posted
        reversed
    }
    class DowntimeReason {
        <<enumeration>>
        breakdown
        setup
        materialShortage
        qualityIssue
        plannedMaintenance
        noOperator
    }
    class Disposition {
        <<enumeration>>
        none
        useAsIs
        rework
        scrap
        returnToVendor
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
        Viewer : Display
        ProductionOperator : Display, Edit
        ProductionSupervisor : Display, Edit, Approve
        Administrator : all scopes
    }
    class Principal {
        +string userId
        +string username
        +string tenantId
        +string[] roles
        +Scope[] scopes
        +string tokenId
        +long expiresAt
        +authenticated() bool
        +has(Scope) bool
    }
    Role ..> Scope : scopesOf()
    Principal --> Role
    Principal --> Scope
```

### Domain services

```mermaid
classDiagram
    direction LR
    class StatusPolicy {
        <<static>>
        +allowed(from, to) bool
        +isTerminal(status) bool
        +needsApproval(status) bool
        +check(before, after, Principal)
        +checkInitial(value, Principal)
    }
    class CompletionGate {
        +double underdeliveryTolerance
        +evaluate(order, operations, inspections, nonconformances, scrapAllowance) CompletionReadiness
    }
    class CompletionReadiness {
        +bool ready
        +double planned
        +double confirmed
        +double confirmedPercent
        +size_t operations
        +size_t openOperations
        +double scrap
        +double scrapPercent
        +size_t openInspections
        +size_t rejectedInspections
        +bool finalInspection
        +size_t openNonconformances
        +size_t minorNonconformances
        +string[] blockers
        +string[] warnings
        +messageArgs() string[]
    }
    class ProductionLedger {
        <<static>>
        +operationTotals(confirmations, operationId) Quantities
        +orderTotals(operations) Quantities
        +exceedsPlan(planned, confirmed, add, tolerance%) bool
        +oee(plannedMin, downtimeMin, idealRate, total, good) Oee
    }
    class Oee {
        +double availability
        +double performance
        +double quality
        +double oee
    }
    class Genealogy {
        +Batch[] batches
        +MaterialConsumption[] consumptions
        +whereFrom(batchId) GenealogyNode[]
        +whereUsed(batchId) GenealogyNode[]
    }
    class GenealogyNode {
        +string batchId
        +string batchNumber
        +string materialId
        +string productionOrderId
        +double quantity
        +int level
    }
    class Validator {
        <<validateEntity!T>>
        Required · Range · Code · DateValue · DateTimeValue
        isOperationNumber · entity-specific checks
    }
    class LifecycleStamps {
        <<applyLifecycleStamps!T>>
        releasedBy/At · startedBy/At · completedBy/At
        postedBy/At · inspectedBy/At · decisionBy/At
        dispositionBy/At · closedBy/At
    }
    CompletionGate ..> CompletionReadiness
    ProductionLedger ..> Oee
    Genealogy ..> GenealogyNode
```

Business rules for scrap in the gate: `scrapPercent = scrap / (max(confirmed, planned) + scrap)`, compared against the material's `scrapAllowancePercent`. Using the larger of confirmed and planned keeps an order in process from showing a misleading 100 % scrap rate.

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
        +call(Principal, T before, T after)
    }
    class EntityDerivation~T~ {
        <<delegate>>
        +call(Principal, T before, ref T after)
    }
    class ManageEntitiesUseCase~T~ {
        +addRule(EntityRule~T~)
        +addDerivation(EntityDerivation~T~)
    }
    class ProductionOperationsUseCase {
        +OperationsPolicy settings
        +readiness(Principal, id) CompletionReadiness
        +evaluate(ProductionOrder) CompletionReadiness
        +genealogy(Principal, batchId) Json
        +performance(tenant, day) Json
        +uniqueRule~T~(field, scope)
        +orderRule() · operationRule() · confirmationRule() · consumptionRule()
        +unitDerivation~T~() · orderDerivation() · operationDerivation()
        +confirmationDerivation() · consumptionDerivation() · inspectionDerivation()
        +nonconformanceDerivation() · downtimeDerivation()
        +createDefaultOperation(ProductionOrder)
        +operationStarted(Operation) · operationChanged(Operation)
        +postConfirmation(ProductionConfirmation)
        +postConsumption(MaterialConsumption, reversal)
        +createOutputBatch(ProductionOrder)
        +postRejection(QualityInspection)
    }
    class OperationsPolicy {
        +double underdeliveryTolerance = 0
        +double overconfirmationTolerance = 10
        +bool autoCreateOperations = true
        +bool createOutputBatch = true
        +bool autoNonconformance = true
    }
    class ProductionSources {
        10 repositories
    }
    class OverviewUseCase {
        +overview(Principal) Json
    }
    class EntityController~T~
    class WebController
    class DocumentRepository~T~
    ManageEntitiesUseCase ..|> IManageEntities
    ManageEntitiesUseCase --> IRepository
    ManageEntitiesUseCase --> IEventPublisher
    ManageEntitiesUseCase o-- EntityRule
    ManageEntitiesUseCase o-- EntityDerivation
    ProductionOperationsUseCase --> OperationsPolicy
    ProductionOperationsUseCase --> ProductionSources
    ProductionOperationsUseCase --> ProductionLedger
    ProductionOperationsUseCase --> CompletionGate
    ProductionOperationsUseCase --> Genealogy
    ProductionSources --> IRepository
    ProductionOperationsUseCase ..> EntityRule : provides
    ProductionOperationsUseCase ..> EntityDerivation : provides
    OverviewUseCase --> ProductionOperationsUseCase
    IEventPublisher ..> DomainEvent
    EntityController --> IManageEntities
    WebController --> IManageEntities
    WebController --> OverviewUseCase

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

The container (`infrastructure/container.d`) registers these rules and derivations:

| Registered | On |
|------------|----|
| `uniqueRule` | work centers (code), materials (number), orders (number), operations (number per order), batches (number per material) |
| `orderRule` | production orders: material not blocked or discontinued at release; completion gate at completion |
| `operationRule` | operations: no new operations on locked orders; start needs a released order and an active work center |
| `confirmationRule` | confirmations: active operation, released order, available work center, over-confirmation tolerance |
| `consumptionRule` | consumptions: released, unexpired batch with enough quantity; not the order's own output |
| `unitDerivation` | every entity with a `materialId` and a `unit` |
| specific derivations | orders (keep rolled-up quantities), operations, confirmations (order, work center), consumptions (material), inspections (material, within tolerance), nonconformances, downtimes (start, end, duration) |

Derivations are skipped for sealed objects. The container also subscribes the posting handlers to the event bus (section 4.5).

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

The web UI (`/ui/login`) calls the same `AuthenticationUseCase` and keeps the token in a server-side session.

### 4.2 Release and execution: operation start and confirmation

```mermaid
sequenceDiagram
    actor S as Supervisor
    actor O as Operator
    participant C as EntityController
    participant M as ManageEntitiesUseCase
    participant PO as ProductionOperationsUseCase
    participant B as InProcessEventBus
    participant G as IIntegrationGateway

    S->>C: PUT production-orders/PO-1005 {status: released}
    C->>M: update
    M->>M: StatusPolicy.check (Approve for released)
    M->>PO: orderRule (material active)
    M->>B: production-orders.updated (entered released)
    B->>PO: createDefaultOperation → operation 0010 (queued)

    O->>C: PUT operations/{id} {status: active}
    C->>M: update
    M->>PO: operationRule (order released, work center active)
    M->>B: operations.updated (entered active)
    B->>PO: operationStarted → order inProcess, actualStart

    O->>C: POST production-confirmations {operationId, yield 40, final}
    C->>M: create
    M->>PO: confirmationDerivation (order, work center, unit)
    M->>PO: confirmationRule (active operation, tolerance)
    M->>B: production-confirmations.created (posted)
    B->>PO: postConfirmation → ProductionLedger roll-up
    PO->>PO: operation totals, final → operation completed
    PO->>PO: order totals (yield of last operation, scrap of all)
    B->>G: s4-production-confirmation
```

### 4.3 Material consumption and completion with the completion gate

```mermaid
sequenceDiagram
    actor O as Operator
    participant M as ManageEntitiesUseCase
    participant PO as ProductionOperationsUseCase
    participant CG as CompletionGate
    participant B as InProcessEventBus
    participant G as IIntegrationGateway

    O->>M: POST material-consumptions {order, batch, qty}
    M->>PO: consumptionRule (batch released, not expired, enough quantity, not own output)
    M->>B: material-consumptions.created (posted)
    B->>PO: postConsumption → batch quantity − qty (0 → consumed)
    B->>G: s4-goods-issue

    O->>M: PUT production-orders/{id} {status: completed}
    M->>PO: orderRule
    PO->>CG: evaluate(order, operations, inspections, nonconformances, scrapAllowance)
    alt blockers
        CG-->>PO: ready = false, blockers
        PO-->>M: MesException 409 error.completionGate + field details
    else ready
        M->>B: production-orders.updated (entered completed)
        B->>PO: createOutputBatch (qualityHold, batch no. = order no., expiry from shelf life)
        B->>G: s4-goods-receipt
    end
```

### 4.4 Quality: usage decision and nonconformance

```mermaid
sequenceDiagram
    actor O as Operator
    actor S as Supervisor
    participant M as ManageEntitiesUseCase
    participant PO as ProductionOperationsUseCase
    participant B as InProcessEventBus
    participant G as IIntegrationGateway

    O->>M: PUT quality-inspections/{id} {measuredValue, status: recorded}
    M->>PO: inspectionDerivation → withinTolerance, materialId
    M->>M: stamps inspectedBy / inspectedAt
    S->>M: PUT quality-inspections/{id} {status: rejected}
    M->>M: StatusPolicy (Approve for usage decision), decisionBy / decisionAt
    M->>B: quality-inspections.updated (entered rejected)
    B->>PO: postRejection
    PO->>PO: batch → blocked (blockReason)
    PO->>PO: nonconformance (major, open) per inspection
    B->>G: s4-quality-notification
    S->>M: PUT nonconformances/{id} {disposition: rework, status: dispositioned}
```

### 4.5 Integration events

```mermaid
flowchart LR
    subgraph bus["InProcessEventBus (synchronous)"]
        po["production-orders.*"]
        op["operations.*"]
        cf["production-confirmations.*"]
        mc["material-consumptions.*"]
        qi["quality-inspections.*"]
    end
    po -- "entered released" --> d1["createDefaultOperation"]
    po -- "entered completed" --> d2["createOutputBatch"] & s1(["s4-goods-receipt"])
    op -- "entered active" --> d3["operationStarted"]
    op -- "other changes, deleted" --> d4["operationChanged"]
    cf -- "entered posted / reversed, deleted" --> d5["postConfirmation"]
    cf -- "entered posted / reversed" --> s2(["s4-production-confirmation"])
    mc -- "entered posted / reversed, deleted" --> d6["postConsumption"]
    mc -- "entered posted / reversed" --> s3(["s4-goods-issue"])
    qi -- "entered rejected" --> d7["postRejection"] & s4(["s4-quality-notification"])
```

Handlers react to `enteredStatus(x)` only, so re-saving an object in the same status triggers nothing. The event bus is synchronous: system postings are complete when the HTTP response returns.

### 4.6 Request through the approuter (SAP BTP)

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

Transitions marked *(Approve)* need the Approve scope. Terminal states are sealed: saving a sealed object with changes fails with `error.immutable`; saving it unchanged is accepted.

### 5.1 Production order

```mermaid
stateDiagram-v2
    [*] --> created
    created --> released : release (Approve)
    created --> cancelled
    released --> inProcess : first operation started
    released --> onHold
    released --> created : undo release
    released --> cancelled
    inProcess --> onHold : hold (reason)
    onHold --> inProcess : resume
    onHold --> released
    onHold --> cancelled
    inProcess --> completed : completion gate passed
    completed --> closed : close (Approve)
    closed --> [*]
    cancelled --> [*]
```

### 5.2 Operation

```mermaid
stateDiagram-v2
    [*] --> queued
    queued --> active : start (released order, active work center)
    queued --> cancelled
    active --> onHold
    onHold --> active
    onHold --> cancelled
    active --> completed : final confirmation or complete
    completed --> [*]
    cancelled --> [*]
```

### 5.3 Quality inspection

```mermaid
stateDiagram-v2
    [*] --> planned
    planned --> inInspection
    planned --> recorded
    planned --> cancelled
    inInspection --> recorded : record result
    inInspection --> planned
    inInspection --> cancelled
    recorded --> inInspection : re-measure
    recorded --> accepted : usage decision (Approve)
    recorded --> rejected : usage decision (Approve)
    accepted --> [*]
    rejected --> [*] : batch blocked, nonconformance opened
    cancelled --> [*]
```

### 5.4 Nonconformance

```mermaid
stateDiagram-v2
    [*] --> open
    open --> underReview
    open --> dispositioned : (Approve)
    open --> cancelled
    underReview --> dispositioned : disposition (Approve)
    underReview --> open
    underReview --> cancelled
    dispositioned --> closed
    dispositioned --> underReview
    closed --> [*]
    cancelled --> [*]
```

### 5.5 Postings and downtimes

```mermaid
stateDiagram-v2
    state "Confirmation / consumption" as P {
        [*] --> posted
        posted --> reversed : reverse (Approve, reason)
        reversed --> [*]
    }
    state "Downtime" as D {
        [*] --> open
        open --> closed : end (duration derived)
        closed --> [*]
    }
```

Batches (*qualityHold, released, blocked, consumed*) move freely between their states, but setting *released* needs the Approve scope; the system sets *consumed* when the quantity reaches zero (terminal for users; a reversed consumption returns the batch to *released*). Work centers (*active, maintenance, blocked, retired*) and materials (*active, blocked, discontinued*) move freely between their states; `retired` and `discontinued` are terminal. A work center that is not active (maintenance, blocked, retired) rejects operation starts and confirmations.

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart LR
    Component["Component.js<br/>models, route guard, unauthorized handling"]
    subgraph views["view / controller"]
        App["App (ShellBar, notifications, user menu)"]
        Login
        Launchpad["Launchpad (shop floor monitor: attention strips,<br/>orders due with readiness, OEE / confirmations /<br/>first pass yield / in-process KPIs, grouped tiles)"]
        List["EntityList (list report, deep-link filters,<br/>units, minutes, percentages, scrap highlighting)"]
        Detail["EntityDetail (object page, quick actions with reasons,<br/>completion gate panel, genealogy panel, related objects)"]
        Users["Users (IAM, roles, audit)"]
        Help["Help (23 topics, context help)"]
    end
    subgraph model
        api["api.js (fetch, JWT, CSRF, mock)"]
        session["session.js (token, scopes, refresh)"]
        attention["attention.js (8 exception types for launchpad and notifications)"]
        formatter["formatter.js (per-enum value states, units, minutes, percent)"]
        mock["mockServer.js + localService/"]
    end
    i18n["i18n en / de"]
    Component --> App
    Component --> session
    App --> Launchpad & List & Detail & Users & Help & Login
    App & Launchpad --> attention
    List & Detail -->|"$metadata drives columns, forms and related sections"| api
    Detail -->|"production-orders/{id}/readiness<br/>batches/{id}/genealogy"| api
    Launchpad -->|overview| api
    session --> api
    api -.mock=true.-> mock
    views --> i18n
```

## 7. Server-side web UI (tabler.io, htmx)

```mermaid
flowchart LR
    browser["Browser"] -->|"GET /ui/..., htmx partials"| wc["WebController"]
    wc --> sess["session (mes.session cookie, JWT, CSRF, language)"]
    wc --> tr["WebPage translator<br/>MessageCatalogs: ui + messages, en / de"]
    wc --> uc["ManageEntitiesUseCase!T · OverviewUseCase · AuthenticationUseCase"]
    wc --> views["views/*.dt<br/>layout · dashboard · list · list_rows · form · help · login · error"]
```

## 8. Deployment diagram

```mermaid
flowchart TB
    browser["Browser<br/>Fiori 3 app or /ui web UI"]
    subgraph local["Local / container / Kubernetes"]
        be1["uim-mes-platform-service :8132<br/>serves /api, /ui and ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml)"]
        ar["mes-approuter<br/>approuter.nodejs + resources/ (Fiori)"]
        be2["mes-backend<br/>binary_buildpack"]
        xs[["mes-xsuaa"]]
        db[("mes-db<br/>postgresql-db")]
        ext["SAP S/4HANA<br/>(destinations)"]
        ar -->|destination mes-backend, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        be2 --> db
        be2 -.IIntegrationGateway.-> ext
    end
    browser --> be1
    browser --> ar
```
