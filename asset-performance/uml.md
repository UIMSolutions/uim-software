# UML - Asset Performance Management

Diagrams for version 2 (backend `backend/source/uim/software/asset_performance`, frontend `frontend/`).
All diagrams are Mermaid.

## 1. Component diagram (deployment units)

```mermaid
flowchart LR
    Browser["Browser<br/>Fiori 3 app (OpenUI5, uim.apm)"]
    subgraph BTP["SAP BTP Cloud Foundry (optional)"]
        AR["Approuter<br/>xs-app.json"]
        XSUAA[("XSUAA<br/>xs-security.json")]
    end
    subgraph Service["APM backend (vibe.d 0.10.7)"]
        HTTP["HTTP pipeline<br/>CSP · CORS · metrics"]
        CORE["Use cases + domain"]
        STORE["IDocumentStorage adapter"]
    end
    DB[("memory · JSON files · SQLite<br/>PostgreSQL · MongoDB")]

    Browser -- "HTTPS, Bearer JWT (local logon)" --> HTTP
    Browser -- "session cookie" --> AR
    AR -- "OAuth2 logon" --> XSUAA
    AR -- "/api/*, forwards XSUAA JWT (RS256)" --> HTTP
    HTTP --> CORE --> STORE --> DB
    HTTP -. "serves static frontend (stand-alone mode)" .-> Browser
```

## 2. Hexagonal architecture (backend packages)

```mermaid
flowchart TB
    subgraph presentation["presentation"]
        direction LR
        EC["EntityController!T ×8"]
        AUC[AuthController]
        UC[UsersController]
        OC[OverviewController]
        SC["SystemController<br/>health · metrics · help · OpenAPI"]
        MW["AuthMiddleware · pipeline"]
        CLI["cli (parseCli)"]
    end
    subgraph application["application"]
        direction LR
        ME["ManageEntityUseCase!T"]
        AU[AuthenticateUseCase]
        MU[ManageUsersUseCase]
        OV[OverviewUseCase]
        SD[SeedDemoUseCase]
        Q["services: applyQuery · demand · ensureInitialAdmin"]
    end
    subgraph ports["ports"]
        direction LR
        PIn["usecases: IManageEntity!T · IAuthenticate · IManageUsers · IOverview"]
        POut["repositories: IRepository!T · IUserRepository<br/>storages: IDocumentStorage<br/>services: ITokenService · IPasswordHasher · IClock · IIdGenerator<br/>messaging: IEventPublisher"]
    end
    subgraph domain["domain"]
        direction LR
        ENT["entities: Equipment · Model · Location · FailureMode<br/>Assessment · Instruction · Function · Indicator · User"]
        DS["services: EntityValidator · RiskCalculator<br/>IndicatorEvaluator · AccessPolicy"]
        TY["types: Principal, ids · enumerations · exceptions"]
    end
    subgraph infrastructure["infrastructure"]
        direction LR
        CFG["configuration: AppConfig, loadConfig"]
        SEC["security: Jwt · JwtTokenService · Pbkdf2PasswordHasher · random"]
        LOG["logging: LogEventPublisher"]
        MON["monitoring: Metrics"]
        SER["serialization: toJson / fromJson"]
        SYS["system: SystemClock · RandomIdGenerator"]
    end
    subgraph persistence["persistence"]
        direction LR
        REP["repositories: DocumentRepository!T · DocumentUserRepository"]
        STO["storages: Memory · File · Sqlite · Postgres · Mongo"]
        MAP["mappers · records"]
    end
    ROOT["container.d (composition root)"]

    presentation --> PIn
    application -. implements .-> PIn
    application --> POut
    application --> domain
    persistence -. implements .-> POut
    infrastructure -. implements .-> POut
    ROOT --> presentation & application & persistence & infrastructure
```

Dependencies point inwards: `domain` imports nothing from other layers; `application` only `domain` and `ports`.

## 3. Domain model

