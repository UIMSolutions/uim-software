# Enterprise Asset Management Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/eam/` and `frontend/`.

## 1. Package diagram (hexagonal layers)

Dependencies point inwards. The domain uses neither vibe.d nor JSON.

```mermaid
flowchart TB
    subgraph presentation["presentation (driving adapters)"]
        http["http<br/>ApiPipeline · controllers (auth, iam, tenants + SaaS callbacks, entities, system) · OpenAPI · router"]
        web["web<br/>WebController · forms · WebPage translator · session (tabler.io, htmx, Diet)"]
        cli["cli"]
        odata["odata (extension point)"]
    end
    subgraph persistence["persistence (driven adapters)"]
        storages["storages<br/>Memory · File · Postgres · Mongo · Cached"]
        repos["repositories<br/>DocumentRepository!T · DocumentUserRepository · DocumentTenantRepository · DocumentTenantDataPurger"]
        mappers["mappers · records"]
    end
    subgraph infrastructure["infrastructure"]
        config["configuration<br/>AppConfig · MaintenanceConfig · TenancyConfig · MessageCatalogs · SystemClock · ids · seed"]
        security["security<br/>JWT (HS256, RS256) · PBKDF2 · JwtTokenService · MemoryAuditLog · MemoryRateLimiter"]
        misc["logging · monitoring · clients (LoggingIntegrationGateway) · workers (InProcessEventBus, housekeeping)"]
        container["container (composition root: rules, derivations, event subscriptions)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · MaintenanceOperationsUseCase · GlobalSearchUseCase<br/>AuthenticationUseCase · ManageUsersUseCase · ManageTenantsUseCase · OverviewUseCase"]
        appsvc["services<br/>requireScope · TenancyPolicy · requirePlatform · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T · ListQuery · Page!T"]
        p_out["repositories (incl. ITenantRepository, ITenantDataPurger) · storages · services · messaging · gateways"]
    end
    subgraph domain["domain"]
        entities["entities + annotations (8 business entities, User, Tenant)"]
        dsvc["services<br/>validateEntity · StatusPolicy · MaintenanceCalendar · applyLifecycleStamps"]
        types["types (TenantId, isValidTenantKey) · enumerations · exceptions"]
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

Every business entity mixes in `EntityKey` (`id`, `tenantId`) and `AuditTrail` (`createdAt/By`, `modifiedAt/By`). Fields marked *system* are set by the service only; *derived* fields are filled in when left empty.

```mermaid
classDiagram
    direction LR
    class FunctionalLocation {
        locationLabel : required string
        name : required string
        locationType : FunctionalLocationType
        parentLocationId : ref functional-locations
        plantSection, costCenter, address
        status : FunctionalLocationStatus
    }
    class Equipment {
        equipmentNumber : required string
        name : required string
        category : EquipmentCategory
        functionalLocationId : ref
        workCenterId : ref (main work center)
        criticality : Criticality
        manufacturer, modelNumber, serialNumber
        installationDate, warrantyEndDate : date
        acquisitionValue, currency
        status : EquipmentStatus
    }
    class WorkCenter {
        workCenterCode : required string
        name : required string
        category : WorkCenterCategory
        capacityHoursPerDay, hourlyRate, currency
        responsiblePerson
        status : WorkCenterStatus
    }
    class MaterialBOM {
        equipmentId : required ref
        itemNumber : "0010" (derived)
        materialNumber, name : required
        quantity, unit, critical, unitPrice
        status : BomItemStatus
    }
    class MaintenanceNotification {
        notificationNumber (derived)
        name : required short text
        notificationType, priority
        equipmentId, functionalLocationId : ref
        breakdown : bool
        malfunctionStart, malfunctionEnd : datetime
        requiredStartDate, requiredEndDate (from priority)
        orderId : ref (system)
        status : NotificationStatus
    }
    class MaintenanceOrder {
        orderNumber (derived)
        name : required short text
        orderType, priority
        equipmentId, functionalLocationId, workCenterId : ref
        notificationId, maintenancePlanId : ref
        plannedStart/EndDate, actualStart/EndDate
        plannedHours, actualHours
        estimatedCost, actualCost (from hourly rate), currency
        releasedBy/At, completedBy/At (system)
        status : OrderStatus
    }
    class MaintenancePlan {
        planNumber (derived)
        name : required
        category : PlanCategory
        cycleLength, cycleUnit : CycleUnit
        leadTimeDays (call horizon)
        startDate, nextDueDate
        lastCallDate, callCount (system)
        status : PlanStatus
    }
    class MaintenanceItem {
        name : required
        maintenancePlanId : required ref
        equipmentId, functionalLocationId, workCenterId : ref
        orderType, priority, plannedHours, taskList
        status : ItemStatus
    }
    class Tenant {
        id : tenant key / zone id
        name, subdomain, contactEmail
        source : bootstrap | manual | subscription
        status : TenantStatus
    }
    class User {
        username (unique per tenant)
        displayName, email, language
        roles : Role[]
        passwordHash, failedLogins, lockedUntil
        active
    }

    FunctionalLocation "0..1" <-- "*" FunctionalLocation : parent
    FunctionalLocation "1" <-- "*" Equipment : installed at
    WorkCenter "0..1" <-- "*" Equipment : main work center
    Equipment "1" <-- "*" MaterialBOM : spare parts
    Equipment "0..1" <-- "*" MaintenanceNotification
    Equipment "0..1" <-- "*" MaintenanceOrder
    WorkCenter "0..1" <-- "*" MaintenanceOrder : performs
    MaintenanceNotification "0..1" <-- "0..1" MaintenanceOrder : created from
    MaintenancePlan "1" <-- "*" MaintenanceItem
    MaintenancePlan "0..1" <-- "*" MaintenanceOrder : scheduled by
    Equipment "0..1" <-- "*" MaintenanceItem
    Tenant "1" <-- "*" User
    Tenant "1" <-- "*" Equipment : tenantId (every entity)
