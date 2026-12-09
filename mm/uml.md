# Materials Management Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/mm/` and `frontend/`.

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
        config["configuration<br/>AppConfig · ProcurementConfig · MessageCatalogs (messages + ui) · SystemClock · ids · seed"]
        security["security<br/>JWT (HS256, RS256) · PBKDF2 · JwtTokenService · MemoryAuditLog"]
        misc["logging · monitoring (RequestMetrics) · clients (LoggingIntegrationGateway) · workers (InProcessEventBus, housekeeping)"]
        container["container (composition root: rules, derivations, event subscriptions)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · ProcurementOperationsUseCase · GlobalSearchUseCase<br/>AuthenticationUseCase (sign-in, profile) · ManageUsersUseCase · OverviewUseCase (overview, notifications)"]
        appsvc["services<br/>requireScope · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T · ListQuery · Page!T"]
        p_out["repositories · storages · services · messaging · gateways (driven)"]
    end
    subgraph domain["domain"]
        entities["entities + annotations"]
        dsvc["services<br/>validateEntity · StatusPolicy · InventoryLedger · applyLifecycleStamps"]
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

Every entity mixes in `EntityKey` (`id`, `tenantId`) and `AuditTrail` (`createdBy/At`, `modifiedBy/At`) and declares `entitySet`, `collection` and `icon`. Annotations: `@Required`, `@Column`, `@System` (maintained by the service), `@Ref(set)`, `@Range`, `@Code(n)`, `@DateValue`, `@DateTimeValue`, `@LongText`.

```mermaid
classDiagram
    direction LR
    class Plant {
        +plantCode : string «Required, Column»
        +name : string
        +companyCode, country, city, purchasingOrg
        +status : PlantStatus
    }
    class StorageLocation {
        +storageLocationCode : string «unique per plant»
        +name : string
        +plantId : Ref plants
        +status : StorageLocationStatus
    }
    class Material {
        +materialNumber : string «Required, Column»
        +name : string
        +materialType : MaterialType
        +materialGroup, baseUnit, valuationClass
        +standardPrice : double
        +currency : string
        +reorderPoint : double
        +safetyStock : double
        +status : MaterialStatus
    }
    class Vendor {
        +vendorNumber : string «Required, Column»
        +name, email, phone, country, city
        +currency, paymentTerms, incoterms
        +status : VendorStatus
    }
    class PurchasingInfoRecord {
        +materialId : Ref materials
        +vendorId : Ref vendors
        +plantId : Ref plants «optional»
        +netPrice : double
        +currency, orderUnit
        +leadTimeDays : long
        +minimumOrderQuantity : double
        +validTo : date
        +status : InfoRecordStatus
    }
    class PurchaseRequisition {
        +requisitionNumber : string «derived if empty»
        +materialId, plantId, storageLocationId
        +quantity : double
        +unit : string
        +requiredDate : date
        +desiredVendorId : Ref vendors
        +priority : Priority
        +status : RequisitionStatus
        +purchaseOrderId «System»
        +releasedBy, releasedAt «System»
    }
    class PurchaseOrder {
        +orderNumber : string «derived if empty»
        +vendorId, materialId, plantId, storageLocationId
        +quantity : double
        +unit : string
        +netPrice : double
        +currency, purchasingOrg
        +netValue : double «System»
        +receivedQuantity : double «System»
        +deliveryDate : date
        +requisitionId : Ref purchase-requisitions
        +status : PurchaseOrderStatus
        +releasedBy, releasedAt «System»
    }
    class GoodsReceipt {
        +documentNumber : string «derived if empty»
        +purchaseOrderId : Ref purchase-orders
        +materialId, plantId «derived from order»
        +storageLocationId : Ref storage-locations
        +movementType : MovementType
        +stockType : StockType
        +quantity : double
        +postingDate, documentDate : date
        +deliveryNote : string
        +status : GoodsReceiptStatus
        +reversalReason : string
        +postedBy, postedAt «System»
    }
    class StockItem {
        +materialId, plantId, storageLocationId
        +unrestrictedQuantity : double
        +qualityInspectionQuantity : double
        +blockedQuantity : double
        +unit : string
        +lastMovementAt «System»
    }
    class User {
        +username, displayName, email, language
        +roles : Role[]
        +active, locked, failedLogins
        +passwordHash «never exposed»
    }
    Plant "1" o-- "*" StorageLocation
    PurchasingInfoRecord "*" --> "1" Material
    PurchasingInfoRecord "*" --> "1" Vendor
    PurchasingInfoRecord "*" --> "0..1" Plant
    PurchaseRequisition "*" --> "1" Material
    PurchaseRequisition "*" --> "1" Plant
    PurchaseRequisition "0..1" --> "0..1" PurchaseOrder : converted into
    PurchaseOrder "*" --> "1" Vendor
    PurchaseOrder "*" --> "1" Material
    PurchaseOrder "1" o-- "*" GoodsReceipt
    GoodsReceipt "*" --> "1" StorageLocation
    StockItem "*" --> "1" Material
    StockItem "*" --> "1" StorageLocation
```

