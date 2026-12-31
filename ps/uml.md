# Project System – UML Diagrams

<!-- markdownlint-disable MD013 MD060 -->

The diagrams use Mermaid. Source root: `backend/source/uim/platform/ps/`.

## Components

```mermaid
flowchart LR
  FI[Fiori app<br/>OpenUI5] --> AR[Approuter<br/>XSUAA]
  FI -. local .-> HTTP
  AR --> HTTP
  BR[Browser<br/>tabler.io · htmx] --> WEB
  AR --> WEB
  EXT[Finance · billing] --> HTTP
  subgraph Backend[PS service]
    HTTP[presentation.http · odata<br/>controllers · OpenAPI · $metadata] --> APP[application<br/>use cases]
    WEB[presentation.web<br/>pages under /ui · sessions] --> APP
    CLI[presentation.cli] --> INF
    APP --> DOM[domain<br/>entities · StatusPolicy · PsEngine]
    APP --> PORTS[ports]
    PER[persistence] -. implements .-> PORTS
    INF[infrastructure<br/>container · security · config · workers] -. implements .-> PORTS
  end
  PER --> DB[(memory · file ·<br/>PostgreSQL · MongoDB)]
  INF --> GW[integration gateway]
```

## Domain model

Key, tenant, description and audit fields are left out. All relations stay within one tenant, and everything below a project within that project. Fields marked *(system)* are calculated.

```mermaid
classDiagram
  direction LR
  class Project {
    +projectDefinition +name +ProjectType projectType
    +companyCode +controllingArea +profitCenter
    +responsiblePerson +projectManager
    +plannedStartDate +plannedFinishDate +actualStartDate +actualFinishDate
    +BillingType billingType +currency +projectProfile +network +budgetControlActive
    +progress (system) +totalPlannedCost (system) +totalActualCost (system) +totalCommittedCost (system)
    +totalBudget (system) +budgetUsage (system) +BudgetHealth budgetHealth (system) +overdue (system)
    +releasedBy +releasedAt
    +ProjectStatus status
  }
  class WBSElement {
    +wbsCode +name +projectId +parentId +WBSElementType elementType
    +isAccountAssignment +isPlanningElement +isBillingElement
    +responsiblePerson +workCenter +profitCenter +costCenter
    +plannedStartDate +plannedFinishDate +actualStartDate +actualFinishDate
    +level (system) +progress (system) +plannedCost (system) +actualCost (system) +overdue (system)
    +WBSElementStatus status
  }
  class NetworkActivity {
    +activityNumber +name +projectId +wbsElementId +predecessors
    +ActivityType activityType +workCenter +controlKey +plannedWork +actualWork
    +plannedStartDate +plannedFinishDate +actualStartDate +actualFinishDate
    +remainingWork (system) +progress (system) +plannedCost (system) +actualCost (system) +overdue (system)
    +ActivityStatus status
  }
  class Milestone {
    +milestoneNumber +name +projectId +wbsElementId +activityId
    +MilestoneCategory category +plannedDate +actualDate +isReached
    +billingAmount +currency +overdue (system)
  }
  class ProjectCost {
    +documentNumber +projectId +wbsElementId +activityId
    +CostCategory costCategory +costElement +postingDate +fiscalYear +period
    +plannedCost +actualCost +committedCost +remainingCost (system) +currency
  }
  class ProjectBudget {
    +projectId +wbsElementId +fiscalYear +validFrom +validTo
    +originalBudget +supplementBudget +returnBudget +transferBudget +currency
    +currentBudget (system) +assignedBudget (system) +availableBudget (system)
    +releasedBy +releasedAt
    +BudgetStatus status
  }
  Project "1" <-- "*" WBSElement
  WBSElement "0..1" <-- "*" WBSElement : parentId
  Project "1" <-- "*" NetworkActivity
  WBSElement "0..1" <-- "*" NetworkActivity
  NetworkActivity "*" --> "*" NetworkActivity : predecessors
  Project "1" <-- "*" Milestone
  WBSElement "0..1" <-- "*" Milestone
  NetworkActivity "0..1" <-- "*" Milestone
  Project "1" <-- "*" ProjectCost
  WBSElement "0..1" <-- "*" ProjectCost
  NetworkActivity "0..1" <-- "*" ProjectCost
  Project "1" <-- "*" ProjectBudget
  WBSElement "0..1" <-- "*" ProjectBudget
```

### Calculations (`PsEngine`, roll-ups in `PsOperationsUseCase`)

| Value | Rule |
|-------|------|
| `progress` of an activity | actual ÷ planned work, at most 99 %; 100 % once confirmed |
| `progress` of a WBS element or project | average of its activities, weighted by planned work |
| costs of a WBS element | cost records of the element and of everything below it |
| `currentBudget` | original + supplement − return + transfer |
| `assignedBudget` | actual + committed costs the budget covers (element with everything below it, fiscal year) |
| `budgetHealth` | warning from 90 %, exceeded above 100 % of the released budget |
| `overdue` | planned date passed while still created or released (milestones: not reached) |

## Tenancy and identity