```

### Enumerations and security

```mermaid
classDiagram
    class Scope {
        <<enumeration>>
        Display
        Edit
        Approve
        Admin
        Platform
    }
    class Role {
        <<enumeration>>
        Viewer : Display
        Technician : Display, Edit
        MaintenancePlanner : Display, Edit
        MaintenanceSupervisor : + Approve
        Administrator : + Admin
        PlatformAdministrator : + Platform (provider tenant only)
    }
    class Priority {
        <<enumeration>>
        veryHigh : required 0-1 days
        high : 0-3 days
        medium : 0-14 days
        low : 0-30 days
    }
    class CycleUnit {
        <<enumeration>>
        days
        weeks
        months
        years
        operatingHours : manual
        kilometers : manual
    }
    class TenancyPolicy {
        providerTenant : TenantId
    }
    class Principal {
        userId, username, tenantId
        roles, scopes
        has(Scope) bool
    }
    Role --> Scope
    Principal --> Scope
```

### Domain services

```mermaid
classDiagram
    class StatusPolicy {
        +allowed(OrderStatus, OrderStatus) bool
        +allowed(NotificationStatus, NotificationStatus) bool
        +isTerminal(status) bool
        +needsApproval(status) bool
        +check(before, after, actor)
        +checkInitial(value, actor)
    }
    class MaintenanceCalendar {
        +isCalendarUnit(CycleUnit) bool
        +addCycle(date, length, unit) string
        +addDays(date, days) string
        +requiredWindowDays(Priority) long[2]
        +isDue(plan, today) bool
        +hoursBetween(from, to) double
    }
    class Validator {
        +validateEntity(T) FieldError[]
        selfParent · warrantyBeforeInstallation · objectRequired · end before start · positive quantity
    }
    class LifecycleStamps {
        +applyLifecycleStamps(before, after, actor, now)
        releasedBy/At · completedBy/At
    }
