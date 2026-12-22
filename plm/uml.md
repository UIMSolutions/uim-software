# Product Lifecycle Management – UML Diagrams

<!-- markdownlint-disable MD013 MD060 -->

The diagrams use Mermaid. Source root: `backend/source/uim/platform/plm/`.

## Components

```mermaid
flowchart LR
  FI[Fiori app<br/>OpenUI5] --> AR[Approuter<br/>XSUAA]
  FI -. local .-> HTTP
  ERP[ERP · MES · CAD] --> HTTP
  AR --> HTTP
  BR[Browser] --> WEB
  subgraph Backend[PLM service]
    HTTP[presentation.http<br/>controllers · OpenAPI · $metadata] --> APP[application<br/>use cases]
    WEB[presentation.web<br/>tabler.io · htmx · Diet] --> APP
    CLI[presentation.cli] --> APP
    APP --> DOM[domain<br/>entities · StatusPolicy · PlmEngine]
    APP --> PORTS[ports]
    PER[persistence] -. implements .-> PORTS
    INF[infrastructure<br/>container · security · config · workers] -. implements .-> PORTS
  end
  PER --> DB[(memory · file ·<br/>PostgreSQL · MongoDB)]
  PER --> FS[(file contents)]
  INF --> GW[integration gateway]
```

## Domain model

Key, tenant, description and audit fields are left out. All relations stay within one tenant.

```mermaid
classDiagram
  direction LR
  class Product {
    +productNumber +name +ProductType productType
    +category +baseUnit +revision +brand +gtin
    +netWeight +weightUnit +validFrom +validTo +productManager
    +releasedBy +releasedAt +openChanges
    +ProductStatus status
  }
  class ProductStructure {
    +productId +NodeType nodeType +parentNodeId +componentProductId
    +position +quantity +mandatory +level
    +revision +ReleaseStatus status
  }
  class BillOfMaterial {
    +bomNumber +productId +BomType bomType +plant
    +baseQuantity +baseUnit +components +componentCount +validFrom
    +revision +releasedBy +releasedAt +ReleaseStatus status
  }
  class Specification {
    +specificationNumber +productId +SpecificationType specificationType
    +property +targetValue +lowerLimit +upperLimit +unit
    +testMethod +complianceStandard
    +revision +ReleaseStatus status
  }
  class Recipe {
    +recipeNumber +productId +RecipeType recipeType
    +ingredients +ingredientCount +yieldValue +yieldUnit
    +batchSize +batchUnit +shelfLifeDays +storageConditions +instructions
    +revision +ReleaseStatus status
  }
  class Document {
    +documentNumber +productId +DocumentType documentType
    +language +author +fileName +validUntil
    +revision +ReleaseStatus status
  }
  class ChangeRequest {
    +changeNumber +productId +ChangeType changeType +Priority priority
    +reason +impact +requestedBy +assignedTo
    +affectedBomIds +affectedSpecificationIds +affectedRecipeIds +affectedDocumentIds
    +dueDate +overdue +decidedBy +decidedAt +implementedAt
    +ChangeStatus status
  }
  class Collaboration {
    +productId +CollaborationType collaborationType +Priority priority
    +assignedTo +participants +relatedDocumentId +relatedChangeRequestId
    +dueDate +overdue +resolution +resolvedAt
    +CollaborationStatus status
  }
  Product "1" <-- "*" BillOfMaterial : productId
  BillOfMaterial "*" --> "*" Product : components (id:qty unit)
  Product "1" <-- "*" ProductStructure : productId
  ProductStructure "0..1" <-- "*" ProductStructure : parentNodeId
  ProductStructure "*" --> "0..1" Product : componentProductId
  Product "1" <-- "*" Specification
  Product "1" <-- "*" Recipe
  Recipe "*" --> "*" Product : ingredients
  Product "0..1" <-- "*" Document
  Product "1" <-- "*" ChangeRequest
  ChangeRequest "*" --> "*" BillOfMaterial : affected
  ChangeRequest "*" --> "*" Specification : affected
  ChangeRequest "*" --> "*" Recipe : affected
  ChangeRequest "*" --> "*" Document : affected
  Product "1" <-- "*" Collaboration
  Collaboration "*" --> "0..1" Document : relatedDocumentId
  Collaboration "*" --> "0..1" ChangeRequest : relatedChangeRequestId
```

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