```mermaid
classDiagram
  direction LR
  class Tenant { +id +name +TenantStatus status +maxUsers +retentionDays }
  class User { +username +passwordHash +roles +language +failedLogins +lockedUntil }
  class RoleDefinition { +name +scopes }
  class Notification { +recipient +requiredScope +severity +messageKey +entitySet +entityId }
  Tenant "1" o-- "*" User
  Tenant "1" o-- "*" RoleDefinition
  Tenant "1" o-- "*" Notification
  User "*" --> "*" RoleDefinition : built-in or custom
```

Scopes: `Display`, `Collaborate`, `Edit`, `Approve`, `Admin`, `TenantAdmin`. Built-in roles: Viewer, TeamMember, ProjectPlanner, ProjectManager, Administrator, PlatformOperator.

## Use cases and ports

```mermaid
classDiagram
  direction TB
  class IRepository~T~ { <<interface>> }
  class IDocumentStore { <<interface>> }
  class IEventPublisher { <<interface>> }
  class IIntegrationGateway { <<interface>> }
  class ManageEntitiesUseCase~T~ { +addRule() +addRemovalRule() }
  class PsOperationsUseCase { +structure() +costReport() +refreshProject() +housekeeping() +recalculate() }
  class PsEngine
  class StatusPolicy { +allowed() +needsApproval() +needsEdit() +check() +checkInitial() }
  ManageEntitiesUseCase --> IRepository
  ManageEntitiesUseCase --> IEventPublisher
  ManageEntitiesUseCase ..> StatusPolicy
  ManageEntitiesUseCase ..> PsOperationsUseCase : rules · derivations
  PsOperationsUseCase --> IRepository
  PsOperationsUseCase ..> PsEngine
  OverviewUseCase --> IRepository
  GlobalSearchUseCase --> IRepository
  NotificationsUseCase --> IRepository
  IRepository <|.. DocumentRepository
  DocumentRepository --> IDocumentStore
  IDocumentStore <|.. MemoryDocumentStore
  IDocumentStore <|.. FileDocumentStore
  IDocumentStore <|.. PostgresDocumentStore
  IDocumentStore <|.. MongoDocumentStore
  IDocumentStore <|.. CachedDocumentStore
  IIntegrationGateway <|.. LoggingIntegrationGateway
```

The container subscribes to the events of all entity sets. Changes made by users refresh the project; the resulting system postings do not trigger another refresh.

## Sequence: a cost is posted

```mermaid
sequenceDiagram
  actor P as Project planner
  participant API as Cost use case
  participant Ops as PsOperationsUseCase
  participant Bus as Event bus
  participant N as Notifications
  P->>API: POST costs {projectId, wbsElementId, actualCost}
  API->>Ops: costDerivation → posting date, fiscal year, currency
  API->>Ops: costRule → project open and released, availability of every covering budget
  alt beyond a released budget and budget control on
    Ops-->>P: 409 budgetExceeded (budget, amount available)
  else available
    API->>Bus: costs.created
    Bus->>Ops: refreshProject → activities, WBS elements, budgets, project
    Ops->>Bus: projects.updated (budgetHealth changed)
    Bus->>N: project manager: budget warning or exceeded
  end
```

## Sequence: a billing milestone is reached

```mermaid
sequenceDiagram
  actor T as Team member
  participant API as Milestone use case
  participant Ops as PsOperationsUseCase
  participant Bus as Event bus
  participant N as Notifications
  T->>API: PATCH milestones/MS-2002 {isReached: true}
  API->>Ops: teamRule (only team fields), milestoneDerivation → actualDate today
  API->>Bus: milestones.updated
  Bus->>N: project manager: amount can be billed
  Bus->>Bus: gateway billing-milestone-reached
```

## Sequence: sign-in with tenant

```mermaid
sequenceDiagram
  actor U as User
  participant FE as Fiori app
  participant Auth as AuthenticationUseCase
  participant T as TenantDirectory
  participant R as User repository
  U->>FE: tenant, user name, password
  FE->>Auth: POST auth/login
  Auth->>T: active(tenant)?
  T-->>Auth: yes
  Auth->>R: find(tenant, user)
  Auth->>Auth: PBKDF2 check, lockout counter
  Auth-->>FE: JWT with tenant and scopes
```

## State machines

Transitions marked **\*\*** need the Approve scope. Closed objects are sealed.

### Project

```mermaid
stateDiagram-v2
  [*] --> created
  created --> released : release **
  released --> technically_completed : complete
  technically_completed --> released : reopen **
  technically_completed --> closed : close **
  created --> locked : lock **
  released --> locked : lock **
  locked --> created : unlock ** (never released)
  locked --> released : unlock ** (released before)
  closed --> [*]
```

### WBS element

```mermaid
stateDiagram-v2
  [*] --> created
  created --> released : project released
  released --> technically_completed
  technically_completed --> released : reopen
  technically_completed --> closed : everything below closed or done
  closed --> [*]
```

### Activity

The project team may only confirm; all other steps need the Edit scope.

```mermaid
stateDiagram-v2
  [*] --> created
  created --> released
  released --> confirmed : confirm (Collaborate)
  confirmed --> released : reopen
  confirmed --> technically_completed
  technically_completed --> confirmed
  confirmed --> closed
  technically_completed --> closed
  closed --> [*]
```

### Budget

```mermaid
stateDiagram-v2
  [*] --> planned
  planned --> approved : approve **
  approved --> planned : back to planned **
  approved --> released : release **
  released --> locked : lock **
  locked --> released : unlock **
```
