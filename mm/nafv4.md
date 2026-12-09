# Materials Management Service - NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD033 MD040 MD060 -->

This document describes the Materials Management (MM) service using the NAFv4 grid. It covers architecture meta-data (A), concept viewpoints (C), service specification (S), logical specification (L) and physical resource specification (P).

The architecture covers procurement and inventory management up to the goods receipt:

- maintain the organization (plants, storage locations) and master data (materials, vendors, purchasing info records)
- request materials with purchase requisitions and release them
- order from vendors with purchase orders, using info record conditions
- receive deliveries and return goods to vendors, with reversal
- keep stock per material and storage location in three stock types and monitor reorder points
- make exceptions visible: overdue deliveries, materials to reorder, documents waiting for a decision

Technical detail is in [README.md](README.md); UML models are in [uml.md](uml.md).

---

## A - Architecture meta-data

### A1 Meta-data definitions

| Item | Value |
|------|-------|
| Architecture name | UIM Materials Management Service |
| Version | 1.1.0 (hexagonal port of the MM service onto the UIM platform template: metadata-driven entities, procurement operations with inventory ledger, Fiori 3 app with central search, notifications, user menu with language switch, profile and settings, server-side web UI, help, identity and access management, JWT, multi-storage, English and German) |
| Status (A5) | Implemented. Unit and use-case tests (23 modules), the HTTP smoke test (55 checks, memory store), the REST walkthrough in `examples/` and a headless browser check of the Fiori app (launchpad, search with suggestions, notifications, user menu, profile, language switch, requisition conversion) pass. The PostgreSQL and MongoDB adapters are shared with sibling services and have not been integration-tested in this service |
| Scope | Plants, storage locations, materials, vendors, purchasing info records, purchase requisitions, purchase orders, goods receipts and returns, stock, identity and access management |
| Out of scope | Invoice verification, payment, MRP, physical inventory documents, batch management, valuation beyond the standard price |
| Framework | NAFv4. UML 2 (Mermaid) for L/P detail |
| Owner | UIM Platform |
| Classification | Unclassified reference implementation. Contains demo data only |

### A4 Methodology used

- Clean / hexagonal architecture: the domain stays independent of transport, storage and deployment.
- Single source of truth: annotated entities drive validation, persistence, metadata, the OpenAPI document, both UIs (Fiori and the server-side web UI) and the central search labels.
- Business rules as pure domain services: the status policy, the validator, the inventory ledger and the lifecycle stamps. Rules and derivations that span aggregates plug into the generic use case. System postings (stock booking, order receipt status, requisition status) run on domain events.
- SAP Fiori 3 design guidelines: shell bar with search, notifications and user menu, launchpad, list report, object page, semantic colors, units with quantities and currencies, responsiveness, accessibility themes, context help.

### A8 Standards

| Standard | Version | Application |
|----------|---------|-------------|
| HTTP / REST | RFC 9110 | Service interface style |
| JSON | RFC 8259 | Payload and storage document format |
| JSON Web Token / JWS | RFC 7519 / 7515 | Access tokens (HS256 local, RS256 XSUAA) |
| OAuth 2.0 | RFC 6749 | XSUAA sign-in through the SAP approuter |
| PBKDF2 | RFC 8018 | Password hashing (HMAC-SHA256, 100,000 iterations by default) |
| OpenAPI | 3.0.3 | Published API contract (`/api/v1/openapi.json`) |
| BCP 47 / Accept-Language | RFC 5646 / 9110 | Language negotiation (en, de) |
| ISO 8601 | – | Dates and timestamps |
| ISO 4217 | – | Currency codes of prices and values |
| UN/ECE Recommendation 20 | – | Units of measure (PC, KG, EA, ...) |
| Incoterms | 2020 | Delivery terms of vendors |
| SAP Fiori design (Quartz, Fiori 3) | OpenUI5 1.120 LTS | User interface |
| SAP BTP MTA | 3.2 | Deployment descriptor |

---

## C - Concept viewpoints

### C1 Capability taxonomy