### Enumerations and security

```mermaid
classDiagram
    direction LR
    class RequisitionStatus { <<enumeration>> open released converted closed cancelled }
    class PurchaseOrderStatus { <<enumeration>> created released partiallyReceived received closed cancelled }
    class GoodsReceiptStatus { <<enumeration>> posted reversed }
    class MovementType { <<enumeration>> goodsReceipt returnToVendor }
    class StockType { <<enumeration>> unrestricted qualityInspection blocked }
    class MaterialType { <<enumeration>> rawMaterial semiFinished finished consumable tradingGoods packaging }
    class MaterialStatus { <<enumeration>> active blocked discontinued }
    class VendorStatus { <<enumeration>> active blocked archived }
    class InfoRecordStatus { <<enumeration>> active expired }
    class PlantStatus { <<enumeration>> active inactive }
    class StorageLocationStatus { <<enumeration>> active blocked }
    class Priority { <<enumeration>> low medium high urgent }
    class Scope { <<enumeration>> Display Edit Approve Admin }
    class Role { <<enumeration>> Viewer WarehouseClerk Buyer PurchasingManager Administrator }
    class Principal {
        +userId, username, tenantId
        +roles : Role[]
        +scopes : Scope[]
        +has(Scope) bool
    }
    Role ..> Scope : scopesOf()
    Principal --> Scope
```

| Role | Display | Edit | Approve | Admin |
|------|:-:|:-:|:-:|:-:|
| Viewer | ✓ | | | |
| WarehouseClerk | ✓ | ✓ | | |
| Buyer | ✓ | ✓ | | |
| PurchasingManager | ✓ | ✓ | ✓ | |
| Administrator | ✓ | ✓ | ✓ | ✓ |

### Domain services

