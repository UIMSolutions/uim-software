# Product Lifecycle Management – NAF v4 Views

<!-- markdownlint-disable MD013 MD060 -->

This document describes the PLM service using viewpoints of the NATO Architecture Framework version 4. Class, sequence and state diagrams are in [uml.md](uml.md).

## C1 – Capability Taxonomy

| Capability | Contents |
|------------|----------|
| Product management | Product master, product types, lifecycle from design to obsolescence, GTIN, validity |
| Product structure management | Breakdown into assemblies, modules, parts, software and documents; levels; no cycles |
| BOM management | Engineering, manufacturing, sales and service BOMs; component lines; multi-level explosion; where-used |
| Specification management | Properties with target values, limits, test methods and compliance standards |
| Recipe management | Ingredients, yield, batch size, shelf life and storage conditions |
| Document management | Drawings, CAD models, certificates, test reports and manuals with revisions |
| Engineering change management | Change requests, impact analysis, decision, revision and release of affected objects |
| Collaboration | Design reviews, supplier inquiries, quality issues, compliance checks and tasks |
| Monitoring | Attention list, pending decisions, change hotspots, overdue check, notifications |
| File storage | Files attached to objects; digest, quota, audit |
| Identity and tenancy | Sign-in, roles and scopes, users, custom roles, tenants, audit log |

## C2 – Enterprise Vision

Every organization on the platform has one consistent, released definition of each product. Every change is traceable, and suppliers and partners are involved.

| Goal | How the service supports it |
|------|-----------------------------|
| Product consistency | References are checked; a BOM is released only with released components, a product only with a released BOM |
| Controlled change | Released versions are locked; changes run through change requests and change board decisions |
| Lifecycle traceability | Revision, releasedBy / releasedAt, decidedBy / decidedAt, audit fields and the audit log |
| Cross-company collaboration | Isolated tenants; Collaborator role for suppliers; collaborations and file storage |
| Timely decisions | Pending decisions, overdue check, notifications |

## C3 – Capability Dependencies

```mermaid
flowchart LR
  IAM[Identity and tenancy] --> ALL[All capabilities]
  PRD[Product management] --> STR[Product structures]
  PRD --> BOM[BOM management]
  PRD --> SPC[Specifications]
  PRD --> RCP[Recipes]
  PRD --> DOC[Documents]
  BOM --> PRD
  CHG[Change management] --> BOM
  CHG --> SPC
  CHG --> RCP
  CHG --> DOC
  COL[Collaboration] --> CHG
  COL --> DOC
  MON[Monitoring] --> CHG
  MON --> COL
  MON --> PRD
```

The dependency between products and BOMs runs both ways. A BOM lists products, and a finished product is released only with a released BOM.

## L1 – Node Types

| Node | Role |
|------|------|
| Product engineer | Maintains products, structures, BOMs, specifications, recipes and documents; implements changes |
| Change manager | Releases and revises objects, decides change requests |
| Supplier, partner (collaborator) | Raises change requests, works on collaborations, uploads certificates and drawings |
| Viewer | Reads product data (sales, service, audit) |
| Tenant administrator | Users and roles of one organization |
| Platform operator | Lifecycle of the tenants |
| PLM service | Lifecycle rules, analyses, change processes, monitoring, API |
| Identity provider | Local accounts or SAP XSUAA |
| ERP / MES | Receives integration events (change submitted, implemented, product blocked) |
| Document store | Persistence of all tenants |

## L2 – Logical Scenario

1. An engineer creates components, the e-bike and its BOM. A change manager releases them from the bottom up.
2. A supplier reports leaking brakes as a quality issue and raises a change request. The request names the released BOM and the brake data sheet.
3. The change manager reviews the impact and approves. The BOM and the document move to *in review* with the next revision.
4. The engineer changes the BOM and marks the change as implemented. Both objects are released again in the name of the change manager.
5. The due date of an open collaboration passes. It is marked overdue and its assignee is notified.

## L4 – Logical Activities