```
MM  Materials Management
├── C1.1 Organization and master data
│   ├── C1.1.1 Plants and storage locations
│   ├── C1.1.2 Materials (type, base unit, standard price, reorder point, safety stock)
│   ├── C1.1.3 Vendors (status, payment terms, Incoterms)
│   └── C1.1.4 Purchasing info records (net price, lead time, minimum quantity)
├── C1.2 Procurement
│   ├── C1.2.1 Purchase requisitions (request, release, cancel)
│   ├── C1.2.2 Conversion of requisitions into purchase orders
│   ├── C1.2.3 Purchase orders (release, receipt tracking, close, cancel)
│   └── C1.2.4 Approvals (separation of duties)
├── C1.3 Inventory management
│   ├── C1.3.1 Goods receipts into a stock type
│   ├── C1.3.2 Returns to vendor
│   ├── C1.3.3 Reversal of postings
│   └── C1.3.4 Stock per material and storage location, reorder monitoring, stock value
├── C1.4 Monitoring and findability
│   ├── C1.4.1 Exceptions (notifications, attention strips)
│   ├── C1.4.2 Procurement KPIs (on-time delivery, open orders and value, receipts today)
│   └── C1.4.3 Central search across all objects
├── C1.5 Integration (ERP material documents, vendor order transmission)
└── C1.6 Identity, access and personalization (users, roles, profile, language, theme)
```

### C2 Enterprise vision

| Goal | Measure in the service |
|------|------------------------|
| Supply without shortages | Materials below the reorder point are reported with stock, reorder point and the quantity on order |
| Reliable deliveries | Overdue deliveries are notified; on-time delivery is a launchpad KPI |
| Controlled spending | Requisitions and orders are released by purchasing managers; prices default from agreed info records |
| Correct stock | Goods movements book stock automatically; postings are immutable and only reversible with a reason |
| Fast orientation | One search for every object; notifications and attention strips open the matching list |
| Bilingual operation | All UIs, help and messages in English and German, switchable in the user menu |

### C3 Capability dependencies

