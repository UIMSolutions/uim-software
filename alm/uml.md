# Application Lifecycle Management Service - UML Diagrams

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

All diagrams use [Mermaid](https://mermaid.js.org/), which GitHub, GitLab and VS Code render. The model matches the code under `backend/source/uim/platform/alm/` and `frontend/`.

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
        config["configuration<br/>AppConfig · QualityConfig · MessageCatalogs · SystemClock · seed"]
        security["security<br/>JWT · PBKDF2 · JwtTokenService · MemoryAuditLog"]
        misc["logging · monitoring · clients (LoggingIntegrationGateway) · workers (InProcessEventBus)"]
        container["container (composition root, integration wiring)"]
    end
    subgraph application["application"]
        usecases["usecases<br/>ManageEntitiesUseCase!T · ReleaseReadinessUseCase<br/>AuthenticationUseCase · ManageUsersUseCase · OverviewUseCase"]
        appsvc["services<br/>requireScope · ReferenceRegistry · checkPassword"]
        dtos["dtos<br/>entity_json codec · metadata · identity views · readinessView"]
    end
    subgraph ports["ports"]
        p_in["usecases (driving)<br/>IManageEntities!T"]
        p_out["repositories · storages · services · messaging · gateways (driven)"]
    end
    subgraph domain["domain"]
        entities["entities + annotations"]
        dsvc["services<br/>validateEntity · StatusPolicy · QualityGate · applyLifecycleStamps"]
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

```mermaid
classDiagram
    direction LR

    class Solution {
        entitySet = "solutions"
        +string code «Required»
        +string name «Required»
        +string description «LongText»
        +string owner
        +string businessCapability
        +SolutionStage status
        +RiskLevel riskLevel
        +string portfolioTag
    }
    class Project {
        entitySet = "projects"
        +string name «Required»
        +string solutionId «Required, Ref»
        +ProjectStatus status
        +string deliveryLead
        +string plannedStart «Date»
        +string plannedEnd «Date»
        +double budget «Range»
        +string currency «Code(3)»
    }
    class Task {
        entitySet = "tasks"
        +string title «Required»
        +string projectId «Required, Ref»
        +string solutionId «Ref»
        +TaskStatus status
        +Priority priority
        +string assignee
        +string dueDate «Date»
        +long estimateHours «Range»
        +string dependencyTaskId «Ref tasks»
    }
    class TestPlan {
        entitySet = "test-plans"
        +string name «Required»
        +string solutionId «Required, Ref»
        +string releaseId «Ref»
        +string objective
        +TestPlanStatus status
        +string owner
        +string plannedStart «Date»
        +string plannedEnd «Date»
    }
    class TestCase {
        entitySet = "test-cases"
        +string name «Required»
        +string planId «Required, Ref»
        +string steps
        +string expectedResult
        +TestCaseStatus status
        +Priority priority
        +bool automated
        +string requirementRef
        +string executedBy «stamped»
        +string executedAt «stamped»
    }
    class Defect {
        entitySet = "defects"
        +string title «Required»
        +string solutionId «Required, Ref»
        +string testCaseId «Ref»
        +string environmentId «Ref»
        +Severity severity
        +DefectStatus status
        +string assignedTo
        +string rootCause
    }
    class Release {
        entitySet = "releases"
        +string releaseVersion «Required»
        +string name «Required»
        +string solutionId «Required, Ref»
        +string releaseScope
        +ReleaseStatus status
        +string plannedGoLive «Date»
        +string actualGoLive «stamped»
        +UserId approvedBy «stamped»
    }
    class Deployment {
        entitySet = "deployments"
        +string releaseId «Required, Ref»
        +string environmentId «Required, Ref»
        +DeploymentStatus status
        +string startedAt «stamped»
        +string finishedAt «stamped»
        +string executedBy «stamped»
        +string logUrl
        +string notes
    }
    class Environment {
        entitySet = "environments"
        +string name «Required»
        +string solutionId «Ref»
        +EnvironmentType environmentType
        +EnvironmentStatus status
        +string region
        +string url «http(s)»
        +string purpose
    }
    class Alert {
        entitySet = "alerts"
        +string summary «Required»
        +string solutionId «Ref»
        +string environmentId «Ref»
        +string source
        +Severity severity
        +AlertStatus status
        +string details
        +string raisedAt «stamped»
        +UserId acknowledgedBy «stamped»
        +string resolvedAt «stamped»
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

    Solution "1" <-- "*" Project : solutionId
    Solution "1" <-- "*" Release : solutionId
    Solution "1" <-- "*" TestPlan : solutionId
    Solution "1" <-- "*" Defect : solutionId
    Solution "1" <-- "*" Environment : solutionId
    Solution "1" <-- "*" Alert : solutionId
    Project "1" <-- "*" Task : projectId
    Task "0..1" <-- "*" Task : dependencyTaskId
    Release "0..1" <-- "*" TestPlan : releaseId
    TestPlan "1" <-- "*" TestCase : planId
    TestCase "0..1" <-- "*" Defect : testCaseId
    Release "1" <-- "*" Deployment : releaseId
    Environment "1" <-- "*" Deployment : environmentId
    Environment "0..1" <-- "*" Defect : environmentId
    Environment "0..1" <-- "*" Alert : environmentId
    User ..> Principal : principalOf()
```

Every business entity mixes in `EntityKey` (`id`, `tenantId`, both «System») and `AuditTrail` (`createdBy`, `modifiedBy`, `createdAt`, `modifiedAt`). The diagram leaves them out so it stays readable. Fields marked «stamped» are set by `applyLifecycleStamps` when the status changes; clients cannot write them.

### Domain services

```mermaid
classDiagram
    class validateEntity~T~ {
        <<function>>
        +FieldError[] validateEntity(T value)
        Required · Range · Code · DateValue · end ≥ start · finishedAt ≥ startedAt · no self-dependency · http(s) URL
    }
    class StatusPolicy {
        +allowed(SolutionStage, SolutionStage) bool
        +allowed(ReleaseStatus, ReleaseStatus) bool
        +allowed(DeploymentStatus, DeploymentStatus) bool
        +isTerminal(E) bool
        +needsApproval(E) bool
        +check(T before, T after, Principal actor)
        +checkInitial(T value, Principal actor)
    }
    class QualityGate {
        +double minPassRate = 95
        +evaluate(TestCase[] cases, Defect[] defects) ReleaseReadiness
        +isBlocking(Defect)$ bool
    }
    class ReleaseReadiness {
        <<value object>>
        +long testCases
        +long passed
        +long failed
        +long notExecuted
        +double passRate
        +long blockingDefects
        +string[] blockers
        +bool ready
    }
    class applyLifecycleStamps~T~ {
        <<function>>
        +applyLifecycleStamps(ref T item, T before, Principal actor, string nowIso)
    }
    class AlmException {
        +ErrorKind kind
        +string messageKey
        +string[] args
        +FieldError[] fieldErrors
    }
    QualityGate ..> ReleaseReadiness : creates
    AlmException <|-- ValidationException
    AlmException <|-- NotFoundException
    AlmException <|-- ConflictException
    AlmException <|-- AuthenticationException
    AlmException <|-- AccessDeniedException
    AlmException <|-- AccountLockedException
    AlmException <|-- StorageUnavailableException
```

A defect blocks a release when its severity is `high` or `critical` and its status is not `fixed`, `closed` or `deferred`. The gate passes when all of the following hold:

- there is at least one test case
- no test case has failed
- the pass rate is at least `minPassRate`
- there are no blocking defects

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
        +string timestamp
        +Json payload
        +string previousStatus
        +status() string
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
    class ReleaseReadinessUseCase {
        +readiness(Principal, id) ReleaseReadiness
        +evaluate(Release) ReleaseReadiness
        +releaseRule(...)
        +deploymentRule(...)
    }
    class EntityController~T~
    class DocumentRepository~T~
    ManageEntitiesUseCase ..|> IManageEntities
    ManageEntitiesUseCase --> IRepository
    ManageEntitiesUseCase --> IEventPublisher
    ManageEntitiesUseCase o-- EntityRule
    ReleaseReadinessUseCase --> QualityGate
    ReleaseReadinessUseCase --> IRepository
    ReleaseReadinessUseCase ..> EntityRule : provides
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

The container registers `releaseRule` on `ManageEntitiesUseCase!Release` and `deploymentRule` on `ManageEntitiesUseCase!Deployment`. It also subscribes the integration handlers to the event bus (section 4.4).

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

### 4.2 Approving a release (quality gate)

```mermaid
sequenceDiagram
    actor RM as Release Manager
    participant UI as Object page (Approve action)
    participant P as ApiPipeline
    participant UC as ManageEntitiesUseCase~Release~
    participant SP as StatusPolicy
    participant RR as ReleaseReadinessUseCase
    participant QG as QualityGate
    participant Repo as Repositories
    participant E as InProcessEventBus

    RM->>UI: Approve
    UI->>P: PATCH /api/v1/alm/releases/REL-0004 {status: approved}
    P->>UC: update(principal, id, json)
    UC->>UC: requireScope(Edit), applyJson, validateEntity, references
    UC->>SP: check(before, after, actor)
    Note over SP: inTest → approved allowed?<br/>approved needs Approve scope
    UC->>RR: releaseRule(actor, before, after)
    RR->>Repo: test plans of release → test cases; defects of solution
    RR->>QG: evaluate(cases, defects)
    alt gate not passed
        QG-->>RR: ready = false, blockers
        RR-->>P: AlmException(conflict, error.qualityGate, details gate.*)
        P-->>UI: 409 localized message + blockers
        UI->>UI: message popover
    else gate passed
        UC->>UC: applyLifecycleStamps (approvedBy)
        UC->>Repo: save(release)
        UC->>E: publish("releases.updated", previousStatus = inTest)
        P-->>UI: 200 release
    end
```

### 4.3 Creating a deployment (deployment gate)

```mermaid
sequenceDiagram
    participant UI as Object page (create)
    participant UC as ManageEntitiesUseCase~Deployment~
    participant RR as ReleaseReadinessUseCase
    participant Repo as Repositories

    UI->>UC: POST /api/v1/alm/deployments {releaseId, environmentId}
    UC->>UC: validate, references, StatusPolicy.checkInitial
    UC->>RR: deploymentRule(actor, none, deployment)
    RR->>Repo: release, environment
    alt release draft / rolledBack / archived
        RR-->>UI: 409 error.deploymentGate.release
    else environment prod and release not approved or deployed
        RR-->>UI: 409 error.deploymentGate.production
    else environment down or decommissioned
        RR-->>UI: 409 error.deploymentGate.environment
    else ok
        UC->>Repo: save(deployment)
        UC-->>UI: 201 Location + entity
    end
```

### 4.4 Integration events

```mermaid
sequenceDiagram
    participant UC as ManageEntitiesUseCase~T~
    participant E as InProcessEventBus
    participant H as Container handlers
    participant G as IIntegrationGateway
    participant R as ManageEntitiesUseCase~Release~

    UC->>E: publish(DomainEvent{topic, payload, previousStatus})
    E->>H: subscribers by prefix
    alt releases.updated and enteredStatus(approved)
        H->>G: trigger("cicd-pipeline", release)
    else deployments.* and enteredStatus(failed)
        H->>G: trigger("itsm-incident", deployment)
    else deployments.* and enteredStatus(succeeded), env prod, release approved
        H->>R: status = deployed, actualGoLive = today
    else alerts.created, severity critical, not resolved or closed
        H->>G: trigger("itsm-incident", alert)
    end
    Note over H: enteredStatus is true only when the status changed,<br/>so re-saving an object does not trigger again
```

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
    U->>AR: PATCH /api/... + X-CSRF-Token
    AR->>B: forward with Authorization: Bearer <XSUAA JWT>
    B->>B: verify RS256 with verificationkey, map <xsappname>.Scope
    B-->>AR: 200
    AR-->>U: 200
```

## 5. State machines

### 5.1 Solution stage

Solutions advance one stage at a time; any active stage can be retired.

```mermaid
stateDiagram-v2
    [*] --> explore
    explore --> design
    design --> build
    build --> test
    test --> deploy
    deploy --> run
    explore --> retire
    design --> retire
    build --> retire
    test --> retire
    deploy --> retire
    run --> retire
    retire --> [*]
```

### 5.2 Release lifecycle

```mermaid
stateDiagram-v2
    [*] --> draft
    draft --> planned
    draft --> archived
    planned --> inTest
    planned --> draft
    planned --> archived
    inTest --> approved : Approve scope + quality gate
    inTest --> planned
    approved --> deployed : manual or successful prod deployment
    approved --> inTest
    deployed --> rolledBack : Approve scope
    deployed --> archived
    rolledBack --> inTest
    rolledBack --> archived
    archived --> [*]
    note right of approved
        approvedBy is stamped;
        triggers the CI/CD pipeline
        through IIntegrationGateway
    end note
```

### 5.3 Deployment lifecycle

```mermaid
stateDiagram-v2
    [*] --> scheduled
    scheduled --> running : startedAt, executedBy
    scheduled --> failed
    running --> succeeded : finishedAt
    running --> failed : finishedAt, ITSM incident
    succeeded --> reverted : Approve scope
    failed --> scheduled
    failed --> reverted : Approve scope
    reverted --> [*]
```

The other lifecycles move freely between their values until they reach a terminal state:

| Entity | Terminal states |
|--------|-----------------|
| Project | `completed`, `cancelled` |
| Task | `cancelled` |
| Test plan | `archived` |
| Test case | `obsolete` |
| Defect | `closed` |
| Environment | `decommissioned` |
| Alert | `closed` |

## 6. Frontend structure (OpenUI5, Fiori 3)

```mermaid
flowchart LR
    Component["Component.js<br/>models, route guard, unauthorized handling"]
    subgraph views["view / controller"]
        App["App (ShellBar, notifications, user menu)"]
        Login
        Launchpad["Launchpad (attention strips, upcoming releases,<br/>pass rate, grouped tiles)"]
        List["EntityList (list report, deep-link filters)"]
        Detail["EntityDetail (object page, quick actions,<br/>quality gate panel, related objects)"]
        Users["Users (IAM, roles, audit)"]
        Help["Help (21 topics, context help)"]
    end
    subgraph model
        api["api.js (fetch, JWT, CSRF, mock)"]
        session["session.js (token, scopes, refresh)"]
        formatter["formatter.js (per-enum value states, pass rate)"]
        mock["mockServer.js + localService/"]
    end
    i18n["i18n en / de"]
    Component --> App
    Component --> session
    App --> Launchpad & List & Detail & Users & Help & Login
    List & Detail -->|"$metadata drives columns, forms and related sections"| api
    Detail -->|"releases/{id}/readiness"| api
    Launchpad -->|overview| api
    session --> api
    api -.mock=true.-> mock
    views --> i18n
```

## 7. Deployment diagram

```mermaid
flowchart TB
    browser["Browser<br/>Fiori 3 app"]
    subgraph local["Local / stand-alone"]
        be1["uim-alm-platform-service :8160<br/>serves /api + ../frontend"]
        st1[("memory | file | PostgreSQL | MongoDB")]
        be1 --> st1
    end
    subgraph btp["SAP BTP Cloud Foundry (mta.yaml)"]
        ar["alm-approuter<br/>approuter.nodejs + resources/ (Fiori)"]
        be2["alm-backend<br/>binary_buildpack"]
        xs[["alm-xsuaa"]]
        db[("alm-db<br/>postgresql-db")]
        ext["CI/CD pipeline · ITSM<br/>(destinations)"]
        ar -->|destination alm-backend, forwardAuthToken| be2
        ar --- xs
        be2 --- xs
        be2 --> db
        be2 -.IIntegrationGateway.-> ext
    end
    browser --> be1
    browser --> ar
```