```mermaid
classDiagram
    direction LR
    class Equipment {
        +EquipmentId id
        +TenantId tenantId
        +ModelId modelId
        +LocationId locationId
        +string serialNumber
        +string name
        +EquipmentStatus status
        +Criticality criticality
        +string maintenanceStrategy
        +string lastMaintenanceDate
        +string nextMaintenanceDate
        +string installationDate
        +string commissioningDate
        +string warrantyEndDate
        +string firmwareVersion
    }
    class Model {
        +ModelId id
        +string name
        +string manufacturer
        +ModelCategory category
        +string version
        +string modelNumber
        +string isoStandard
        +bool isPublished
        +string[] supportedIndicators
    }
    class Location {
        +LocationId id
        +string name
        +LocationType locationType
        +LocationStatus status
        +LocationId parentLocationId
        +string address
        +string latitude
        +string longitude
    }
    class FailureMode {
        +FailureModeId id
        +ModelId modelId
        +EquipmentId equipmentId
        +FailureSeverity severity
        +FailureCategory category
        +int occurrenceProbability
        +int detectability
        +int riskPriorityNumber
        +RiskClass riskClass
        +string cause
        +string effect
        +string mitigation
    }
    class Assessment {
        +AssessmentId id
        +AssessmentType assessmentType
        +AssessmentStatus status
        +int score
        +string riskLevel
        +string approvedBy
        +string nextReviewDate
    }
    class Instruction {
        +InstructionId id
        +InstructionType instructionType
        +InstructionPriority priority
        +string steps
        +string safetyNotes
        +string estimatedDuration
    }
    class Function {
        +FunctionId id
        +FunctionStatus status
        +string operatingContext
        +string performanceStandard
        +string failureDefinition
        +string redundancy
    }
    class Indicator {
        +IndicatorId id
        +EquipmentId equipmentId
        +IndicatorType indicatorType
        +IndicatorStatus status
        +string value
        +string unit
        +string thresholdWarning
        +string thresholdCritical
        +string measuredAt
    }
    class User {
        +UserId id
        +TenantId tenantId
        +string username
        +string displayName
        +string email
        +string language
        +string[] roles
        +bool active
        +string passwordHash
        +string lastLoginAt
    }
    class Principal {
        <<value object>>
        +UserId userId
        +string username
        +TenantId tenant
        +string[] roles
        +string language
        +string authSource
        +hasRole(Role) bool
    }
    class AuditFields {
        <<on every entity>>
        +string createdBy
        +string createdAt
        +string modifiedBy
        +string modifiedAt
    }

    Equipment --> Model : is of
    Equipment --> Location : installed at
    Location --> Location : parent
    FailureMode --> Model : defined for
    FailureMode --> Equipment : specific to
    Assessment --> Equipment : assesses
    Instruction --> Model : applies to
    Instruction --> Equipment : applies to
    Function --> Equipment : performed by
    Indicator --> Equipment : measured on
    User ..> Principal : authenticates as
```

## 4. Domain services

```mermaid
classDiagram
    class RiskCalculator {
        <<domain service>>
        +severityScore(FailureSeverity) int
        +rpn(severity, occurrence, detectability) int
        +classify(rpn, severity) RiskClass
        +apply(ref FailureMode)
    }
    class IndicatorEvaluator {
        <<domain service>>
        +evaluate(value, warning, critical) IndicatorStatus
        +apply(ref Indicator)
    }
    class AccessPolicy {
        <<domain service>>
        +allows(Principal, Permission) bool
        +effectiveRoles(Principal) string[]
    }
    class EntityValidator {
        <<domain service>>
        +validate(T) string[]
        +validatePassword(string) string[]
    }
    class Role {
        <<enumeration>>
        APM.Display
        APM.Edit
        APM.Admin
    }
    class Permission {
        <<enumeration>>
        read
        write
        administer
    }
    AccessPolicy ..> Role
    AccessPolicy ..> Permission
```

Rules: severity scores critical 10, major 8, moderate 5, minor 3, negligible 1; RPN ≥ 200 → high, ≥ 100 or critical
severity → medium, else low. Indicator: value ≥ critical → critical, ≥ warning → warning; inverted when critical < warning.

## 5. Ports and adapters

```mermaid
classDiagram
    direction LR
    class IDocumentStorage {
        <<port>>
        +kind() string
        +list(collection, tenant) Json[]
        +listAll(collection) Json[]
        +get(collection, tenant, id) Json
        +put(collection, tenant, id, Json)
        +remove(collection, tenant, id) bool
        +ping() bool
    }
    class IRepository~T~ {
        <<port>>
        +findAll(tenant) T[]
        +tryFind(tenant, id, out T) bool
        +save(T)
        +remove(tenant, id) bool
        +count(tenant) size_t
    }
    class IUserRepository {
        <<port>>
        +tryFindByUsername(name, out User) bool
        +countAll() size_t
    }
    class ITokenService {
        <<port>>
        +issue(Principal) Issued
        +verify(token, out Principal, out error) bool
    }
    class IPasswordHasher {
        <<port>>
        +hash(password) string
        +verify(password, encoded) bool
    }
    IRepository <|-- IUserRepository
    IRepository <|.. DocumentRepository~T~
    IUserRepository <|.. DocumentUserRepository
    DocumentRepository~T~ <|-- DocumentUserRepository
    DocumentRepository~T~ --> IDocumentStorage
    IDocumentStorage <|.. MemoryDocumentStorage
    MemoryDocumentStorage <|-- FileDocumentStorage
    IDocumentStorage <|.. SqliteDocumentStorage
    IDocumentStorage <|.. PostgresDocumentStorage
    IDocumentStorage <|.. MongoDocumentStorage
    ITokenService <|.. JwtTokenService
    IPasswordHasher <|.. Pbkdf2PasswordHasher
    JwtTokenService --> Jwt : HS256 sign/verify, RS256 verify (OpenSSL)
```