```

## 3. Ports and adapters (component diagram)

```mermaid
flowchart LR
    subgraph driving["Driving adapters"]
        fiori["Fiori app (REST)"]
        webui["/ui web UI"]
        saas["SaaS registry<br/>/callback/v1.0/tenants"]
        cliA["CLI"]
    end
    subgraph core["Application core"]
        manage["ManageEntitiesUseCase!T × 8"]
        maint["MaintenanceOperationsUseCase<br/>rules · derivations · actions · postings"]
        overview["OverviewUseCase"]
        search["GlobalSearchUseCase"]
        auth["AuthenticationUseCase"]
        iam["ManageUsersUseCase"]
        tenants["ManageTenantsUseCase"]
    end
    subgraph driven["Driven ports → adapters"]
        repo["IRepository!T → DocumentRepository!T"]
        users["IUserRepository → DocumentUserRepository"]
        trepo["ITenantRepository → DocumentTenantRepository"]
        purger["ITenantDataPurger → DocumentTenantDataPurger"]
        store["IDocumentStore → memory | file | postgres | mongodb (+ cache)"]
        tokens["ITokenService → JwtTokenService (HS256 / XSUAA RS256)"]
        events["IEventBus → InProcessEventBus"]
        gateway["IIntegrationGateway → LoggingIntegrationGateway"]
        audit["IAuditLog → MemoryAuditLog"]
        limiter["IRateLimiter → MemoryRateLimiter"]
    end

    fiori --> manage & maint & overview & search & auth & iam & tenants
    webui --> manage & overview & search & auth
    saas --> tenants
    manage --> repo & events
    maint --> repo
    overview --> repo
    auth --> users & trepo & tokens & audit
    iam --> users & audit
    tenants --> trepo & users & purger & audit
    repo --> store
    users --> store
    trepo --> store
    purger --> store
    events -->|maintenance-orders.*| maint
    events -->|order released / completed, breakdown| gateway
```

## 4. Sequence diagrams

### 4.1 Sign-in with tenant (local, JWT HS256)

```mermaid
sequenceDiagram
    actor U as User
    participant UI as Fiori app (Login)
    participant A as AuthenticationUseCase
    participant R as IUserRepository
    participant T as ITenantRepository
    participant J as JwtTokenService

    U->>UI: user name, password, [tenant]
    UI->>A: POST /api/v1/auth/login
    opt too many failed sign-ins from this address
        A-->>UI: 429 with Retry-After
    end
    alt tenant given
        A->>R: tryFindByUsername(tenant, username)
    else no tenant
        A->>R: findByUsername(username)
        alt found in several tenants
            A-->>UI: 401 error.tenantRequired (tenant field highlighted)
        end
    end
    A->>A: verify password (constant time; lockout after 5 failures)
    A->>T: isTenantActive(user.tenantId)
    alt suspended
        A-->>UI: 401 error.tenantSuspended
    else active
        A->>A: principalOf(user): provider roles only in the provider tenant
        A->>J: issue(principal) → zid = tenant
        A-->>UI: 200 access_token, user (tenantId, tenantName)
    end
```

Every later request passes the pipeline, which verifies the token, takes roles, activation and session version from the user record (a password change invalidates older tokens), checks that the tenant is still active, applies the request limit per user (429), and scopes all data access to `principal.tenantId`.

### 4.2 Notification → order → execution

```mermaid
sequenceDiagram
    actor Tech as Technician
    actor Sup as Supervisor
    participant M as MaintenanceOperationsUseCase
    participant O as ManageEntitiesUseCase!MaintenanceOrder
    participant N as notifications repo
    participant E as InProcessEventBus
    participant Eq as equipment repo
    participant G as IIntegrationGateway

    Tech->>M: POST maintenance-notifications/{id}/order
    M->>N: load notification (open, no open order)
    M->>O: create(order: object, priority, texts, dates; emergency if breakdown)
    O->>O: derivations (number, location, work center, cost estimate) and rules
    M->>N: save(status inProcess, orderId)
    Sup->>O: PUT status released (Approve; work center required)
    O->>E: maintenance-orders.updated (created → released)
    E->>G: erp-order-release
    Tech->>O: PUT status inProgress
    O->>E: maintenance-orders.updated
    E->>M: orderChanged → repair order: equipment inMaintenance
    M->>Eq: save(status inMaintenance)
    Tech->>O: PUT status completed, actualHours
    O->>O: actual dates, actual cost, completedBy/At
    O->>E: maintenance-orders.updated
    E->>M: orderChanged → equipment active, notification completed (malfunction end)
    E->>G: erp-order-confirmation
    Sup->>O: PUT status closed (Approve) → sealed
