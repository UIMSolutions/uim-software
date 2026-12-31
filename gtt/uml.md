# Global Track and Trace – UML Diagrams

<!-- markdownlint-disable MD013 MD060 -->

The diagrams use Mermaid. Source root: `backend/source/uim/platform/gtt/`.

## Components

```mermaid
flowchart LR
  FI[Fiori app<br/>OpenUI5] --> AR[Approuter<br/>XSUAA]
  FI -. local .-> HTTP
  CA[Carriers · devices] --> HTTP
  AR --> HTTP
  BR[Browser] --> WEB
  subgraph Backend[GTT service]
    HTTP[presentation.http<br/>controllers · OpenAPI] --> APP[application<br/>use cases]
    WEB[presentation.web<br/>tabler.io · htmx · Diet] --> APP
    APP --> DOM[domain]
    APP --> PORTS[ports]
    PER[persistence] -. implements .-> PORTS
    INF[infrastructure<br/>container · security · config] -. implements .-> PORTS
  end
  PER --> DB[(memory · file ·<br/>PostgreSQL · MongoDB)]
  PER --> FS[(file contents)]
```

## Domain model

Key, tenant, description and audit fields are left out. All relations stay within one tenant.

```mermaid
classDiagram
  direction LR
  class Shipment {
    +string shipmentNumber
    +string name
    +string carrierName
    +string carrierTrackingId
    +TransportMode transportMode
    +string originLocationId
    +string destinationLocationId
    +datetime plannedDeparture
    +datetime plannedArrival
    +datetime actualDeparture
    +datetime actualArrival
    +text waypoints
    +string trackingModelId
    +ShipmentStatus status
    +boolean overdue
    +datetime lastEventAt
    +string lastLocationId
  }
  class Delivery {
    +string deliveryNumber
    +string name
    +DeliveryType deliveryType
    +string shipmentId
    +string purchaseOrderId
    +string salesOrderId
    +string originLocationId
    +string destinationLocationId
    +string carrierReference
    +text items
    +date plannedDate
    +date actualDate
    +string proofOfDelivery
    +DeliveryStatus status
    +boolean overdue
    +datetime lastEventAt
    +string lastLocationId
  }
  class PurchaseOrder {
    +string orderNumber
    +string name
    +string supplierId
    +string buyerLocationId
    +string supplierLocationId
    +text items
    +date orderDate
    +date expectedDeliveryDate
    +date actualDeliveryDate
    +number totalAmount
    +string currency
    +PurchaseOrderStatus status
    +boolean overdue
    +datetime lastEventAt
    +string lastLocationId
  }
  class SalesOrder {
    +string orderNumber
    +string name
    +string customerId
    +string sellerLocationId
    +string customerLocationId
    +text items
    +date orderDate
    +date requestedDeliveryDate
    +date actualDeliveryDate
    +number totalAmount
    +string currency
    +SalesOrderStatus status
    +boolean overdue
    +datetime lastEventAt
    +string lastLocationId
  }
  class TrackedProcess {
    +string name
    +ProcessType processType
    +string trackingModelId
    +string shipmentIds
    +string deliveryIds
    +string purchaseOrderIds
    +string salesOrderIds
    +string currentMilestone
    +string reachedMilestones
    +integer completionPercent
    +datetime startDate
    +datetime endDate
    +ProcessStatus status
    +datetime lastEventAt
  }
  class TrackingEvent {
    +string name
    +EventType eventType
    +TrackedObjectType trackedObjectType
    +string trackedObjectId
    +string objectNumber
    +datetime eventTimestamp
    +string locationId
    +string latitude
    +string longitude
    +string milestone
    +string reportedBy
    +text sensorData
    +EventStatus status
    +string processingNote
  }
  class Location {
    +string name
    +LocationType locationType
    +string address
    +string postalCode
    +string city
    +string country
    +string latitude
    +string longitude
    +string timezone
    +string sourceSystem
  }
  class TrackingModel {
    +string name
    +TrackedObjectType trackedObjectType
    +text expectedEvents
    +text milestones
    +text correlationRules
    +text exceptionRules
    +string version
    +string activatedBy
    +datetime activatedAt
    +ModelStatus status
  }
  Shipment --> Location : originLocationId
  Shipment --> Location : destinationLocationId
  Shipment --> TrackingModel : trackingModelId
  Delivery --> Shipment : shipmentId
  Delivery --> PurchaseOrder : purchaseOrderId
  Delivery --> SalesOrder : salesOrderId
  Delivery --> Location : originLocationId
  Delivery --> Location : destinationLocationId
  PurchaseOrder --> Location : buyerLocationId
  PurchaseOrder --> Location : supplierLocationId
  SalesOrder --> Location : sellerLocationId
  SalesOrder --> Location : customerLocationId
  TrackedProcess --> TrackingModel : trackingModelId
  TrackingEvent --> Location : locationId
  TrackedProcess --> "*" Shipment : shipmentIds
  TrackedProcess --> "*" Delivery : deliveryIds
  TrackedProcess --> "*" PurchaseOrder : purchaseOrderIds
  TrackedProcess --> "*" SalesOrder : salesOrderIds
  TrackingEvent ..> Shipment : trackedObjectId
  TrackingEvent ..> Delivery : trackedObjectId
  TrackingEvent ..> PurchaseOrder : trackedObjectId
  TrackingEvent ..> SalesOrder : trackedObjectId
  TrackingEvent ..> TrackedProcess : trackedObjectId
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

## Use cases and ports

```mermaid
classDiagram
  direction TB
  class IManageEntities~T~ { <<interface>> +list() +get() +create() +update() +remove() +statusCounts() }
  class IRepository~T~ { <<interface>> +findAll(tenant) +tryFind(tenant, id) +save() +remove(tenant, id) }
  class IDocumentStore { <<interface>> +all() +find() +upsert() +remove() }
  class IEventPublisher { <<interface>> +publish() }
  class ManageEntitiesUseCase~T~ { +addDerivation() +addRule() }
  class TrackingOperationsUseCase { +correlate() +ingest() +reprocess() +timeline() +housekeeping() }
  class TrackingEngine { +apply() +applyToProcess() +isOverdue() }
  class StatusPolicy { +allowed() +check() }
  IManageEntities <|.. ManageEntitiesUseCase
  ManageEntitiesUseCase --> IRepository
  ManageEntitiesUseCase --> IEventPublisher
  ManageEntitiesUseCase ..> StatusPolicy
  TrackingOperationsUseCase --> IRepository
  TrackingOperationsUseCase --> IEventPublisher
  TrackingOperationsUseCase ..> TrackingEngine
  TrackingEngine ..> StatusPolicy
  IRepository <|.. DocumentRepository
  DocumentRepository --> IDocumentStore
  IDocumentStore <|.. MemoryDocumentStore
  IDocumentStore <|.. FileDocumentStore
  IDocumentStore <|.. PostgresDocumentStore
  IDocumentStore <|.. MongoDocumentStore
  IDocumentStore <|.. CachedDocumentStore
  class IFileRepository { <<interface>> +findAll(tenant) +tryFind(tenant, id) +save() +remove(tenant, id) }
  class IBlobStore { <<interface>> +put() +get() +remove() +purgeTenant() }
  class ManageFilesUseCase { +list() +upload() +download() +describe() +remove() +usage() }
  ManageFilesUseCase --> IFileRepository
  ManageFilesUseCase --> IBlobStore
  IFileRepository <|.. DocumentFileRepository
  DocumentFileRepository --> IDocumentStore
  IBlobStore <|.. MemoryBlobStore
  IBlobStore <|.. FileSystemBlobStore