## 6. Sequence: local logon and authorized request

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant UI as Fiori app
    participant AC as AuthController
    participant AU as AuthenticateUseCase
    participant H as Pbkdf2PasswordHasher
    participant T as JwtTokenService
    participant EC as EntityController!Equipment
    participant MW as AuthMiddleware
    participant ME as ManageEntityUseCase!Equipment
    participant R as DocumentRepository
    participant S as IDocumentStorage

    U->>UI: user name + password
    UI->>AC: POST /api/v1/auth/login
    AC->>AU: login(request)
    AU->>AU: lockout check (5 failures / 5 min)
    AU->>H: verify(password, hash)
    AU->>T: issue(principal)
    T-->>AC: JWT (HS256, exp)
    AC-->>UI: token, expiresAt, user, permissions
    UI->>UI: sessionStorage, schedule /auth/refresh

    UI->>EC: GET /equipment?$search=pump (Bearer)
    EC->>MW: authenticate(req)
    MW->>T: verify(token)
    MW->>AU: principalOf(tokenPrincipal) (user still active?)
    EC->>ME: query(principal, options)
    ME->>ME: demand(read) via AccessPolicy
    ME->>R: findAll(principal.tenant)
    R->>S: list("equipment", tenant)
    ME-->>EC: PagedResult
    EC-->>UI: 200 {count, resources}
```

## 7. Sequence: create a failure mode

```mermaid
sequenceDiagram
    autonumber
    participant UI as Object page (edit mode)
    participant EC as EntityController!FailureMode
    participant ME as ManageEntityUseCase!FailureMode
    participant RC as RiskCalculator
    participant V as EntityValidator
    participant R as Repository
    participant E as IEventPublisher

    UI->>EC: POST /failure-modes {severity: major, occurrence 4, detection 7}
    EC->>EC: fromJson (read-only fields ignored)
    EC->>ME: create(principal, entity)
    ME->>ME: demand(write), tenant + audit fields, id
    ME->>RC: apply → RPN 224, riskClass high
    ME->>V: validate
    alt invalid
        V-->>EC: ValidationException(details)
        EC-->>UI: 400 {error: validation, details[target, code]}
    else valid
        ME->>R: save
        ME->>E: failure-modes.created
        EC-->>UI: 201 + Location
    end
```

## 8. Sequence: single sign-on on SAP BTP

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant AR as Approuter
    participant X as XSUAA
    participant BE as APM backend
    U->>AR: GET /
    AR->>X: OAuth2 authorization code flow
    X-->>AR: JWT (RS256, scopes uim-apm!t1.APM.*)
    AR-->>U: index.html (session cookie)
    U->>AR: GET /api/v1/auth/me
    AR->>BE: forwards Authorization: Bearer <XSUAA JWT>
    BE->>BE: verify RS256 with verificationkey, map scopes to roles, tenant = zid
    BE-->>U: principal + permissions
```

## 9. Frontend structure

```mermaid
classDiagram
    direction TB
    class Component {
        +init()
        +restoreSession()
        +setUser(me)
        +getBundle()
        -_guard(routeMatched)
        -_onSessionLost()
    }
    class Api {
        <<model/api.js>>
        +request(method, path, body)
        +login(user, password)
        +logout()
        +setToken(token, expiresAt)
    }
    class entities {
        <<model/entities.js>>
        +keys
        +get(key)
        +field(key, name)
        +url(key, id)
    }
    class formatter {
        <<model/formatter.js>>
        +state(value)
        +rpnState(rpn)
        +date(value)
        +enumText(bundle, enum, value)
    }
    class BaseController
    BaseController <|-- App
    BaseController <|-- Login
    BaseController <|-- Overview
    BaseController <|-- EntityList
    BaseController <|-- EntityDetail
    BaseController <|-- Users
    BaseController <|-- Profile
    BaseController <|-- Help
    BaseController <|-- NotFound
    Component --> Api
    BaseController --> Api
    BaseController --> formatter
    EntityList --> entities
    EntityDetail --> entities
    Api ..> mockServer : ?mock=true
```

Routes: `login`, `` (overview), `help/:topic:`, `profile`, `iam/users`, `{entity}/{id}` (object page, `new` = create),
`{entity}` (list report). All routes except `login` and `help` require a session.

## 10. Use cases

```mermaid
flowchart LR
    V([Viewer<br/>APM.Display])
    E([Reliability / maintenance engineer<br/>APM.Edit])
    A([Administrator<br/>APM.Admin])
    subgraph APM["Asset Performance Management"]
        U1[Log on / change password / set language and theme]
        U2[View overview and KPIs]
        U3[Search and display assets, risks, indicators]
        U4[Maintain equipment, models, locations]
        U5[Analyse failure modes FMEA / RPN]
        U6[Run assessments, define RCM functions]
        U7[Record indicators and instructions]
        U8[Manage users and roles]
        U9[Load demo data, view metrics]
        U10[Read help]
    end
    V --> U1 & U2 & U3 & U10
    E --> U4 & U5 & U6 & U7
    A --> U8 & U9
    E -. includes .-> V
    A -. includes .-> E
```
