# Asset Strategy and Performance Management – NAF v4 Views

<!-- markdownlint-disable MD013 MD060 -->

This document describes the ASPM service using viewpoints of the NATO Architecture Framework version 4. Class, sequence and state diagrams are in [uml.md](uml.md).

## C1 – Capability Taxonomy

| Capability | Contents |
|------------|----------|
| Asset register | Functional locations (hierarchy, levels, no cycles), models of manufacturers, equipment with serial numbers, dates and maintenance strategy |
| Risk & criticality | Assessments of likelihood and four impacts, 5 × 5 risk matrix, criticality classes, approval, periodic review |
| Failure mode and effects analysis | Functions, failure modes, severity / occurrence / detection, risk priority number, mitigation, risk acceptance |
| Maintenance strategy | Maintenance strategies per equipment, maintenance intervals and dates, maintenance instructions with steps and revisions |
| Condition monitoring | Indicators with thresholds, readings, warning and critical states, roll-up to the equipment condition |
| Monitoring | Attention list, key figures, pending decisions, equipment at risk, overdue checks, notifications |
| File storage | Files attached to objects; digest, quota, audit |
| Identity and tenancy | Sign-in, roles and scopes, users, custom roles, tenants, audit log |

## C2 – Enterprise Vision

Every operator on the platform maintains each asset according to its risk. The criticality of an asset rests on an approved assessment, the strategy addresses its relevant failure modes, and its condition is visible at any time.

| Goal | How the service supports it |
|------|-----------------------------|
| Risk-based maintenance | Criticality and risk score come only from approved assessments; the risk matrix and equipment at risk show where to act |
| Reliability | FMEA with RPN and risk levels; planned mitigations with due dates; instructions linked to failure modes |
| Availability | Equipment status, availability key figure, overdue maintenance flagged and notified |
| Traceable decisions | Approvals, risk acceptance, releases and decommissioning need the Approve scope; approvedBy / decidedBy / releasedBy stamps; approved assessments and released instructions are locked |
| Early warning | Thresholds on indicators; warning and critical readings notify the field team and change the equipment condition |

## C3 – Capability Dependencies

```mermaid
flowchart LR
  IAM[Identity and tenancy] --> ALL[All capabilities]
  REG[Asset register] --> RISK[Risk & criticality]
  REG --> FMEA[FMEA]
  REG --> STRAT[Maintenance strategy]
  REG --> CM[Condition monitoring]
  RISK --> REG
  FMEA --> REG
  CM --> REG
  FMEA --> STRAT
  MON[Monitoring] --> RISK
  MON --> FMEA
  MON --> CM
  MON --> STRAT
```

The dependencies between the register and the analyses run both ways. Assessments, failure modes and indicators belong to equipment, and their results (criticality, highest RPN, condition) are rolled up onto the equipment.

## L1 – Node Types

| Node | Role |
|------|------|
| Maintenance technician | Records readings, reports and analyses failure modes, performs assessments, uploads photos and reports |
| Reliability engineer | Maintains locations, models, equipment, functions, FMEA and instructions; closes failure modes |
| Asset manager | Approves assessments, accepts risks, releases instructions, publishes models, decommissions |
| Viewer | Reads asset data (management, audit) |
| Tenant administrator | Users and roles of one organization |
| Platform operator | Lifecycle of the tenants |
| ASPM service | Lifecycle rules, calculations, roll-ups, analyses, monitoring, API |
| Identity provider | Local accounts or SAP XSUAA |
| EAM / CMMS, IoT platform | Receives integration events (equipment critical, high-risk failure mode, critical indicator); delivers readings through the API |
| Document store | Persistence of all tenants |

## L2 – Logical Scenario

1. An engineer creates the feed water system, the pump model and the pumps P-101A/B. A technician performs a risk & criticality assessment of P-101A and completes it.
2. The asset manager approves it with a next review date. P-101A becomes criticality *high* with risk score 15, and the matrix cell 3 × 5 counts it.
3. A technician reports *mechanical seal leakage* with severity 8, occurrence 7, detection 3. RPN 168 is *high*: the reliability engineers are notified and the equipment shows highest RPN 168.
4. The engineer plans a mitigation with a due date and writes a released inspection instruction for the seal.
5. The vibration indicator crosses its critical threshold. It turns critical, the equipment condition becomes critical and the field team is notified.
6. The due date of the mitigation passes. It is marked overdue and appears under *Needs Attention*.