```

`DocumentRepository` stores each object under `tenant:id`, so equal ids of two tenants never meet.

## Sequence: a carrier reports a departure

```mermaid
sequenceDiagram
  actor C as Carrier
  participant H as HTTP pipeline
  participant T as TrackingOperations
  participant M as ManageEntities (events)
  participant B as Event bus
  participant R as Repositories
  participant N as Notifications
  C->>H: POST /gtt/ingest (token)
  H->>H: check token, tenant active
  H->>T: ingest(principal, events)
  loop each event
    T->>M: create(event)
    M->>M: scope Report, defaults, validation, references
    M->>R: save event
    M->>B: tracking-events.created
    B->>T: correlate(event)
    T->>R: find object by key or number
    alt object found
      T->>R: save shipment (in transit)
      T->>B: shipments.updated
      B->>T: deliveries and orders follow
      T->>R: update processes, event = processed / correlated
    else unknown object
      T->>R: event = error, matched when the object is created
    end
    opt status exception
      B->>N: notify users with scope Edit
    end
  end
  T-->>C: accepted, rejected and unmatched events
```

## Sequence: sign-in with tenant

```mermaid
sequenceDiagram
  actor U as User
  participant F as Fiori app
  participant A as AuthenticationUseCase
  participant D as TenantDirectory
  U->>F: tenant, user name, password
  F->>A: POST /auth/login
  A->>D: tenant exists and is active?
  alt unknown tenant, user or wrong password
    A-->>F: 401, the same message for all three
  else tenant suspended or account locked
    A-->>F: error with its own message
  else valid
    A->>A: verify PBKDF2 hash, roles → scopes
    A-->>F: token with tenant and scopes
    F-->>U: home page
  end