```mermaid
classDiagram
    direction LR
    class StatusPolicy {
        <<pure>>
        +allowed(from, to) bool
        +isTerminal(status) bool
        +needsApproval(status) bool
        +check(before, after, Principal)
        +checkInitial(value, Principal)
    }
    class InventoryLedger {
        <<pure>>
        +receivedQuantity(receipts) double
        +receiptStatus(order, receivedQty) PurchaseOrderStatus
        +stockDelta(receipt) StockDelta
        +available(stock, stockType) double
        +book(stock, delta) StockItem
        +total(stock) double
        +exceedsOrder(order, quantity, tolerance) bool
        +openQuantity(order) double
    }
    class validateEntity~T~ {
        <<pure>>
        annotations + business rules
        safetyStock ≤ reorderPoint, positive quantities and prices,
        reversalReason on reversal, postingDate ≥ documentDate
    }
    class applyLifecycleStamps~T~ {
        <<pure>>
        PR released → releasedBy/At
        PO released → releasedBy/At (once)
        new GR → postedBy/At
    }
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
        (Principal, before, after)
    }
    class EntityDerivation~T~ {
        <<delegate>>
        (Principal, before, ref after)
    }
    class ManageEntitiesUseCase~T~ {
        +addRule(EntityRule)
        +addDerivation(EntityDerivation)
    }
    class ProcurementOperationsUseCase {
        +convertRequisition(Principal, id, Json) PurchaseOrder
        +materialStock(Principal, materialId) Json
        +openOrderQuantity(tenant, materialId) double
        +uniqueRule~T, field, scope~()
        +requisitionRule() / orderRule() / receiptRule() / stockRule()
        +unitDerivation() / requisitionDerivation() / orderDerivation()
        +receiptDerivation() / stockDerivation()
        +postReceipt(DomainEvent)
        +orderWithdrawn(DomainEvent)
        +orderClosed(DomainEvent)
    }
    class ProcurementPolicy {
        +overdeliveryTolerance = 10
        +requireReleasedRequisition = true
        +requireInfoRecord = false
        +closeRequisitionWithOrder = true
    }
    class ProcurementSources {
        repositories of all nine sets
    }
    class GlobalSearchUseCase {
        +add~T~(IManageEntities~T~)
        +search(Principal, query, top) Json
    }
    class OverviewUseCase {
        +overview(Principal) Json
        +notifications(Principal) Json
    }
    class AuthenticationUseCase {
        +login() / refresh() / logout() / changePassword()
        +tryProfile(Principal, out User) bool
        +updateProfile(Principal, displayName, email, language, out User) bool
    }
    class EntityController~T~
    class SystemController
    class AuthController
    class WebController
    class DocumentRepository~T~
    ManageEntitiesUseCase ..|> IManageEntities
    ManageEntitiesUseCase --> IRepository
    ManageEntitiesUseCase --> IEventPublisher
    ProcurementOperationsUseCase --> ProcurementPolicy
    ProcurementOperationsUseCase --> ProcurementSources
    ProcurementOperationsUseCase --> InventoryLedger
    ProcurementSources --> IRepository
    ProcurementOperationsUseCase ..> EntityRule : provides
    ProcurementOperationsUseCase ..> EntityDerivation : provides
    OverviewUseCase --> ProcurementOperationsUseCase
    GlobalSearchUseCase --> IManageEntities
    IEventPublisher ..> DomainEvent
    ProcurementOperationsUseCase ..> IIntegrationGateway : via event subscriptions
    EntityController --> IManageEntities
    SystemController --> OverviewUseCase
    SystemController --> GlobalSearchUseCase
    SystemController --> ProcurementOperationsUseCase
    AuthController --> AuthenticationUseCase
    WebController --> IManageEntities
    WebController --> OverviewUseCase
    WebController --> GlobalSearchUseCase
    WebController --> AuthenticationUseCase
    DocumentRepository ..|> IRepository
    DocumentRepository --> IDocumentStore
    AuthenticationUseCase --> ITokenService
    AuthenticationUseCase --> IPasswordHasher
    AuthenticationUseCase --> IAuditLog
```

The container (composition root) wires the rules and derivations into the entity use cases and subscribes the posting handlers to the event bus: `goods-receipts.created / reversed / deleted` → `postReceipt` (+ `erp-material-document` / `-reversal`), `purchase-orders.released` → `vendor-order-transmission`, `purchase-orders.cancelled / deleted` → `orderWithdrawn`, `purchase-orders.closed` → `orderClosed`.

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

### 4.2 Requisition → purchase order

```mermaid
sequenceDiagram
    actor B as Buyer
    participant UI as Fiori (EntityDetail)
    participant SC as SystemController
    participant P as ProcurementOperationsUseCase
    participant PR as ManageEntitiesUseCase!PurchaseRequisition
    participant PO as ManageEntitiesUseCase!PurchaseOrder
    participant R as Repositories

    B->>UI: Create Purchase Order (vendor optional)
    UI->>SC: POST /api/v1/mm/purchase-requisitions/PR-1001/convert {vendorId?}
    SC->>P: convertRequisition(principal, id, overrides)
    P->>R: requisition, info records, plant
    alt not released / vendor unknown
        P-->>SC: ConflictException / ValidationException
        SC-->>UI: 409 / 400 localized
    else
        P->>PO: create(principal, order json)
        PO->>PO: rules (vendor active, material orderable, info record) + derivations (price, currency, purchasingOrg, deliveryDate, netValue)
        PO->>R: save order (created)
        P->>PR: update(status = converted, purchaseOrderId)
        PR->>R: save requisition
        P-->>SC: order
        SC-->>UI: 201 order
        UI->>UI: navigate to the purchase order
    end
```