| Capability | Depends on |
|------------|------------|
| C1.2.1 Requisitions | C1.1.1, C1.1.2 (active plant, orderable material) |
| C1.2.2 Conversion | C1.2.1 (released requisition), C1.1.3, C1.1.4 (vendor and conditions) |
| C1.2.3 Purchase orders | C1.1.2, C1.1.3 (active vendor), C1.1.4 (optional: valid info record) |
| C1.3.1 Goods receipts | C1.2.3 (released order), C1.1.1 (storage location of the order's plant) |
| C1.3.4 Stock | C1.3.1 – C1.3.3 |
| C1.4 Monitoring | C1.1 – C1.3 |
| C1.5 Integration | C1.2.3, C1.3 (domain events) |
| all | C1.6 (scopes Display, Edit, Approve, Admin) |

### C4 Standard processes

```
Request  ──► Release ──► Convert ──► Release order ──► Receive (partial / full) ──► Close
(Buyer)     (Manager)    (Buyer)       (Manager)            (Clerk)                  (Manager)
                                                              │
                                                              ├─► Return to vendor (Clerk)
                                                              └─► Reverse with reason (Manager)
```

### C7 Performance parameters

| Parameter | Target |
|-----------|--------|
| API response (CRUD, memory / cached store) | < 50 ms at the 95th percentile on a single node |
| Search (`top=5` per set, nine sets) | < 200 ms with up to 10,000 objects per set |
| Notification refresh | every 60 s per signed-in Fiori client |
| Token lifetime | 60 min, refreshed 2 min before expiry |
| Lockout | 5 failed sign-ins → 15 min |

### C8 Planning assumptions and constraints

- One tenant per token (`zid`); all data is tenant-isolated.
- Quantities are in the order unit, which equals the material's base unit (no unit conversion).
- Stock value uses the material's standard price; there is no moving average price.
- The over-delivery tolerance is global (default 10 %), not per vendor or material.
- Integrations are fire-and-forget triggers; delivery guarantees belong to the gateway implementation.

---

## S - Service specification

### S1 Service taxonomy

| Service | Interface | Consumers |
|---------|-----------|-----------|
| S1.1 Entity service (nine entity sets, list / read / create / change / delete) | REST `/api/v1/mm/{set}` | Fiori app, web UI, integrations |
| S1.2 Requisition conversion | REST `POST /api/v1/mm/purchase-requisitions/{id}/convert` | Fiori object page, web UI |
| S1.3 Material stock | REST `GET /api/v1/mm/materials/{id}/stock` | Fiori object page |
| S1.4 Overview and notifications | REST `GET /api/v1/mm/overview`, `/notifications` | Fiori launchpad and shell bar, web UI |
| S1.5 Central search | REST `GET /api/v1/mm/search` | Fiori shell bar and search page, web UI |
| S1.6 Authentication and profile | REST `/api/v1/auth/*` | Fiori app, API clients |
| S1.7 Identity and access management | REST `/api/v1/iam/*` | Administrators |
| S1.8 Metadata and contract | REST `/api/v1/mm/$metadata`, `/api/v1/openapi.json` | UIs, developers |
| S1.9 Operations | `/api/v1/health`, `/api/v1/metrics`, CLI | Platform |

### S3 Service interfaces

JSON over HTTPS; bearer JWT; errors as `{ "error": { code, status, messageKey, message, details[] } }` with localized messages. The OpenAPI 3 document is generated from the entity metadata at start-up.

### S4 Service functions

| Function | Pre-conditions | Effect |
|----------|----------------|--------|
| Release requisition | status *open*, scope Approve | *released*, releasedBy / releasedAt stamped |
| Convert requisition | status *released*, scope Edit, vendor determinable | new purchase order (*created*) with info record defaults; requisition *converted* |
| Release order | status *created*, scope Approve, vendor active | *released*; trigger `vendor-order-transmission` |
| Post goods receipt | order *released* / *partiallyReceived*, storage location of the order's plant, within tolerance | stock booked; order received quantity and status updated; trigger `erp-material-document` |
| Return to vendor | received quantity available, enough unrestricted stock | stock reduced; received quantity reduced |
| Reverse goods receipt | status *posted*, reason, scope Approve, stock still available | movement undone; trigger `erp-material-document-reversal` |
| Close order | *partiallyReceived* / *received*, scope Approve | *closed*; requisition *closed* (configurable) |
| Cancel order | *created* / *released* without receipts | *cancelled*; requisition *released* again |
| Search | scope Display per set | hits grouped per set |
| Update profile | local user | display name, e-mail, language stored |

### S5 Service states

See the state machines in [uml.md](uml.md#5-state-machines) for requisitions, orders, goods receipts and master data.

### S8 Service policies

| Policy | Rule |
|--------|------|
| Separation of duties | Releases, closing, reversals and vendor blocks need Approve, which only Purchasing Manager and Administrator hold |
| Immutability | Goods receipts are postings: only status and reversal reason may change; terminal documents are sealed |
| Data minimization | Users carry user name, display name, e-mail, language and roles only |
| Security | Fixed JWT algorithms, constant-time comparisons, lockout, CSRF tokens, security headers, 1 MiB body limit |
| Language | `Accept-Language`, `?lang=` or the user's language; English fallback |

---

## L - Logical specification

### L1 Node types

| Node | Responsibility |
|------|----------------|
| Browser (Fiori app) | Shell bar (search, notifications, user menu), launchpad, list reports, object pages, help |
| Browser (web UI) | Server-rendered pages with tabler.io and htmx |
| Approuter (SAP BTP) | XSUAA sign-in, routing to the backend and static content |
| MM backend | REST API, web UI, domain logic, event bus, integrations |
| Document store | memory, file, PostgreSQL or MongoDB |
| XSUAA | Identity provider on SAP BTP |
| ERP / supplier network | Receives material documents and orders (via gateway) |

### L2 Logical scenario

A buyer finds the steel sheet below its reorder point on the launchpad, opens the released requisition from the notification, converts it into a purchase order (vendor and price proposed from the info record), and the purchasing manager releases it. When the delivery arrives, the warehouse clerk posts the goods receipt from the order; the stock and the order's receipt status update and the ERP receives the material document.

### L4 Logical activities

| Activity | Actor | Logical node |
|----------|-------|--------------|
| Maintain master data | Buyer, Warehouse Clerk | backend: ManageEntitiesUseCase!T |
| Request and release | Buyer, Purchasing Manager | ManageEntitiesUseCase!PurchaseRequisition + StatusPolicy |
| Convert | Buyer | ProcurementOperationsUseCase.convertRequisition |
| Receive, return, reverse | Warehouse Clerk, Purchasing Manager | ManageEntitiesUseCase!GoodsReceipt + rules; postReceipt on events |
| Monitor | all | OverviewUseCase (overview, notifications) |
| Search | all | GlobalSearchUseCase |
| Personalize | all | AuthenticationUseCase.updateProfile, Fiori settings |
| Administer users | Administrator | IamUseCase |

### L5 Logical states

Requisition: open → released → converted → closed; cancelled. Purchase order: created → released → partiallyReceived → received → closed; cancelled. Goods receipt: posted → reversed. Master data: active / inactive / blocked / discontinued / archived / expired, per entity.

### L6 Logical sequence

See the sequence diagrams in [uml.md](uml.md#4-sequence-diagrams): sign-in, conversion, goods receipt with stock booking, central search and language switch.

### L7 Logical information model

| Entity | Key | References | Key attributes |
|--------|-----|------------|----------------|
| Plant | plantCode | – | name, companyCode, country, city, purchasingOrg |
| StorageLocation | storageLocationCode per plant | Plant | name, status |
| Material | materialNumber | – | type, baseUnit, standardPrice, reorderPoint, safetyStock |
| Vendor | vendorNumber | – | name, currency, paymentTerms, incoterms, status |
| PurchasingInfoRecord | id | Material, Vendor, Plant (optional) | netPrice, currency, leadTimeDays, minimumOrderQuantity, validTo |
| PurchaseRequisition | requisitionNumber | Material, Plant, StorageLocation, Vendor (desired), PurchaseOrder | quantity, requiredDate, priority, status |
| PurchaseOrder | orderNumber | Vendor, Material, Plant, StorageLocation, PurchaseRequisition | quantity, netPrice, netValue, receivedQuantity, deliveryDate, status |
| GoodsReceipt | documentNumber | PurchaseOrder, Material, Plant, StorageLocation | movementType, stockType, quantity, postingDate, status |
| StockItem | material + storage location | Material, Plant, StorageLocation | unrestricted, quality inspection, blocked quantities |
| User | username | – | displayName, email, language, roles, lock state |

### L8 Logical constraints

- Safety stock ≤ reorder point; quantities and prices positive; posting date ≥ document date.
- A goods receipt's storage location belongs to the order's plant; stock never becomes negative.
- Received quantity ≤ ordered quantity × (1 + tolerance).
- A requisition becomes *converted* only through the conversion function.

---

## P - Physical resource specification

### P1 Resource types

| Resource | Technology |
|----------|------------|
| Backend executable | D (ldc2), vibe.d 0.10.7, uim-framework 26.12 |
| Fiori app | OpenUI5 1.120 LTS, static files served by the backend or the approuter |
| Web UI | vibe.d Diet templates, tabler.io 1.0, htmx 2.0 |
| Approuter | Node.js 20, `@sap/approuter` |
| Stores | file system, PostgreSQL (JSONB via `psql`), MongoDB |
| Container | Debian-based image, port 8150 |

### P2 Resource structure

```
mm/
├── backend/     D service (source/uim/platform/mm/{domain,ports,application,infrastructure,persistence,presentation})
├── frontend/    Fiori app (view, controller, model, i18n, localService, test)
├── approuter/   xs-app.json, xs-security.json (scopes, role templates, role collections)
├── k8s/         configmap, deployment (with PVC), service
└── mta.yaml     backend + approuter + XSUAA + database
```

### P3 Resource connectivity

| From | To | Protocol |
|------|----|----------|
| Browser | Approuter / backend | HTTPS |
| Approuter | Backend | HTTPS with forwarded JWT (destination `mm-backend`) |
| Backend | PostgreSQL | libpq via `psql` (TLS by URL) |
| Backend | MongoDB | MongoDB wire protocol |
| Backend | ERP / supplier network | Integration gateway (HTTP client to be plugged in) |

### P4 Resource functions

| Resource | Functions |
|----------|-----------|
| Backend | S1.1 – S1.9, event bus, housekeeping (token revocation list) |
| Approuter | Sign-in, session, routing, CSRF |
| Fiori app | Presentation of S1.1 – S1.7 |

### P7 Data model (physical)

One document per entity; collections `mm_plants`, `mm_storage_locations`, `mm_materials`, `mm_vendors`, `mm_purchasing_info_records`, `mm_purchase_requisitions`, `mm_purchase_orders`, `mm_goods_receipts`, `mm_stock_items`, `mm_users`. PostgreSQL stores all of them in one table `mm_documents (collection, id, tenant_id, doc jsonb)`.

### P8 Resource constraints

- Web UI sessions are in memory: one instance or sticky sessions.
- The write-through cache must be disabled when several instances share a database.
- The binary buildpack needs a `cflinuxfs4`-compatible build (Ubuntu 22.04, OpenSSL 3).