```

### 4.3 Preventive maintenance scheduling

```mermaid
sequenceDiagram
    actor P as Planner
    participant M as MaintenanceOperationsUseCase
    participant C as MaintenanceCalendar
    participant O as ManageEntitiesUseCase!MaintenanceOrder

    P->>M: POST maintenance-plans/schedule
    loop every active plan
        M->>C: isDue(plan, today) (nextDueDate ≤ today + leadTimeDays, calendar units only)
        alt due
            M->>M: active items of the plan; orders already created for this due date
            loop items without an order for the due date
                M->>O: create(order type, priority, object, work center, hours, plannedStartDate = due)
            end
            M->>C: addCycle(due, cycleLength, cycleUnit)
            M->>M: save plan (lastCallDate, callCount + 1, nextDueDate)
        end
    end
    M-->>P: { plans, orders: [ids] }
```

### 4.4 Tenant lifecycle (platform administrator and SaaS registry)

```mermaid
sequenceDiagram
    actor PA as Platform administrator
    participant SR as SaaS registry
    participant T as ManageTenantsUseCase
    participant TR as ITenantRepository
    participant U as IUserRepository
    participant P as ITenantDataPurger

    PA->>T: POST /api/v1/platform/tenants {id, name, adminUsername, adminPassword}
    T->>T: requirePlatform (Platform scope, provider tenant); validate key, e-mail, password
    T->>TR: save(tenant, source manual)
    T->>U: save(first Administrator of the tenant)
    SR->>T: PUT /callback/v1.0/tenants/{zoneId} {subscribedSubdomain}
    T->>TR: save(tenant, source subscription, active)
    T-->>SR: https://<subdomain>-<approuter host>
    PA->>T: PATCH tenants/{id} {status: suspended}
    Note over T: sign-in, refresh and API calls of the tenant now fail
    PA->>T: DELETE tenants/{id} (suspended only, never the provider)
    T->>P: purge(tenant): business collections and users
    T->>TR: remove(tenant)
```

### 4.5 Central search and notifications in the shell bar

```mermaid
sequenceDiagram
    participant UI as App.controller (ShellBar)
    participant S as GlobalSearchUseCase
    participant O as OverviewUseCase

    UI->>S: GET /api/v1/eam/search?q=pump&top=5 (suggest / Enter)
    S->>S: for each entity set the user may display: list(search) in the user's tenant
    S-->>UI: groups [{entitySet, icon, total, items [{id, "number · text", status}]}]
    loop every 60 s
        UI->>O: GET /api/v1/eam/notifications
        O->>O: overview alerts → attentionCatalog (Error, Warning; Information left out)
        O-->>UI: {total, items [{key, count, severity, entitySet, status}]}
    end
```

### 4.6 Request through the approuter (SAP BTP, shared tenancy)

```mermaid
sequenceDiagram
    actor U as User of consumer subaccount
    participant AR as eam-approuter (TENANT_HOST_PATTERN)
    participant X as XSUAA (consumer zone)
    participant BE as eam-backend

    U->>AR: https://acme-eam-approuter.cfapps.../index.html
    AR->>X: login of tenant "acme" (subdomain from host)
    X-->>AR: JWT (zid = consumer zone, scope eam-space!t1.Display ...)
    U->>AR: GET /api/v1/eam/equipment
    AR->>BE: forward with Authorization: Bearer JWT
    BE->>BE: verify RS256, map scopes, tenantId = zid, tenant active?
    BE-->>AR: equipment of tenant acme only
```

## 5. State machines

Transitions marked *(Approve)* need the Approve scope. Terminal states are sealed: saving a sealed object with changes fails with `error.immutable`.

### 5.1 Maintenance order

```mermaid
stateDiagram-v2
    [*] --> created
    created --> released : release (Approve, work center)
    released --> created : reset
    released --> inProgress : start work
    released --> completed : complete
    inProgress --> completed : complete
    completed --> inProgress : reopen
    completed --> closed : close (Approve)
    created --> cancelled
    released --> cancelled
    closed --> [*]
    cancelled --> [*]
