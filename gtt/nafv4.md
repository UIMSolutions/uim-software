# Global Track and Trace – NAFv4 Views

<!-- markdownlint-disable MD013 MD060 -->

This document describes the GTT service with viewpoints of the NATO Architecture Framework version 4. Class, sequence and state diagrams are in [uml.md](uml.md).

## C1 – Capability Taxonomy

| Capability | Contents |
|------------|----------|
| Shipment tracking | Lifecycle, carrier, transport mode, planned and actual times, last location |
| Delivery monitoring | Inbound and outbound deliveries, proof of delivery |
| Order fulfillment | Purchase and sales orders that follow their deliveries |
| Event processing | Batch ingestion, matching by key or number, out-of-order and early events |
| Process monitoring | Progress by milestones or arrived documents |
| Exception and delay management | Exceptions, overdue documents, attention list, notifications |
| Network and model management | Locations, tracking models with expected events and milestones |
| File storage | Proofs of delivery and other files, attached to objects; digest, quota, audit |
| Identity and tenancy | Sign-in, roles and scopes, users, tenants, audit log |

## C2 – Enterprise Vision

One view of all goods in motion for every organization on the platform, fed by the parties that move them.

| Goal | How the service supports it |
|------|-----------------------------|
| End-to-end visibility | Timeline per document and process |
| Timely reaction | Overdue check, notifications, attention list |
| Many parties, one platform | Isolated tenants; accounts for carriers and devices that can only report |
| Trustworthy records | Events cannot be changed; finished documents are sealed |

## C3 – Capability Dependencies

```mermaid
flowchart LR
  IAM[Identity and tenancy] --> ALL[All capabilities]
  LOC[Network and models] --> SHP[Shipments]
  SHP --> DLV[Deliveries]
  DLV --> ORD[Orders]
  EVT[Event processing] --> SHP
  EVT --> DLV
  EVT --> ORD
  SHP --> PRC[Process monitoring]
  DLV --> PRC
  ORD --> PRC
  SHP --> EXC[Exceptions and delays]
  DLV --> EXC
  ORD --> EXC
```

## L1 – Node Types

| Node | Role |
|------|------|
| Control tower user | Monitors, maintains documents, decides |
| Carrier, partner, device | Reports events |
| Tenant administrator | Users and roles of one organization |
| Platform operator | Lifecycle of the tenants |
| GTT service | Matching, lifecycle rules, monitoring, API |
| Identity provider | Local accounts or SAP XSUAA |
| Document store | Persistence of all tenants |

## L2 – Logical Scenario

1. A tracking specialist creates shipment, deliveries, orders and a process.
2. The carrier reports the departure; shipment, deliveries and orders move, the process makes progress.
3. The planned arrival passes: the shipment is marked overdue and the specialists are notified.
4. The carrier reports arrival and proof of delivery; the order is fulfilled and the process completed.

## L4 – Logical Activities

| Activity | Trigger | Result |
|----------|---------|--------|
| Match event | New event | Document and processes updated, or event kept as not matched |
| Match waiting events | New document | Earlier events applied in the order they happened |
| Follow up | Status change | Deliveries follow the shipment, orders follow the deliveries |
| Check deadlines | Start, then every 5 minutes | Overdue flag, status *delayed*, notification |
| Purge | Same interval | Expired events of finished objects and old notifications removed |
| Onboard tenant | Platform operator | Tenant with its first administrator |

## L7 – Information Model

| Information | Owner | Protection |
|-------------|-------|------------|
| Documents, processes, locations, models | Tenant | Scopes Display, Edit, Model; cancellation and activation need Approve |
| Tracking events | Tenant | Scope Report; unchangeable apart from name, description and sensor data |
| Files | Tenant | Display reads, Report or Edit uploads, Approve deletes files of others; content immutable, SHA-256 digest |
| Users, roles, audit log | Tenant | Scope Admin; passwords stored as PBKDF2 hashes |
| Tenants | Provider | Scope TenantAdmin, only in the provider tenant |

## S1 – Service Taxonomy

| Service | Interface |
|---------|-----------|
| Entity services (8 sets) | `/api/v1/gtt/{set}` |
| Tracking | `gtt/ingest`, `gtt/tracking-events/{id}/reprocess`, `gtt/{set}/{id}/timeline` |
| Overview, search, notifications | `gtt/overview`, `gtt/search`, `gtt/notifications` |
| Files | `/api/v1/files` |
| Web UI | `/ui/*` (HTML, English and German) |
| Session and profile | `/api/v1/auth/*` |
| Identity management | `/api/v1/iam/*` |
| Tenant management | `/api/v1/platform/tenants` |
| Operation | `health`, `metrics`, `openapi.json`, `gtt/$metadata` |

## S3 – Service Interfaces

- JSON over HTTP, described by OpenAPI 3.
- Bearer token (JWT) with tenant and scopes; the tenant is never taken from the request.
- Errors with code, message key, localized message and field details.
- Outbound: a gateway port called on exceptions; the supplied adapter only logs.

## S4 – Service Functions

```mermaid
flowchart LR
  R[Request] --> P[Token · tenant · scope]
  P --> D[Defaults and derivations]
  D --> V[Validation · references]
  V --> L[Lifecycle rules]
  L --> S[Save]
  S --> E[Domain event]
  E --> K[Matching · follow-ups]
  E --> N[Notifications]
```

## P1 – Resource Types

| Resource | Technology |
|----------|------------|
| Backend | D, vibe.d 0.10.7 |
| Web UI | Diet templates, tabler.io 1.0, htmx 2; server-side session, CSRF token |
| Frontend | OpenUI5 1.120, SAP Fiori 3 |
| Entry point on BTP | SAP approuter, XSUAA |
| Storage | Memory, JSON files, PostgreSQL or MongoDB; file contents in memory or on the filesystem |

## P2 – Resource Structure

```mermaid
flowchart LR
  B[Browser] --> A[Approuter]
  A --> S[GTT service]
  C[Carrier systems] --> S
  A --> X[(XSUAA)]
  S --> DB[(Document store)]
  S --> FS[(File contents)]
```

## Ar – Constraints and Open Points

| Topic | State |
|-------|-------|
| Subscriptions from other BTP subaccounts | Callbacks of the SAP SaaS Provisioning service are not implemented |
| Scaling | File store and cache assume one instance; use a database without cache for more |
| Files on several instances or Cloud Foundry | Need a shared volume; there is no object store adapter yet |
| Web UI with XSUAA | Not available; the approuter serves the Fiori app |
| EDI (ANSI X12, EDIFACT) | Not included; partners post JSON |
| Audit log | Kept in memory for display; the permanent copy is the service log |
