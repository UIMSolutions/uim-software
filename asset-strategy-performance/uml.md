# Asset Strategy and Performance Management – UML Diagrams

<!-- markdownlint-disable MD013 MD060 -->

The diagrams use Mermaid. Source root: `backend/source/uim/platform/asset_strategy_performance/`.

## Components

```mermaid
flowchart LR
  FI[Fiori app<br/>OpenUI5] --> AR[Approuter<br/>XSUAA]
  FI -. local .-> HTTP
  EAM[EAM · CMMS · IoT] --> HTTP
  AR --> HTTP
  BR[Browser] --> WEB
  subgraph Backend[ASPM service]
    HTTP[presentation.http<br/>controllers · OpenAPI · $metadata] --> APP[application<br/>use cases]
    WEB[presentation.web<br/>tabler.io · htmx · Diet] --> APP
    CLI[presentation.cli] --> APP
    APP --> DOM[domain<br/>entities · StatusPolicy · AspEngine]
    APP --> PORTS[ports]
    PER[persistence] -. implements .-> PORTS
    INF[infrastructure<br/>container · security · config · workers] -. implements .-> PORTS
  end
  PER --> DB[(memory · file ·<br/>PostgreSQL · MongoDB)]
  PER --> FS[(file contents)]
  INF --> GW[integration gateway]
```

## Domain model

Key, tenant, description and audit fields are left out. All relations stay within one tenant. Fields marked *(system)* are calculated.

```mermaid
classDiagram
  direction LR
  class Location {
    +locationNumber +name +LocationType locationType +parentLocationId
    +plant +address +building +floor +room
    +level (system) +equipmentCount (system)
    +LocationStatus status
  }
  class Model {
    +modelNumber +name +manufacturer +ModelCategory category
    +modelVersion +isoStandard +supportedIndicators +designLifeYears
    +equipmentCount (system) +publishedBy +publishedAt
    +ModelStatus status
  }
  class Equipment {
    +equipmentNumber +name +modelId +locationId +serialNumber
    +manufacturer +operatorName +installationDate +commissioningDate +warrantyEndDate
    +MaintenanceStrategy maintenanceStrategy +maintenanceIntervalDays
    +lastMaintenanceDate +nextMaintenanceDate +maintenanceOverdue (system)
    +Criticality criticality (system) +riskScore (system)
    +highestRpn (system) +openFailureModes (system) +IndicatorStatus conditionStatus (system)
    +EquipmentStatus status
  }
  class Function {
    +name +equipmentId +FunctionType functionType
    +operatingContext +performanceStandard +failureDefinition +redundant
    +FunctionStatus status
  }
  class FailureMode {
    +name +equipmentId +modelId +functionId +FailureCategory category
    +cause +effect +detectionMethod +mitigation
    +severity +occurrence +detection
    +riskPriorityNumber (system) +RiskLevel riskLevel (system)
    +assignedTo +dueDate +overdue +decidedBy +decidedAt
    +FailureModeStatus status
  }
  class Assessment {
    +name +equipmentId +AssessmentType assessmentType
    +likelihood +safetyImpact +environmentalImpact +productionImpact +costImpact
    +consequence (system) +score (system) +RiskLevel riskLevel (system) +Criticality criticality (system)
    +findings +recommendations +assessedBy +assessmentDate +nextReviewDate +overdue
    +approvedBy +approvedAt
    +AssessmentStatus status
  }
  class Instruction {
    +instructionNumber +name +equipmentId +modelId +failureModeId
    +InstructionType instructionType +Priority priority
    +steps +stepCount (system) +safetyNotes +requiredTools +estimatedHours +intervalDays
    +effectiveDate +revision +releasedBy +releasedAt
    +ReleaseStatus status
  }
  class Indicator {
    +name +equipmentId +IndicatorType indicatorType +unit
    +currentValue +measuredAt +previousValue (system)
    +thresholdWarning +thresholdCritical +ThresholdDirection direction
    +breaches (system) +IndicatorStatus status (system)
  }
  Location "0..1" <-- "*" Location : parentLocationId
  Location "1" <-- "*" Equipment : locationId
  Model "0..1" <-- "*" Equipment : modelId
  Equipment "1" <-- "*" Function
  Equipment "0..1" <-- "*" FailureMode
  Model "0..1" <-- "*" FailureMode
  Function "0..1" <-- "*" FailureMode : functionId
  Equipment "1" <-- "*" Assessment
  Equipment "0..1" <-- "*" Instruction
  Model "0..1" <-- "*" Instruction
  FailureMode "0..1" <-- "*" Instruction : failureModeId
  Equipment "1" <-- "*" Indicator
```

A failure mode and an instruction need an equipment or a model. The function of a failure mode must belong to the same equipment, and so must the failure mode of an instruction.

### Calculations (`AspEngine`)

