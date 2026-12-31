# Project System – NAF v4 Views

<!-- markdownlint-disable MD013 MD060 -->

This document describes the PS service using viewpoints of the NATO Architecture Framework version 4, with SAP S/4HANA Project System as the functional baseline. Class, sequence and state diagrams are in [uml.md](uml.md).

## C1 – Capability Taxonomy

| Capability | Contents |
|------------|----------|
| Project definition and structuring | Project types (customer, overhead, capital investment, maintenance), work breakdown structure, network of activities |
| Project planning | Planned and actual dates, work, work centers, predecessors, milestones |
| Cost and budget management | Planned, committed and actual costs by category; budgets with supplements, returns and transfers; availability control |
| Monitoring and control | Progress, budget consumption, overdue checks, attention list, project structure, cost report |
| Billing support | Billing and payment milestones with amounts, notification and integration event |
| Identity and tenancy | Sign-in, roles and scopes, users, custom roles, tenants, audit log |

## C2 – Enterprise Vision

Every organization on the platform plans, monitors and controls its projects, from a trade fair to a major capital investment, with one consistent set of structure, schedule, cost and budget data.

| Goal | How the service supports it |
|------|-----------------------------|
| Project transparency | Costs and progress roll up through the work breakdown structure to the project |
| Budget governance | Budgets are approved and released by the project manager; postings beyond a released budget can be rejected |
| Milestone-driven billing | Reaching a billing or payment milestone notifies the project manager and calls the integration gateway |
| Traceable decisions | Decisions need the Approve scope; released projects and budgets record who released them and when |
| Organizational alignment | Company code, controlling area, profit center and cost center on projects and WBS elements |

## C3 – Capability Dependencies

```mermaid
flowchart LR
  IAM[Identity and tenancy] --> ALL[All capabilities]
  STR[Definition and structuring] --> PLAN[Planning]
  STR --> COST[Costs and budgets]
  PLAN --> COST
  PLAN --> BILL[Billing support]
  PLAN --> MON[Monitoring and control]
  COST --> MON
```

## L1 – Node Types

| Node | Role |
|------|------|
| Project team member | Confirms activities, reports milestones |
| Project planner | Maintains projects, structure, activities, milestones, costs and planned budgets |
| Project manager | Releases, locks and closes projects; approves, releases and locks budgets |
| Viewer | Reads project data (management, audit) |
| Tenant administrator | Users and roles of one organization |
| Platform operator | Lifecycle of the tenants |
| PS service | Lifecycle rules, availability control, roll-ups, reports, monitoring, API |
| Identity provider | Local accounts or SAP XSUAA |
| Finance and billing systems | Receive integration events; can post costs through the API |
| Document store | Persistence of all tenants |

## L2 – Logical Scenario

1. A planner creates the project, its WBS elements, activities and milestones, and enters the planned costs.
2. The planner creates a budget for the whole project and one for a WBS element.
3. The project manager approves and releases the budgets and releases the project. The project team is notified.
4. Costs are committed and posted. With budget control switched on, a posting beyond the released budget is rejected.
5. Team members confirm their activities. The progress of the WBS elements and of the project rises.
6. A billing milestone is reached. The project manager is notified with the amount, and the gateway receives `billing-milestone-reached`.
7. The planner completes the project technically; the project manager closes it. From then on it is frozen.

## L4 – Logical Activities

| Activity | Trigger | Result |
|----------|---------|--------|
| Validate and derive | Create or change | Levels, remaining work, progress, fiscal year and period, current and available budget; references, cycles, currency and unique numbers checked |
| Freeze | Change within a locked or closed project | Rejected (`409`) |
| Control availability | Actual or committed cost | Rejected if a locked budget covers it, or if it exceeds a released budget of a project with budget control |
| Roll up | Change of WBS elements, activities, costs or budgets | Costs, progress and budget consumption of activities, WBS elements, budgets and the project |
| Notify | Release, completion, lock, budget decisions, budget consumption, reached milestones | Inbox entries for the project manager or for all holders of a scope |
| Check deadlines | Start, then every 5 minutes | Overdue flags, one notification per object |
| Purge | Same interval | Notifications older than the tenant retention |
| Onboard tenant | Platform operator | Tenant with its first administrator |