## L4 – Logical Activities

| Activity | Trigger | Result |
|----------|---------|--------|
| Validate and derive | Create or change | Numbers, levels, RPN and risk level, score and criticality, step count, indicator status, next maintenance; references, cycles, thresholds and preconditions checked |
| Seal and lock | Change of a decommissioned, obsolete, closed or archived object, a released instruction or an approved assessment | Rejected (`409`), except permitted status changes |
| Approve assessment | Asset manager | Criticality and risk score moved to the equipment; previous approved assessment archived |
| Roll up | Change of failure modes, assessments or indicators | `highestRpn`, `openFailureModes`, `criticality`, `riskScore`, `conditionStatus` of the equipment; `equipmentCount` of locations and models |
| Notify | High risk, assignment, completed / approved / rejected assessment, warning and critical readings, released instruction, published model, decommissioning | Inbox entries for users or for all holders of a scope |
| Check deadlines | Start, then every 5 minutes | Overdue maintenance, mitigations and reviews flagged, one notification per item |
| Purge | Same interval | Archived assessments after the tenant retention; old notifications |
| Onboard tenant | Platform operator | Tenant with its first administrator |

## L7 – Information Model

| Information | Owner | Protection |
|-------------|-------|------------|
| Locations, models, equipment, functions, instructions | Tenant | Display reads, Edit maintains; publishing, release, revision and decommissioning need Approve; released instructions are locked |
| Failure modes | Tenant | Collaborate reports and analyses; Approve accepts risks; Edit closes and deletes |
| Assessments | Tenant | Collaborate performs; Approve approves and rejects; approved assessments are locked; Edit deletes |
| Indicators and readings | Tenant | Collaborate records; status calculated; Edit deletes |
| Files | Tenant | Display reads, Collaborate or Edit uploads, Approve deletes files of others; content immutable, SHA-256 digest |
| Users, roles, audit log | Tenant | Admin scope; passwords stored as PBKDF2 hashes |
| Tenants | Provider | TenantAdmin scope, only in the provider tenant |

## S1 – Service Taxonomy

| Service | Interface |
|---------|-----------|
| Entity services (8 sets) | `/api/v1/asset-strategy-performance/{set}` |
| Asset analyses | `…/equipment/{id}/risk-profile`, `…/locations/{id}/equipment`, `…/risk-matrix` |
| Overview, search, notifications | `…/overview`, `…/search`, `…/notifications` |
| Files | `/api/v1/files` |
| Web UI | `/ui/*` (HTML, English and German) |
| Fiori app | `/` (OpenUI5, English and German) |
| Session and profile | `/api/v1/auth/*` |
| Identity management | `/api/v1/iam/*` |
| Tenant management | `/api/v1/platform/tenants` |
| Operation | `health`, `metrics`, `openapi.json`, `asset-strategy-performance/$metadata` |

## S3 – Service Interfaces

- JSON over HTTP, described by OpenAPI 3; entity metadata in OData style at `asset-strategy-performance/$metadata`.
- Bearer token (JWT) carrying the tenant and scopes. The tenant is never taken from the request.
- Errors carry a code, a message key, a localized message (`Accept-Language`) and field details.
- Outbound: a gateway port is called for `equipment-critical`, `failure-mode-high-risk` and `indicator-critical`. The supplied adapter only writes to the log.

## S4 – Service Functions

```mermaid
flowchart LR
  R[Request] --> P[Token · tenant · scope]
  P --> D[Defaults and derivations]
  D --> V[Validation · references · cycles · thresholds]
  V --> L[Lifecycle rules · locks]
  L --> S[Save]
  S --> E[Domain event]
  E --> K[Roll-ups · archive predecessor · counts]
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
  A --> S[ASPM service]
  B --> S
  E[EAM · CMMS · IoT] --> S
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
| Reading history | An indicator keeps the latest and the previous reading and a breach count; time series belong in an IoT platform |
| Work orders, spare parts, cost | Not included; instructions are handed to an EAM / CMMS system |
| Audit log | Kept in memory for display; the permanent copy is the service log |