| Value | Rule |
|-------|------|
| `riskPriorityNumber` | severity × occurrence × detection (1–1000) |
| `riskLevel` of a failure mode | critical from RPN 300 or severity 9+, high from RPN 150 or severity 8, medium from RPN 60, otherwise low |
| `consequence` | worst of safety, environmental, production and cost impact |
| `score` / `riskLevel` of an assessment | likelihood × consequence; critical from 15, high from 10, medium from 5 |
| `criticality` | high from score 12 or safety / environmental impact 5, medium from score 6, otherwise low |
| indicator `status` | thresholds above or below; unknown without a reading |
| `conditionStatus` | worst status of the indicators of the equipment |
| `nextMaintenanceDate` | last maintenance + interval, if empty |
| `revision` | A → B … Z → AA, 01 → 02 on revise |

## Tenancy and identity

```mermaid
classDiagram
  direction LR
  class Tenant { +id +name +TenantStatus status +maxUsers +retentionDays }
  class User { +username +passwordHash +roles +language +failedLogins +lockedUntil }
  class RoleDefinition { +name +scopes }
  class StoredFile { +name +contentType +size +sha256 +entitySet +entityId }
  class Notification { +recipient +requiredScope +severity +messageKey +entitySet +entityId }
  Tenant "1" o-- "*" User
  Tenant "1" o-- "*" RoleDefinition
  Tenant "1" o-- "*" Notification
  Tenant "1" o-- "*" StoredFile
  User "*" --> "*" RoleDefinition : built-in or custom
```

Scopes: `Display`, `Collaborate`, `Edit`, `Approve`, `Admin`, `TenantAdmin`. Built-in roles: Viewer, Technician, ReliabilityEngineer, AssetManager, Administrator, PlatformOperator.

## Use cases and ports

```mermaid
classDiagram
  direction TB
  class IManageEntities~T~ { <<interface>> +list() +get() +create() +update() +remove() +statusCounts() }
  class IRepository~T~ { <<interface>> +findAll(tenant) +tryFind(tenant, id) +save() +remove(tenant, id) }
  class IDocumentStore { <<interface>> +all() +find() +upsert() +remove() }
  class IEventPublisher { <<interface>> +publish() }
  class IIntegrationGateway { <<interface>> +trigger() }
  class ManageEntitiesUseCase~T~ { +addDerivation() +addRule() }
  class AspOperationsUseCase {
    +numberDerivation() +locationDerivation() +equipmentDerivation() +failureModeDerivation()
    +assessmentDerivation() +instructionDerivation() +indicatorDerivation()
    +locationRule() +equipmentRule() +equipmentAliveRule() +failureModeRule() +assessmentRule() +instructionRule()
    +refreshEquipment() +recountLocation() +recountModel() +assessmentApproved()
    +riskProfile() +locationEquipment() +riskMatrix() +housekeeping()
  }
  class AspEngine {
    +riskPriorityNumber() +failureRisk() +consequenceOf() +matrixRisk() +criticalityOf()
    +indicatorStatus() +worst() +nextMaintenance() +isMaintenanceOverdue() +isReviewOverdue() +nextRevision()
  }
  class StatusPolicy { +allowed() +isTerminal() +needsApproval() +needsEdit() +check() +checkInitial() }
  class OverviewUseCase { +overview() +attention() }
  class GlobalSearchUseCase { +search() }
  class NotificationsUseCase { +notifyUser() +broadcast() +inbox() +purge() }
  IManageEntities <|.. ManageEntitiesUseCase
  ManageEntitiesUseCase --> IRepository
  ManageEntitiesUseCase --> IEventPublisher
  ManageEntitiesUseCase ..> StatusPolicy
  ManageEntitiesUseCase ..> AspOperationsUseCase : rules · derivations
  AspOperationsUseCase --> IRepository
  AspOperationsUseCase ..> AspEngine
  OverviewUseCase --> IRepository
  OverviewUseCase ..> AspOperationsUseCase : riskMatrix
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
  class IBlobStore { <<interface>> +put() +get() +remove() +purgeTenant() }
  class ManageFilesUseCase { +list() +upload() +download() +describe() +remove() +usage() }
  ManageFilesUseCase --> IBlobStore
  IBlobStore <|.. MemoryBlobStore
  IBlobStore <|.. FileSystemBlobStore
```

`DocumentRepository` stores each object under `tenant:id`, so equal ids in two tenants never meet. The container wires the processes: it subscribes to `equipment.*`, `failure-modes.*`, `assessments.*`, `indicators.*`, `instructions.updated` and `models.updated`. It then calls the roll-ups of `AspOperationsUseCase`, the notifications and the gateway.

## Sequence: an assessment is approved