## L7 – Information Model

| Information | Owner | Protection |
|-------------|-------|------------|
| Projects | Tenant | Display reads, Edit maintains and completes; release, lock, reopen and close need Approve |
| WBS elements, costs | Tenant | Display reads, Edit maintains |
| Activities, milestones | Tenant | Edit maintains; Collaborate confirms work and reports milestones |
| Budgets | Tenant | Edit maintains planned budgets; every status change, and any change after approval, needs Approve |
| Users, roles, audit log | Tenant | Admin scope; passwords stored as PBKDF2 hashes |
| Tenants | Provider | TenantAdmin scope, only in the provider tenant |

## S1 – Service Taxonomy

| Service | Interface |
|---------|-----------|
| Entity services (6 sets) | `/api/v1/ps/{set}` |
| Project reports | `/api/v1/ps/projects/{id}/structure`, `/api/v1/ps/projects/{id}/cost-report` |
| Overview, search, notifications | `/api/v1/ps/overview`, `…/search`, `…/notifications` |
| Fiori app | `/` (OpenUI5, English and German) |
| Web interface | `/ui` (HTML pages, English and German) |
| Session and profile | `/api/v1/auth/*` |
| Identity management | `/api/v1/iam/*` |
| Tenant management | `/api/v1/platform/tenants` |
| Operation | `health`, `metrics`, `openapi.json`, `ps/$metadata` |

## S3 – Service Interfaces

- JSON over HTTP, described by OpenAPI 3; entity metadata at `ps/$metadata`.
- Bearer token (JWT) carrying the tenant and scopes. The tenant of a request is always that of the token.
- Errors carry a code, a message key, a localized message (`Accept-Language`) and field details.
- Outbound: a gateway port is called for `project-budget-exceeded` and `billing-milestone-reached`. The supplied adapter only writes to the log.

## S4 – Service Functions

```mermaid
flowchart LR
  R[Request] --> P[Token · tenant · scope]
  P --> D[Defaults and derivations]
  D --> V[Validation · references · cycles]
  V --> L[Lifecycle · frozen project · availability control]
  L --> S[Save]
  S --> E[Domain event]
  E --> K[Roll-ups]
  E --> N[Notifications]
  E --> G[Integration gateway]
```

## P1 – Resource Types

| Resource | Technology |
|----------|------------|
| Backend | D, vibe.d 0.10.7, uim-framework 26.12 |
| Frontend | OpenUI5 1.120, SAP Fiori 3 |
| Web interface | Diet templates, tabler.io 1.0.0, htmx 2.0.4 |
| Entry point on BTP | SAP approuter, XSUAA |
| Storage | Memory, JSON files, PostgreSQL or MongoDB |

## P2 – Resource Structure

```mermaid
flowchart LR
  B[Browser] --> A[Approuter]
  A --> S[PS service]
  B --> S
  F[Finance · billing] --> S
  S --> F
  A --> X[(XSUAA)]
  S --> DB[(Document store)]
```

## Ar – Constraints and Open Points

| Topic | State |
|-------|-------|
| Subscriptions from other BTP subaccounts | Callbacks of the SAP SaaS Provisioning service are not implemented |
| Scaling | File store and cache assume one instance; use a database without cache for more |
| Scheduling | Predecessors are checked for cycles; dates are not calculated from them |
| Currency | All costs and budgets of a project use its currency; there is no conversion |
| Revenue | Billing milestones carry an amount; invoices and revenue recognition belong in a finance system |
| Audit log | Kept in memory for display; the permanent copy is the service log |