| Activity | Trigger | Result |
|----------|---------|--------|
| Validate and derive | Create or change | Canonical component lines, counts, levels, stamps; references, cycles and release preconditions checked |
| Seal and lock | Change of an obsolete, closed or released object | Rejected (`409`), except status changes of released versions |
| Revise | Approved change request, or *Revise* by a change manager | Affected released objects move to *in review* with the next revision |
| Release | Implemented change request | Objects in review are released as the decider |
| Count changes | Change of a change request | `openChanges` of the product updated |
| Notify | Submission, decision, release, assignment, quality issue | Inbox entries for users or for all holders of a scope |
| Check deadlines | Start, then every 5 minutes | Overdue flag, one notification per item |
| Purge | Same interval | Closed collaborations after the tenant retention; old notifications |
| Onboard tenant | Platform operator | Tenant with its first administrator |

## L7 – Information Model

| Information | Owner | Protection |
|-------------|-------|------------|
| Products, structures, BOMs, specifications, recipes, documents | Tenant | Display reads, Edit maintains; release, revision, blocking and obsolescence need Approve; released versions are locked |
| Change requests | Tenant | Collaborate raises and edits; Approve decides; Edit implements, closes and deletes |
| Collaborations | Tenant | Collaborate |
| Files | Tenant | Display reads, Collaborate or Edit uploads, Approve deletes files of others; content immutable, SHA-256 digest |
| Users, roles, audit log | Tenant | Admin scope; passwords stored as PBKDF2 hashes |
| Tenants | Provider | TenantAdmin scope, only in the provider tenant |

## S1 – Service Taxonomy

| Service | Interface |
|---------|-----------|
| Entity services (8 sets) | `/api/v1/plm/{set}` |
| Engineering analyses | `plm/products/{id}/explosion`, `plm/products/{id}/where-used`, `plm/change-requests/{id}/impact` |
| Overview, search, notifications | `plm/overview`, `plm/search`, `plm/notifications` |
| Files | `/api/v1/files` |
| Web UI | `/ui/*` (HTML, English and German) |
| Fiori app | `/` (OpenUI5, English and German) |
| Session and profile | `/api/v1/auth/*` |
| Identity management | `/api/v1/iam/*` |
| Tenant management | `/api/v1/platform/tenants` |
| Operation | `health`, `metrics`, `openapi.json`, `plm/$metadata` |

## S3 – Service Interfaces

- JSON over HTTP, described by OpenAPI 3; entity metadata in OData style at `plm/$metadata`.
- Bearer token (JWT) carrying the tenant and scopes. The tenant is never taken from the request.
- Errors carry a code, a message key, a localized message (`Accept-Language`) and field details.
- Outbound: a gateway port is called for `change-submitted`, `change-implemented` and `product-blocked`. The supplied adapter only writes to the log.

## S4 – Service Functions

```mermaid
flowchart LR
  R[Request] --> P[Token · tenant · scope]
  P --> D[Defaults and derivations]
  D --> V[Validation · references · cycles]
  V --> L[Lifecycle rules · locks]
  L --> S[Save]
  S --> E[Domain event]
  E --> K[Revise · release · count changes]
  E --> N[Notifications]
  E --> G[Integration gateway]
```

## P1 – Resource Types

| Resource | Technology |
|----------|------------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 |
| Web UI | Diet templates, tabler.io 1.0, htmx 2; server-side session, CSRF token |
| Frontend | OpenUI5 1.120, SAP Fiori 3 |
| Entry point on BTP | SAP approuter, XSUAA |
| Storage | Memory, JSON files, PostgreSQL or MongoDB; file contents in memory or on the filesystem |

## P2 – Resource Structure

```mermaid
flowchart LR
  B[Browser] --> A[Approuter]
  A --> S[PLM service]
  B --> S
  E[ERP · MES · CAD] --> S
  S --> E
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
| Version history | Only the current version of an object is kept; earlier revisions are not stored as separate records |
| CAD integration, variant configuration, classification | Not included |
| Audit log | Kept in memory for display; the permanent copy is the service log |