```mermaid
sequenceDiagram
  actor T as Technician
  actor M as Asset manager
  participant API as Assessment use case
  participant Ops as AspOperationsUseCase
  participant SP as StatusPolicy
  participant Bus as Event bus
  participant N as Notifications
  T->>API: POST assessments {equipmentId: EQ-1001, likelihood 3, safetyImpact 5, …}
  API->>Ops: assessmentDerivation → consequence 5, score 15, riskLevel critical, criticality high
  T->>API: PATCH {status: completed}
  API->>Bus: assessments.updated
  Bus->>N: broadcast to Approve (assessment completed)
  M->>API: PATCH {status: approved, nextReviewDate}
  API->>Ops: assessmentRule (findings and next review date required)
  API->>SP: check(before, after, manager)
  SP-->>API: ok (Approve scope)
  API->>API: stamps approvedBy / approvedAt
  API->>Bus: assessments.updated
  Bus->>Ops: assessmentApproved → previous approved assessment archived
  Bus->>Ops: refreshEquipment(EQ-1001) → criticality high, riskScore 15
  Bus->>N: notify assessor (approved); equipment critical → broadcast, gateway equipment-critical
```

## Sequence: a critical reading

```mermaid
sequenceDiagram
  actor T as Technician
  participant API as Indicator use case
  participant Ops as AspOperationsUseCase
  participant Bus as Event bus
  participant N as Notifications
  T->>API: PATCH indicators/IND-1001 {currentValue: 7.5}
  API->>Ops: indicatorDerivation → previousValue, measuredAt, status critical, breaches + 1
  API->>Bus: indicators.updated
  Bus->>Ops: refreshEquipment(EQ-1001) → conditionStatus critical
  Bus->>N: broadcast to Collaborate (indicator critical), gateway indicator-critical
```

## Sequence: sign-in with tenant

```mermaid
sequenceDiagram
  actor U as User
  participant FE as Fiori app / web UI
  participant Auth as AuthenticationUseCase
  participant T as TenantDirectory
  participant R as User repository
  U->>FE: tenant, user name, password
  FE->>Auth: POST auth/login
  Auth->>T: active(tenant)?
  T-->>Auth: yes
  Auth->>R: find(tenant, user)
  Auth->>Auth: PBKDF2 check, lockout counter
  Auth-->>FE: JWT {sub, tid, scopes, exp}
  FE->>FE: session model, language, polling of notifications
```

## State machines

Transitions marked **\*\*** need the Approve scope. Terminal states seal the object.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> underConstruction
  [*] --> active
  underConstruction --> active
  active --> inactive
  inactive --> active
  underConstruction --> decommissioned : **
  active --> decommissioned : **
  inactive --> decommissioned : **
  decommissioned --> [*]
```

Functional location. It can only be decommissioned when no equipment in service is installed there.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> draft
  draft --> published : **
  published --> draft
  draft --> obsolete : **
  published --> obsolete : **
  obsolete --> [*]
```

Model. New equipment cannot use an obsolete model.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> planned
  planned --> active
  active --> inMaintenance
  active --> standby
  inMaintenance --> active
  inMaintenance --> standby
  standby --> active
  standby --> inMaintenance
  planned --> decommissioned : **
  active --> decommissioned : **
  inMaintenance --> decommissioned : **
  standby --> decommissioned : **
  decommissioned --> [*]
```

Equipment.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> identified
  identified --> analyzed
  analyzed --> identified
  identified --> mitigationPlanned : mitigation required
  analyzed --> mitigationPlanned
  mitigationPlanned --> analyzed
  mitigationPlanned --> mitigated
  mitigated --> mitigationPlanned
  identified --> accepted : **
  analyzed --> accepted : **
  mitigationPlanned --> accepted : **
  accepted --> analyzed : **
  identified --> closed : Edit
  analyzed --> closed : Edit
  mitigationPlanned --> closed : Edit
  mitigated --> closed : Edit
  accepted --> closed : Edit
  closed --> [*]
```

Failure mode. Open failure modes (identified, analyzed, mitigation planned) count towards the highest RPN of the equipment.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> draft
  draft --> inProgress
  inProgress --> draft
  draft --> completed
  inProgress --> completed
  completed --> inProgress
  completed --> approved : ** findings, review date
  completed --> rejected : **
  rejected --> inProgress
  approved --> archived : ** (or a newer approval)
  rejected --> archived
  archived --> [*]
```

Assessment. An approved assessment is locked; archived assessments are purged after the retention of the tenant.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> draft
  draft --> inReview
  inReview --> draft
  inReview --> released : release ** (at least one step)
  released --> inReview : revise ** (next revision)
  draft --> obsolete : **
  inReview --> obsolete : **
  released --> obsolete : **
  obsolete --> [*]
```

Maintenance instruction. A released version is locked: only its status can change.

The indicator status is calculated (unknown → normal ↔ warning ↔ critical); functions can switch freely between operational, degraded, failed and unknown.

## Deployment

```mermaid
flowchart TB
  subgraph BTP[SAP BTP · Cloud Foundry]
    A[asp-approuter] --> B[asp-backend]
    A --> X[(XSUAA)]
    B --> P[(PostgreSQL)]
  end
  subgraph K8s[Kubernetes]
    S[Service :8105] --> D[Deployment asp]
    D --> V[(Volume: file store · files)]
    D --> C[ConfigMap · Secret]
  end
```
