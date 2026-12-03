# Extended Warehouse Management Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/ewm/` and `frontend/`.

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
        config["configuration<br/>AppConfig · OperationsConfig · MessageCatalogs · SystemClock · seed"]
        security["security<br/>JWT · PBKDF2 · JwtTokenService · MemoryAuditLog"]
        misc["logging · monitoring · clients (LoggingIntegrationGateway) · workers (InProcessEventBus)"]
        container["container (composition root, rule, derivation and posting wiring)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · WarehouseOperationsUseCase<br/>AuthenticationUseCase · ManageUsersUseCase · OverviewUseCase"]
        appsvc["services<br/>requireScope · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views · readinessView"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T"]
        p_out["repositories · storages · services · messaging · gateways (driven)"]
    end
    subgraph domain["domain"]
        entities["entities + annotations"]
        dsvc["services<br/>validateEntity · StatusPolicy · StockLedger · GoodsIssueGate · applyLifecycleStamps"]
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
```

## 2. Domain class diagram

Every business entity mixes in `EntityKey` (`id`, `tenantId`) and `AuditTrail` (`createdBy`, `modifiedBy`, `createdAt`, `modifiedAt`). Both are `@System` fields that clients cannot set. The annotations are:

- `@Required`
- `@Column` (list column)
- `@Ref(set)`
- `@Range(min, max)`
- `@Code(n)`
- `@DateValue`, `@DateTimeValue`
- `@LongText`
- `@System` (set by the service only)

```mermaid
classDiagram
    direction LR
    class Warehouse {
        +string warehouseNumber «Required, 4 chars»
        +string name «Required»
        +string plant
        +string street
        +string city
        +string country «Code 2»
        +string timeZone
        +string manager
        +string description
        +WarehouseStatus status
    }
    class StorageBin {
        +string binCode «Required, unique per warehouse»
        +string warehouseId «Ref»
        +string storageType
        +string storageSection
        +string aisle / stack / level
        +BinCategory category
        +double maxQuantity «0 = unlimited»
        +double maxWeightKg
        +BinStatus status
        +string blockReason
        +date lastCountDate
    }
    class Product {
        +string productNumber «Required, unique»
        +string name «Required»
        +string productGroup
        +string baseUnit «Required»
        +double grossWeightKg
        +bool batchManaged
        +bool hazardous
        +long shelfLifeDays
        +string putawayStorageType
        +ProductStatus status
    }
    class StockItem {
        <<quant>>
        +string warehouseId «Ref»
        +string storageBinId «Ref»
        +string productId «Ref»
        +string batch
        +double quantity
        +string unit «derived»
        +StockStatus status
        +string handlingUnitId «Ref»
        +date goodsReceiptDate
        +date bestBeforeDate
    }
    class HandlingUnit {
        +string huNumber «Required»
        +string warehouseId «Ref»
        +string storageBinId «Ref»
        +string packagingMaterial
        +string inboundDeliveryId «Ref»
        +string outboundDeliveryId «Ref»
        +double grossWeightKg
        +double maxWeightKg
        +HandlingUnitStatus status
    }
    class InboundDelivery {
        +string deliveryNumber «Required»
        +string warehouseId «Ref»
        +string supplier
        +string purchaseOrder
        +string productId «Ref»
        +string batch
        +double expectedQuantity
        +double receivedQuantity
        +string unit «derived»
        +date expectedDate
        +string doorBinId «Ref»
        +string carrier
        +InboundStatus status
        +string goodsReceiptBy «stamp»
        +datetime goodsReceiptAt «stamp»
    }
    class OutboundDelivery {
        +string deliveryNumber «Required»
        +string warehouseId «Ref»
        +string customer
        +string salesOrder
        +string productId «Ref»
        +double requestedQuantity
        +double pickedQuantity «posted»
        +string unit «derived»
        +date plannedGoodsIssueDate
        +string route
        +string stagingBinId «Ref»
        +Priority priority
        +OutboundStatus status
        +string goodsIssueBy «stamp»
        +datetime goodsIssueAt «stamp»
    }
    class WarehouseTask {
        +string warehouseId «Ref»
        +ProcessType processType
        +string productId «Ref»
        +string batch
        +double quantity
        +string unit «derived»
        +string sourceBinId «Ref»
        +string destinationBinId «Ref»
        +string handlingUnitId «Ref»
        +string inboundDeliveryId «Ref»
        +string outboundDeliveryId «Ref»
        +string resourceId «Ref»
        +string queue
        +Priority priority
        +TaskStatus status
        +double confirmedQuantity
        +string confirmedBy «stamp»
        +datetime confirmedAt «stamp»
    }
    class Resource {
        +string name «Required»
        +string warehouseId «Ref»
        +ResourceType resourceType
        +string queue
        +string qualification
        +string assignedUser
        +ResourceStatus status
    }
    class PhysicalInventory {
        +string warehouseId «Ref»
        +string storageBinId «Ref»
        +string productId «Ref»
        +string batch
        +double bookQuantity «System, derived»
        +double countedQuantity
        +string unit «derived»
        +date plannedDate
        +string counter
        +string differenceReason
        +CountStatus status
        +string countedBy / postedBy «stamp»
        +datetime countedAt / postedAt «stamp»
    }

    Warehouse "1" *-- "*" StorageBin
    Warehouse "1" o-- "*" Resource
    StorageBin "1" o-- "*" StockItem : holds
    Product "1" <-- "*" StockItem
    HandlingUnit "0..1" o-- "*" StockItem : packs
    StorageBin "0..1" <-- "*" HandlingUnit
    InboundDelivery "1" <-- "*" WarehouseTask : putaway
    OutboundDelivery "1" <-- "*" WarehouseTask : picking
    StorageBin <-- WarehouseTask : source / destination
    Resource "0..1" <-- "*" WarehouseTask : executes
    OutboundDelivery "0..1" <-- "*" HandlingUnit : packed for
    InboundDelivery --> StorageBin : door
    OutboundDelivery --> StorageBin : staging
    PhysicalInventory --> StorageBin
    PhysicalInventory --> Product
```

All references stay within one tenant and, for bins, within one warehouse (`binWarehouseRule`).

### Enumerations and security

Role templates grant scopes:

| Role | Scopes |
|------|--------|
| Viewer | Display |
| WarehouseClerk | Display, Edit |
| ShiftSupervisor | Display, Edit, Approve |
| Administrator | Display, Edit, Approve, Admin |

```mermaid
classDiagram
    class WarehouseStatus {
        <<enumeration>>
        planned
        active
        blocked
        closed
    }
    class BinStatus {
        <<enumeration>>
        available
        blockedPutaway
        blockedRemoval
        blocked
        inactive
    }
    class BinCategory {
        <<enumeration>>
        rack
        bulk
        fixedBin
        staging
        door
    }
    class StockStatus {
        <<enumeration>>
        unrestricted
        qualityInspection
        blocked
        inTransit
    }
    class HandlingUnitStatus {
        <<enumeration>>
        created
        packed
        stored
        loaded
        shipped
    }
    class ProcessType {
        <<enumeration>>
        putaway
        picking
        replenishment
        internalMove
    }
    class ResourceStatus {
        <<enumeration>>
        available
        busy
        offline
        maintenance
    }
    class ResourceType {
        <<enumeration>>
        worker
        forklift
        reachTruck
        pickingCart
        conveyor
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
        WarehouseClerk
        ShiftSupervisor
        Administrator
    }
    class Principal {
        +string userId
        +string username
        +string displayName
        +string tenantId
        +string[] roles
        +Scope[] scopes
        +string tokenId
        +long expiresAt
        +has(Scope) bool
    }
    class User {
        +string username «unique»
        +string displayName
        +string email
        +string language
        +string[] roles
        +bool active
        +string passwordHash «PBKDF2-SHA256»
        +long failedLogins
        +datetime lockedUntil
        +datetime lastLoginAt
        +datetime passwordChangedAt
    }
    Role ..> Scope : scopesOf()
    Principal --> Role
    Principal --> Scope
    User --> Role
```

Other enumerations: `InboundStatus`, `OutboundStatus`, `TaskStatus` and `CountStatus` (section 5), `ProductStatus` (active, blocked, discontinued) and `Priority` (low, medium, high, urgent).

### Domain services

```mermaid
classDiagram
    class validateEntity~T~ {
        <<function>>
        +FieldError[] validateEntity(T value)
        Required · Range · Code · DateValue · warehouse number (4 × A-Z/0-9)
        HU weight ≤ max weight · received quantity at goods receipt · picked ≤ requested
        task quantity > 0, bins per process type, source ≠ destination, confirmed ≤ quantity
        difference reason for posted counts with a difference
    }
    class StatusPolicy {
        +allowed(InboundStatus, InboundStatus) bool
        +allowed(OutboundStatus, OutboundStatus) bool
        +allowed(TaskStatus, TaskStatus) bool
        +allowed(CountStatus, CountStatus) bool
        +isTerminal(E) bool
        +needsApproval(E) bool
        +check(T before, T after, Principal actor)
        +checkInitial(T value, Principal actor)
    }
    class StockLedger {
        +movesOf(WarehouseTask)$ StockMove[]
        +available(StockItem[], bin, product, batch)$ double
        +binQuantity(StockItem[], bin)$ double
        +fits(StorageBin, current, add)$ bool
        +putawayAllowed(StorageBin)$ bool
        +removalAllowed(StorageBin)$ bool
        +putawayBin(StorageBin[], StockItem[], Product, quantity)$ string
        +removalProposals(StorageBin[], StockItem[], product, quantity)$ RemovalProposal[]
    }
    class StockMove {
        <<value object>>
        +string binId
        +double delta
    }
    class RemovalProposal {
        <<value object>>
        +string binId
        +string batch
        +double quantity
    }
    class GoodsIssueGate {
        +bool allowPartial
        +evaluate(OutboundDelivery, WarehouseTask[], HandlingUnit[]) GoodsIssueReadiness
    }
    class GoodsIssueReadiness {
        <<value object>>
        +double requested
        +double picked
        +double pickedPercent
        +long tasks
        +long openTasks
        +long handlingUnits
        +long unpackedHandlingUnits
        +bool allowPartial
        +string[] blockers
        +string[] warnings
        +bool ready
    }
    class applyLifecycleStamps~T~ {
        <<function>>
        +applyLifecycleStamps(ref T item, T before, Principal actor, string nowIso)
    }
    class EwmException {
        +ErrorKind kind
        +string messageKey
        +string[] args
        +FieldError[] fieldErrors
    }
    StockLedger ..> StockMove : creates
    StockLedger ..> RemovalProposal : creates
    GoodsIssueGate ..> GoodsIssueReadiness : creates
    EwmException <|-- ValidationException
    EwmException <|-- NotFoundException
    EwmException <|-- ConflictException
    EwmException <|-- AuthenticationException
    EwmException <|-- AccessDeniedException
    EwmException <|-- AccountLockedException
    EwmException <|-- StorageUnavailableException
```

The goods issue gate has these blockers:

| Blocker | Condition |
|---------|-----------|
| `gate.openTasks` | Some tasks of the delivery are not confirmed. |
| `gate.notPicked` | Nothing has been picked. |
| `gate.underPicked` | Less than the requested quantity has been picked, and partial goods issue is off. |
| `gate.unpackedHandlingUnits` | Handling units of the delivery are still `created`. |

It has two warnings:

| Warning | Condition |
|---------|-----------|
| `gate.partialPick` | Less than the requested quantity has been picked, and partial goods issue is on. |
| `gate.noHandlingUnits` | No handling units are assigned to the delivery. |

The putaway strategy considers rack, bulk and fixed bins:

- They must accept putaway and fit the quantity.
- If the product has a preferred storage type, only bins of that type qualify.
- Bins that already hold the product come first, then empty bins, each in bin code order.

The removal strategy is FIFO over unrestricted quants. It takes the oldest goods receipt date first and skips door and staging bins.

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
    class EntityDerivation~T~ {
        <<delegate>>
        (Principal, T before, ref T after)
    }
    class ManageEntitiesUseCase~T~ {
        +addRule(EntityRule~T~)
        +addDerivation(EntityDerivation~T~)
    }
    class WarehouseOperationsUseCase {
        +OperationsPolicy policy
        +readiness(Principal, id) GoodsIssueReadiness
        +evaluate(OutboundDelivery) GoodsIssueReadiness
        +warehouseRule~T~() · uniqueRule~T~() · binWarehouseRule~T~()
        +stockRule() · taskRule() · inboundRule() · outboundRule()
        +unitDerivation~T~() · bookQuantityDerivation()
        +postGoodsReceipt(InboundDelivery)
        +createPickingTasks(OutboundDelivery)
        +postTaskConfirmation(WarehouseTask)
        +postGoodsIssue(OutboundDelivery)
        +postInventoryCount(PhysicalInventory)
    }
    class OperationsPolicy {
        +double overdeliveryTolerance = 10
        +bool allowPartialGoodsIssue = false
        +bool autoCreateTasks = true
    }
    class OverviewUseCase {
        +overview(Principal) Json
    }
    class EntityController~T~
    class DocumentRepository~T~
    ManageEntitiesUseCase ..|> IManageEntities
    ManageEntitiesUseCase --> IRepository
    ManageEntitiesUseCase --> IEventPublisher
    ManageEntitiesUseCase o-- EntityRule
    ManageEntitiesUseCase o-- EntityDerivation
    WarehouseOperationsUseCase --> OperationsPolicy
    WarehouseOperationsUseCase --> StockLedger
    WarehouseOperationsUseCase --> GoodsIssueGate
    WarehouseOperationsUseCase --> IRepository
    WarehouseOperationsUseCase ..> EntityRule : provides
    WarehouseOperationsUseCase ..> EntityDerivation : provides
    OverviewUseCase --> WarehouseOperationsUseCase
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

The container (`infrastructure/container.d`) registers these rules and derivations:

| Registered | On |
|------------|----|
| `warehouseRule` | every entity with a `warehouseId` |
| `unitDerivation` | every entity with a `productId` and a `unit` |
| `uniqueRule` | warehouses, products and storage bins |
| `binWarehouseRule` | stock items, handling units, deliveries, tasks and counts |
| specific rules | stock items, deliveries and tasks |
| `bookQuantityDerivation` | physical inventory |

It also subscribes the posting handlers to the event bus (section 4.5).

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

### 4.2 Inbound: goods receipt and putaway

```mermaid
sequenceDiagram
    actor C as Warehouse Clerk
    participant UC as ManageEntitiesUseCase!InboundDelivery
    participant O as WarehouseOperationsUseCase
    participant L as StockLedger
    participant E as InProcessEventBus
    participant T as ManageEntitiesUseCase!WarehouseTask
    participant GW as IIntegrationGateway

    C->>UC: PATCH inbound-deliveries/{id} {status: received, receivedQuantity: 40}
    UC->>UC: StatusPolicy.check(unloading → received)
    UC->>UC: validate (received quantity > 0), stamp goodsReceiptBy/At
    UC->>O: inboundRule: received ≤ expected × (1 + tolerance)
    UC->>UC: save
    UC->>E: publish inbound-deliveries.updated (entered received)
    E->>O: postGoodsReceipt(delivery)
    O->>O: postMove(+40 into door bin, best-before from shelf life)
    O->>L: putawayBin(bins, stock, product, 40)
    L-->>O: BIN-0102 (consolidation, storage type, capacity)
    O->>O: create WarehouseTask putaway door → BIN-0102 (open)
    E->>GW: trigger("s4-goods-receipt")
    Note over C,T: later
    C->>T: PATCH warehouse-tasks/{id} {status: confirmed}
    T->>O: taskRule: bins allow removal / putaway, stock available, capacity
    T->>E: publish warehouse-tasks.updated (entered confirmed)
    E->>O: postTaskConfirmation(task)
    O->>L: movesOf(task) → −40 door, +40 BIN-0102
    O->>O: last putaway task confirmed → delivery putawayCompleted
```

### 4.3 Outbound: picking, goods issue gate and goods issue

```mermaid
sequenceDiagram
    actor S as Shift Supervisor
    participant UI as Object page (outbound delivery)
    participant UC as ManageEntitiesUseCase!OutboundDelivery
    participant SP as StatusPolicy
    participant O as WarehouseOperationsUseCase
    participant G as GoodsIssueGate
    participant E as InProcessEventBus

    S->>UI: Start Picking
    UI->>UC: PATCH {status: picking}
    UC->>E: outbound-deliveries.updated (entered picking)
    E->>O: createPickingTasks: StockLedger.removalProposals (FIFO) → tasks bin → staging
    Note over S,E: clerks confirm the picking tasks: pickedQuantity grows, status → picked
    S->>UI: Post Goods Issue
    UI->>UC: PATCH {status: goodsIssued}
    UC->>SP: check(loaded → goodsIssued, actor)
    SP-->>UC: ok (Approve scope present)
    UC->>O: outboundRule(actor, before, after)
    O->>O: collect tasks and handling units of the delivery
    O->>G: evaluate(delivery, tasks, handlingUnits)
    alt gate not passed
        G-->>O: blockers (gate.openTasks, gate.underPicked, ...)
        O-->>UC: EwmException conflict error.goodsIssueGate + details
        UC-->>UI: 409 localized message with one detail per blocker
    else gate passed
        UC->>UC: stamp goodsIssueBy/At, save
        UC->>E: outbound-deliveries.updated (entered goodsIssued)
        E->>O: postGoodsIssue: −picked from staging bin, HUs → shipped
        UC-->>UI: 200 delivery
        UI->>UC: GET outbound-deliveries/{id}/readiness (refresh panel)
    end
```

### 4.4 Physical inventory

```mermaid
sequenceDiagram
    actor C as Warehouse Clerk
    actor S as Shift Supervisor
    participant UC as ManageEntitiesUseCase!PhysicalInventory
    participant O as WarehouseOperationsUseCase
    participant E as InProcessEventBus
    C->>UC: POST physical-inventories {bin, product}
    UC->>O: bookQuantityDerivation → bookQuantity = stock in bin
    C->>UC: PATCH {status: counted, countedQuantity}
    UC->>UC: stamp countedBy/At
    S->>UC: PATCH {status: posted, differenceReason}
    UC->>UC: StatusPolicy: Approve scope; validator: reason if counted ≠ book
    UC->>E: physical-inventories.updated (entered posted)
    E->>O: postInventoryCount: postMove(counted − book)
    Note over UC: posted document is sealed (error.immutable)
```

### 4.5 Integration events

```mermaid
sequenceDiagram
    participant UC as ManageEntitiesUseCase
    participant E as InProcessEventBus
    participant H as Handlers (container.wireIntegrations)
    participant O as WarehouseOperationsUseCase
    participant GW as IIntegrationGateway
    UC->>E: inbound-deliveries.updated (entered received)
    E->>H: handler
    H->>O: postGoodsReceipt
    H->>GW: trigger("s4-goods-receipt")
    UC->>E: outbound-deliveries.updated (entered picking)
    H->>O: createPickingTasks
    UC->>E: outbound-deliveries.updated (entered goodsIssued)
    H->>O: postGoodsIssue
    H->>GW: trigger("s4-goods-issue")
    UC->>E: warehouse-tasks.updated (entered confirmed)
    H->>O: postTaskConfirmation
    UC->>E: physical-inventories.updated (entered posted)
    H->>O: postInventoryCount
    H->>GW: trigger("s4-inventory-difference") if counted ≠ book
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

### 5.1 Inbound delivery

```mermaid
stateDiagram-v2
    [*] --> planned
    planned --> arrived : Arrived at Door
    planned --> cancelled
    arrived --> unloading : Start Unloading
    arrived --> planned
    arrived --> cancelled
    unloading --> received : Post Goods Receipt (door stock + putaway tasks)
    unloading --> arrived
    received --> putawayCompleted : last putaway task confirmed
    putawayCompleted --> [*]
    cancelled --> [*]
```

### 5.2 Outbound delivery

```mermaid
stateDiagram-v2
    [*] --> created
    created --> picking : Start Picking (FIFO picking tasks)
    created --> cancelled
    picking --> picked : all picked (task confirmations)
    picking --> created
    picking --> cancelled
    picked --> packed : Pack
    picked --> loaded : Load (loose goods)
    picked --> picking
    picked --> cancelled
    packed --> loaded : Load
    packed --> picked
    loaded --> goodsIssued : Post Goods Issue (Approve + goods issue gate)
    loaded --> packed
    goodsIssued --> [*]
    cancelled --> [*]
```

### 5.3 Warehouse task

```mermaid
stateDiagram-v2
    [*] --> open
    open --> inProcess : Start
    open --> confirmed : Confirm (one-step)
    open --> cancelled
    inProcess --> confirmed : Confirm (stock movement)
    inProcess --> open
    inProcess --> cancelled
    confirmed --> [*]
    cancelled --> [*]
```

### 5.4 Physical inventory

```mermaid
stateDiagram-v2
    [*] --> planned
    planned --> counted : Enter Count
    planned --> cancelled
    counted --> posted : Post Difference (Approve scope)
    counted --> planned : Recount
    counted --> cancelled
    posted --> [*]
    cancelled --> [*]
```

Confirmed or cancelled tasks and posted or cancelled counts are sealed. Saving one with changes fails with `error.immutable`; saving it unchanged is accepted.

Warehouses, bins, products, stock, handling units and resources move freely between their states. The terminal states are `closed` (warehouse), `discontinued` (product) and `shipped` (handling unit). Objects of a `blocked` or `closed` warehouse are frozen.

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart LR
    Component["Component.js<br/>models, route guard, unauthorized handling"]
    subgraph views["view / controller"]
        App["App (ShellBar, notifications, user menu)"]
        Login
        Launchpad["Launchpad (warehouse monitor: attention strips,<br/>outbound deliveries due with gate, occupancy /<br/>throughput / stock KPIs, grouped tiles)"]
        List["EntityList (list report, deep-link filters,<br/>units, weights and stock-status highlighting)"]
        Detail["EntityDetail (object page, quick actions,<br/>goods issue gate panel, related objects)"]
        Users["Users (IAM, roles, audit)"]
        Help["Help (22 topics, context help)"]
    end
    subgraph model
        api["api.js (fetch, JWT, CSRF, mock)"]
        session["session.js (token, scopes, refresh)"]
        attention["attention.js (exception list for launchpad and notifications)"]
        formatter["formatter.js (per-enum value states, units, occupancy)"]
        mock["mockServer.js + localService/"]
    end
    i18n["i18n en / de"]
    Component --> App
    Component --> session
    App --> Launchpad & List & Detail & Users & Help & Login
    App & Launchpad --> attention
    List & Detail -->|"$metadata drives columns, forms and related sections"| api
    Detail -->|"outbound-deliveries/{id}/readiness"| api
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
        be1["uim-ewm-platform-service :8132<br/>serves /api + ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml)"]
        ar["ewm-approuter<br/>approuter.nodejs + resources/ (Fiori)"]
        be2["ewm-backend<br/>binary_buildpack"]
        xs[["ewm-xsuaa"]]
        db[("ewm-db<br/>postgresql-db")]
        ext["SAP S/4HANA<br/>(destinations)"]
        ar -->|destination ewm-backend-api, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        be2 --> db
        be2 -.IIntegrationGateway.-> ext
    end
    browser --> be1
    browser --> ar
```