### 4.3 Goods receipt and stock booking

```mermaid
sequenceDiagram
    actor C as Warehouse Clerk
    participant UI as Fiori (Post Goods Receipt)
    participant GR as ManageEntitiesUseCase!GoodsReceipt
    participant P as ProcurementOperationsUseCase
    participant L as InventoryLedger
    participant E as InProcessEventBus
    participant G as IIntegrationGateway

    C->>UI: Post Goods Receipt (prefilled from the order)
    UI->>GR: POST /api/v1/mm/goods-receipts
    GR->>P: receiptDerivation (material, plant, unit from the order)
    GR->>P: receiptRule (order released, storage location of plant, tolerance)
    P->>L: exceedsOrder(order, quantity, tolerance)
    GR->>GR: validate, stamps postedBy/At, save
    GR->>E: goods-receipts.created
    E->>P: postReceipt(event)
    P->>L: stockDelta + book(stock item)
    P->>L: receivedQuantity + receiptStatus(order)
    P->>P: save stock item and order (partiallyReceived / received)
    E->>G: trigger erp-material-document
    GR-->>UI: 201
```

### 4.4 Central search and notifications in the shell bar

```mermaid
sequenceDiagram
    actor U as User
    participant SB as ShellBar (App controller)
    participant SC as SystemController
    participant S as GlobalSearchUseCase
    participant M as IManageEntities!T (each set)
    participant O as OverviewUseCase

    U->>SB: types "motor"
    SB->>SC: GET /api/v1/mm/search?q=motor&top=3 (suggest)
    SC->>S: search(principal, q, 3)
    loop each entity set
        S->>M: list(principal, search=q, top)
        alt no Display scope
            M-->>S: AccessDenied (skipped)
        else
            M-->>S: page (total, items)
        end
    end
    S-->>SB: groups with labels (number · name)
    U->>SB: Enter → #/search/motor (Search page, top=10) or a suggestion → object page
    loop every 60 s and on navigation
        SB->>SC: GET /api/v1/mm/notifications
        SC->>O: notifications(principal)
        O-->>SB: total + items (key, count, severity, entitySet, status)
    end
```

### 4.5 Language switch and profile

```mermaid
sequenceDiagram
    actor U as User
    participant M as User menu
    participant AC as AuthController
    participant A as AuthenticationUseCase
    U->>M: EN / DE
    M->>M: localStorage mm.language
    M->>AC: PATCH /api/v1/auth/profile {language}
    AC->>A: updateProfile(displayName, email kept, language)
    A-->>AC: user
    M->>M: reload (texts, formats, Accept-Language)
    U->>M: My Profile → Save
    M->>AC: PUT /api/v1/auth/profile {displayName, email, language}
    alt XSUAA user
        AC-->>M: 409 error.profileExternal (dialog is read-only)
    else
        AC-->>M: 200 profile
        M->>AC: POST /api/v1/auth/refresh (token with new display name)
    end
```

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

Transitions marked *(Approve)* need the Approve scope. Terminal states are sealed: saving a sealed object with changes fails with `error.immutable`. Goods receipts are postings: apart from the reversal nothing may change.

### 5.1 Purchase requisition

```mermaid
stateDiagram-v2
    [*] --> open
    open --> released : release (Approve)
    released --> open : reopen
    released --> converted : convert (action only)
    converted --> released : order cancelled / deleted (system)
    converted --> closed : order closed (system) or close
    open --> cancelled
    released --> cancelled
    closed --> [*]
    cancelled --> [*]
```

### 5.2 Purchase order

```mermaid
stateDiagram-v2
    [*] --> created
    created --> released : release (Approve)
    released --> created : reset (no receipt yet)
    released --> partiallyReceived : goods receipt (system)
    released --> received : goods receipt (system)
    partiallyReceived --> received : goods receipt (system)
    received --> partiallyReceived : return / reversal (system)
    partiallyReceived --> closed : close (Approve)
    received --> closed : close (Approve)
    created --> cancelled
    released --> cancelled
    closed --> [*]
    cancelled --> [*]
```