```

### 5.2 Maintenance notification

```mermaid
stateDiagram-v2
    [*] --> outstanding
    outstanding --> inProcess : order created (system) or manual
    outstanding --> postponed
    outstanding --> completed
    outstanding --> cancelled
    inProcess --> completed : order completed (system) or manual, no open order
    inProcess --> postponed
    inProcess --> outstanding : order cancelled or deleted (system)
    postponed --> outstanding
    postponed --> inProcess
    postponed --> cancelled
    completed --> inProcess : reopen
    completed --> outstanding
    cancelled --> [*]
```

### 5.3 Equipment availability

```mermaid
stateDiagram-v2
    [*] --> active
    active --> inMaintenance : repair order in progress (system)
    inMaintenance --> active : last repair order completed or deleted (system)
    active --> inactive
    inactive --> active
    active --> reserved
    active --> inStorage
    inStorage --> active
    active --> decommissioned : (Approve, no open orders)
    inactive --> decommissioned : (Approve)
    decommissioned --> [*]
```

### 5.4 Maintenance plan and tenant

```mermaid
stateDiagram-v2
    state "Maintenance plan" as plan {
        [*] --> active
        active --> suspended
        suspended --> active
        active --> completed : (Approve)
        suspended --> completed : (Approve)
        completed --> [*]
    }
    state "Tenant" as tenant {
        [*] --> tActive : onboard / subscribe
        tActive --> tSuspended : suspend (not the provider)
        tSuspended --> tActive : reactivate / resubscribe
        tSuspended --> [*] : offboard (purge)
        tActive --> [*] : unsubscribe (purge)
    }
```

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart TB
    comp["Component.js<br/>models: session, meta ($metadata), overview, notifications, app"]
    app["App.view (ShellBar)<br/>search · notifications · user menu (language, profile, settings, password, users, tenants, help, logout)"]
    login["Login.view<br/>user, password, tenant, language"]
    lp["Launchpad.view<br/>attention · KPIs · orders due · plans due · tile groups"]
    list["EntityList.view<br/>metadata-driven list report"]
    detail["EntityDetail.view<br/>metadata-driven object page · ACTIONS · history / progress panels"]
    users["Users.view<br/>users · roles · audit"]
    ten["Tenants.view<br/>onboard · suspend · offboard"]
    help["Help.view (19 topics)"]
    search["Search.view"]
    model["model/<br/>api.js · session.js · formatter.js · attention.js · mockServer.js"]

    comp --> app
    app --> login & lp & list & detail & users & ten & help & search
    lp & list & detail & users & ten --> model
```

## 7. Server-side web UI (tabler.io, htmx)

`presentation/web/` renders Diet templates (`layout.dt`, `dashboard.dt`, `list.dt`, `form.dt`, `login.dt` with tenant field, `search.dt`, `notifications.dt`, `profile.dt`, `settings.dt`, `help.dt`; for administrators `admin_users.dt`, `admin_user_form.dt`, `admin_audit.dt`) from the same use cases and the entity metadata. The session keeps the JWT server-side; the layout shows the tenant in the user dropdown.

## 8. Deployment diagram

```mermaid
flowchart TB
    browser["Browser<br/>Fiori 3 app or /ui web UI"]
    subgraph local["Local / container / Kubernetes"]
        be1["uim-eam-platform-service :8120<br/>serves /api, /ui and ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml) - provider subaccount"]
        ar["eam-approuter<br/>approuter.nodejs + resources/ (Fiori)<br/>TENANT_HOST_PATTERN ^(.*)-host"]
        be2["eam-backend<br/>binary_buildpack"]
        xs[["eam-xsuaa<br/>tenant-mode shared"]]
        reg[["eam-registry<br/>saas-registry"]]
        db[("eam-db<br/>postgresql-db")]
        ext["SAP S/4HANA / alerting<br/>(destinations)"]
        ar -->|destination eam-backend, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        reg -->|PUT/DELETE /callback/v1.0/tenants| be2
        be2 --> db
        be2 -.IIntegrationGateway.-> ext
    end
    consumer["Consumer subaccounts<br/>subscribe in the BTP cockpit"]
    consumer --> reg
    browser --> be1
    browser --> ar
```