```

## State machines

The diagrams show the regular path; events may skip steps, so an order can be received without having been confirmed. Cancelling needs the scope Approve and is possible until the goods are under way, or after a delay or exception. *Exception* can be reached from every open state and is left through the regular transitions.

```mermaid
stateDiagram-v2
  state Shipment {
    [*] --> created
    created --> inTransit
    created --> delivered
    inTransit --> delayed
    delayed --> inTransit
    inTransit --> delivered
    delayed --> delivered
    delivered --> completed
    created --> cancelled
    delayed --> cancelled
    completed --> [*]
  }
```

```mermaid
stateDiagram-v2
  state Delivery {
    [*] --> created
    created --> dispatched
    dispatched --> inTransit
    inTransit --> received
    received --> confirmed
    created --> cancelled
    dispatched --> cancelled
    confirmed --> [*]
  }
```

```mermaid
stateDiagram-v2
  state PurchaseOrder {
    [*] --> po_created
    po_created --> po_confirmed
    po_confirmed --> po_shipped
    po_shipped --> po_received
    po_received --> po_invoiced
    po_invoiced --> [*]
  }
  state SalesOrder {
    [*] --> accepted
    accepted --> picking
    picking --> packing
    packing --> shipped
    shipped --> so_delivered
    so_delivered --> [*]
  }
```

```mermaid
stateDiagram-v2
  state TrackedProcess {
    [*] --> initiated
    initiated --> inProgress
    inProgress --> exception
    exception --> inProgress
    inProgress --> completed
    completed --> [*]
  }
  state TrackingModel {
    [*] --> draft
    draft --> active : Approve
    active --> deprecated
    deprecated --> active : Approve
  }
  state Tenant {
    [*] --> t_active
    t_active --> suspended
    suspended --> t_active
    suspended --> [*] : offboard
  }
```

## Deployment

```mermaid
flowchart TB
  subgraph BTP[SAP BTP · Cloud Foundry]
    A[gtt-approuter] --> B[gtt-backend]
    A --> X[(XSUAA)]
    B --> P[(PostgreSQL)]
  end
  subgraph K8s[Kubernetes]
    S[Service :8115] --> D[Deployment gtt]
    D --> V[(Volume: file store · files)]
    D --> C[ConfigMap · Secret]
  end
```