The receipt states are set by the system from the posted goods receipts (`InventoryLedger.receiptStatus`); users cannot set them.

### 5.3 Goods receipt

```mermaid
stateDiagram-v2
    [*] --> posted : post (Edit)
    posted --> reversed : reverse with reason (Approve, stock still available)
    reversed --> [*]
```

### 5.4 Master data

| Entity | States | Notes |
|--------|--------|-------|
| Plant | active ⇄ inactive | inactive plants take no new documents |
| Storage location | active ⇄ blocked | blocked locations take no goods receipts |
| Material | active ⇄ blocked → discontinued | blocked and discontinued materials cannot be ordered; discontinued is terminal |
| Vendor | active ⇄ blocked → archived | blocking and archiving need Approve; blocked vendors cannot be ordered from |
| Info record | active ⇄ expired | expired (or past `validTo`) records give no defaults |

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart LR
    Component["Component.js<br/>models (session, meta, overview, notifications),<br/>route guard, prefill, unauthorized handling"]
    subgraph views["view / controller"]
        App["App: ShellBar with SearchManager (suggestions),<br/>notifications popover, user menu fragment<br/>(language EN/DE, profile, settings, password, users, help, sign out)"]
        Login
        Launchpad["Launchpad (attention strips, KPI tiles,<br/>deliveries due, reorder list, grouped tiles)"]
        Search["Search (results grouped per set, show all)"]
        List["EntityList (list report, deep-link filters,<br/>units and currencies)"]
        Detail["EntityDetail (object page, quick actions,<br/>convert requisition, post goods receipt,<br/>stock overview, delivery progress, related objects)"]
        Users["Users (IAM, roles, audit)"]
        Help["Help (18 topics, context help)"]
    end
    subgraph fragments
        UserMenu & Profile & Settings & ChangePassword & UserDialog
    end
    subgraph model
        api["api.js (fetch, JWT, CSRF, mock)"]
        session["session.js (token, scopes, refresh, patchUser)"]
        attention["attention.js (9 exception types)"]
        formatter["formatter.js (per-enum value states, units, amounts)"]
        mock["mockServer.js + localService/"]
    end
    i18n["i18n en / de (399 keys)"]
    Component --> App
    Component --> session
    App --> Launchpad & Search & List & Detail & Users & Help & Login
    App --> fragments
    App -->|"mm/search, mm/notifications, auth/profile"| api
    Launchpad --> attention
    List & Detail -->|"$metadata drives columns, forms and related sections"| api
    Detail -->|"materials/{id}/stock<br/>purchase-requisitions/{id}/convert"| api
    Launchpad -->|overview| api
    session --> api
    api -.mock=true.-> mock
    views --> i18n
```

## 7. Server-side web UI (tabler.io, htmx)

```mermaid
flowchart LR
    browser["Browser"] -->|"GET /ui/..., htmx partials"| wc["WebController"]
    wc --> sess["session (mm.session cookie, JWT, CSRF, language)"]
    wc --> tr["WebPage translator<br/>MessageCatalogs: ui + messages, en / de"]
    wc --> uc["ManageEntitiesUseCase!T · OverviewUseCase · GlobalSearchUseCase · AuthenticationUseCase"]
    wc --> views["views/*.dt<br/>layout · head · dashboard · list · list_rows · form · search · notifications · profile · settings · help · login · error"]
```

## 8. Deployment diagram

```mermaid
flowchart TB
    browser["Browser<br/>Fiori 3 app or /ui web UI"]
    subgraph local["Local / container / Kubernetes"]
        be1["uim-mm-platform-service :8150<br/>serves /api, /ui and ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml)"]
        ar["mm-approuter<br/>approuter.nodejs + resources/ (Fiori)"]
        be2["mm-backend<br/>binary_buildpack"]
        xs[["mm-xsuaa"]]
        db[("mm-db<br/>postgresql-db")]
        ext["SAP S/4HANA / supplier network<br/>(destinations)"]
        ar -->|destination mm-backend, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        be2 --> db
        be2 -.IIntegrationGateway.-> ext
    end
    browser --> be1
    browser --> ar
```