Scopes: `Display`, `Collaborate`, `Edit`, `Approve`, `Admin`, `TenantAdmin`. Built-in roles: Viewer, Collaborator, ProductEngineer, ChangeManager, Administrator, PlatformOperator.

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
  class PlmOperationsUseCase {
    +bomRule() +productRule() +changeRule() +structureRule()
    +changeApproved() +changeImplemented() +recountChanges()
    +explosion() +whereUsed() +impact() +recalculate() +housekeeping()
  }
  class PlmEngine { +parseLines() +nextRevision() +createsCycle() +explode() +isOverdue() }
  class StatusPolicy { +allowed() +needsApproval() +needsEdit() +check() +checkInitial() }
  class OverviewUseCase { +overview() +attention() }
  class GlobalSearchUseCase { +search() }
  class NotificationsUseCase { +notifyUser() +broadcast() +inbox() +purge() }
  IManageEntities <|.. ManageEntitiesUseCase
  ManageEntitiesUseCase --> IRepository
  ManageEntitiesUseCase --> IEventPublisher
  ManageEntitiesUseCase ..> StatusPolicy
  ManageEntitiesUseCase ..> PlmOperationsUseCase : rules · derivations
  PlmOperationsUseCase --> IRepository
  PlmOperationsUseCase ..> PlmEngine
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
  class IBlobStore { <<interface>> +put() +get() +remove() +purgeTenant() }
  class ManageFilesUseCase { +list() +upload() +download() +describe() +remove() +usage() }
  ManageFilesUseCase --> IBlobStore
  IBlobStore <|.. MemoryBlobStore
  IBlobStore <|.. FileSystemBlobStore
```

`DocumentRepository` stores each object under `tenant:id`, so equal ids in two tenants never meet. The container wires the processes: it subscribes to `change-requests.*`, `collaborations.*`, `products.updated` and the release events of the releasable objects. It then calls `PlmOperationsUseCase`, the notifications and the gateway.

## Sequence: a change request is approved and implemented

```mermaid
sequenceDiagram
  actor M as Change manager
  actor E as Engineer
  participant API as ChangeRequest use case
  participant SP as StatusPolicy
  participant Bus as Event bus
  participant Ops as PlmOperationsUseCase
  participant N as Notifications
  M->>API: PATCH change-requests/ECR-1000 {status: approved}
  API->>SP: check(before, after, manager)
  SP-->>API: ok (Approve scope)
  API->>API: stamps decidedBy / decidedAt
  API->>Bus: change-requests.updated
  Bus->>Ops: changeApproved(ECR-1000)
  Ops->>Ops: BOM-1000 released → inReview, revision B → C (system posting)
  Bus->>N: notify requester (approved), assignee (to implement)
  E->>API: PATCH boms/BOM-1000 {components}
  E->>API: PATCH change-requests/ECR-1000 {status: implemented}
  API->>SP: check (Edit scope)
  API->>Bus: change-requests.updated
  Bus->>Ops: changeImplemented(ECR-1000)
  Ops->>Ops: BOM-1000 inReview → released, releasedBy = decider
  Bus->>N: broadcast implemented; gateway change-implemented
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

Statuses in **bold** need the Approve scope. Implemented and closed change requests need Edit.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> inDesign
  inDesign --> inReview
  inReview --> inDesign
  inReview --> released : release **
  released --> inReview : revise **
  released --> phaseOut : **
  released --> blocked : **
  phaseOut --> released : **
  blocked --> released : **
  phaseOut --> blocked : **
  blocked --> phaseOut
  inDesign --> obsolete : **
  inReview --> obsolete : **
  phaseOut --> obsolete : **
  blocked --> obsolete : **
  obsolete --> [*]
```

Product. A finished or semi-finished product needs a released BOM before it is released. It cannot become obsolete while it is still used.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> draft
  draft --> inReview
  inReview --> draft
  inReview --> released : release **
  released --> inReview : revise ** (next revision)
  draft --> obsolete : **
  inReview --> obsolete : **
  released --> obsolete : **
  obsolete --> [*]
```

Structures, BOMs, specifications, recipes and documents. A released version is locked: only its status can change.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> draft
  draft --> submitted : reason required
  submitted --> draft
  submitted --> inReview
  inReview --> submitted
  submitted --> approved : **
  inReview --> approved : **
  submitted --> rejected : **
  inReview --> rejected : **
  approved --> implemented : Edit
  rejected --> draft
  rejected --> closed : Edit
  implemented --> closed : Edit
  draft --> cancelled
  submitted --> cancelled
  approved --> cancelled : **
  closed --> [*]
  cancelled --> [*]
```

Change request.

```mermaid
stateDiagram-v2
  direction LR
  [*] --> open
  open --> inProgress
  inProgress --> open
  open --> resolved
  inProgress --> resolved
  resolved --> inProgress : reopen
  resolved --> closed
  open --> cancelled
  inProgress --> cancelled
  closed --> [*]
  cancelled --> [*]
```

Collaboration. Closed and cancelled collaborations are purged after the retention of the tenant.

## Deployment

```mermaid
flowchart TB
  subgraph BTP[SAP BTP · Cloud Foundry]
    A[plm-approuter] --> B[plm-backend]
    A --> X[(XSUAA)]
    B --> P[(PostgreSQL)]
  end
  subgraph K8s[Kubernetes]
    S[Service :8131] --> D[Deployment plm]
    D --> V[(Volume: file store · files)]
    D --> C[ConfigMap · Secret]
  end
```
