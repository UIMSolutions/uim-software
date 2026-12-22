# SIEM Service — NATO Architecture Framework v4 (NAFv4)

<!-- markdownlint-disable MD013 MD060 -->

## Overview

This document describes the multi-tenant SIEM (Security Information and Event Management) service through the viewpoints of the **NATO Architecture Framework version 4 (NAFv4)**. The viewpoints are adapted to a cloud-native security operations application with a D / vibe.d backend, an SAP Fiori 3 / OpenUI5 frontend and an SAP approuter.

---

## C1 — Capability Taxonomy

### C1.1 Capabilities

| Capability | Sub-capability | Realised by |
|------------|----------------|-------------|
| Security Monitoring | Event ingestion | `POST /siem/ingest`, single events and batches, per-index validation |
| Security Monitoring | Asset context | events are linked to assets by host name or IP; each asset has a risk score |
| Threat Detection | Correlation | rule types `singleEvent`, `threshold` (window, group by), `threatIntel` |
| Threat Detection | Alert management | de-duplication window, risk score, MITRE ATT&CK, triage lifecycle |
| Threat Detection | Detection engineering | rule lifecycle draft → testing → enabled (approval by SOC manager), dry run |
| Threat Intelligence | IOC management | indicators with TLP, confidence, validity, sightings |
| Incident Response | Incident handling | escalation, NIST SP 800-61 phases, SLA by severity, timeline, sealed closure |
| SOC Steering | Performance | MTTA, MTTR, SLA compliance, false-positive rate, top sources and tactics |
| SOC Steering | Situational awareness | notification inbox, *Needs Attention* list, central search |
| Platform | Multi-tenancy | provider and customer tenants, isolation, onboarding, suspension, offboarding |
| Platform | Identity and access | local JWT or XSUAA, password policy, lockout, users, built-in and custom roles, audit log |
| Platform | File storage | tenant file store with attachments to business objects, SHA-256 integrity, quota, audited access |
| Platform | User experience | Fiori launchpad, user menu (profile, settings, EN / DE), help center, SSR web UI |

### C1.2 Capability dependencies

```text
Platform (Multi-tenancy, IAM) ──► every capability (tenant isolation, scopes)

Asset context ─────────┐
Threat Intelligence ───┼──► Threat Detection ──► Incident Response ──► SOC Steering
Security Monitoring ───┘            │                                     ▲
                                    └──── notifications / attention ──────┘
```

---

## C2 — Enterprise Vision

The SIEM provides a **shared security operations platform**. A provider SOC operates the platform and serves its own organisation and its customer tenants. Each tenant works with isolated data and its own users and roles.

### Strategic objectives

1. Reduce the mean time to acknowledge (MTTA) and to resolve (MTTR) through automated correlation, notifications and guided triage.
2. Make response measurable: each incident has an SLA based on its severity, and the launchpad shows compliance.
3. Keep accountability: an audit log of security-relevant actions, required closure documentation, and sealed closed incidents.
4. Align detection and response with MITRE ATT&CK and NIST SP 800-61.
5. Onboard a new customer SOC in minutes (tenant with its first administrator), without operating a separate deployment.

---

## C3 — Capability to Organisation (roles)

| Organisational role | Built-in role | Scopes | Typical work |
|---------------------|---------------|--------|--------------|
| Auditor / stakeholder | Viewer | Display | read dashboards, alerts, incidents |
| SOC analyst (L1) | SecurityAnalyst | Display, Edit | triage alerts, maintain assets and indicators |
| Incident responder (L2) | IncidentResponder | + Respond | escalate, contain, eradicate, recover |
| Detection engineer | DetectionEngineer | + Engineer | write and test correlation rules |
| SOC manager | SocManager | + Respond, Engineer, Approve | enable rules, close incidents, suppress events |
| Tenant administrator | Administrator | all except TenantAdmin | users, custom roles, audit, metrics |
| Platform operator | PlatformOperator | Display, TenantAdmin | tenant lifecycle (provider tenant only) |

A tenant can define custom roles from all scopes except `TenantAdmin`. The last administrator of a tenant cannot be removed or demoted.

---

## C4 — Standard Profiles

| Standard | Application |
|----------|-------------|
| MITRE ATT&CK | tactic and technique on rules and alerts; tactic breakdown on the launchpad |
| NIST SP 800-61 Rev. 2 | incident lifecycle (open → investigating → contained → eradicated → recovered → closed) |
| TLP 2.0 | classification of threat indicators (clear, green, amber, red) |
| Syslog (RFC 5424), CEF, LEEF | event sources |
| HTTP/REST, JSON (RFC 8259), OpenAPI 3.0.3 | service API (`/api/v1/openapi.json`) |
| JWT (RFC 7519), OAuth 2.0 / XSUAA | local HS256 tokens or RS256 tokens issued by XSUAA |
| PBKDF2-HMAC-SHA256 | password hashing |
| SAP Fiori 3 design (sap_horizon), OpenUI5 1.120 | frontend |
| MTA, Cloud Foundry, OCI, Kubernetes | deployment |
| ISO/IEC 27001, SOC 2 | audit trail and access control requirements |

---

## C7 — Service View

### C7.1 Services provided

| Service | Interface (`/api/v1/…`) | Required scope | Consumer |
|---------|------------------------|----------------|----------|
| Authentication | `auth/login`, `auth/refresh`, `auth/logout`, `auth/me`, `auth/tenant`, `auth/password`, `auth/profile`, `auth/config` | — / any | Fiori app, web UI, scripts |
| Identity and access | `iam/users`, `iam/roles`, `iam/scopes`, `iam/directory`, `iam/audit` | Admin | tenant administrators |
| File storage | `files`, `files/{id}`, `files/{id}/content`, `files/usage` | Display / Edit / Approve | SOC, forensics, reporting |
| Tenant management | `platform/tenants` | TenantAdmin | platform operators |
| Event ingestion | `siem/ingest` | Edit | log shippers, agents, SOAR |
| Entity services | `siem/{security-events, alerts, incidents, correlation-rules, threat-indicators, assets}` | Display / Edit / Respond / Engineer / Approve | SOC, integrations |
| Security operations | `siem/alerts/{id}/assign`, `siem/alerts/escalate`, `siem/incidents/{id}/timeline`, `siem/assets/{id}/risk`, `siem/correlation-rules/{id}/test`, `siem/threat-indicators/{id}/sightings` | Edit / Respond / Engineer / Display | SOC |
| Launchpad | `siem/overview`, `siem/search`, `siem/notifications` | Display | Fiori launchpad, shell bar |
| Metadata | `siem/$metadata`, `openapi.json` | — | generic UI, API clients |
| Operations | `health`, `metrics` | — / Admin | probes, monitoring |

### C7.2 Service dependencies

```text
SIEM service
  ├── consumes  security events (agents, firewalls, cloud, applications)
  ├── consumes  threat intelligence (API; STIX/TAXII import on the roadmap)
  ├── consumes  identity (local IAM or SAP XSUAA via approuter, tenant = zid)
  ├── uses      storage: memory | file | PostgreSQL (siem_documents) | MongoDB
  ├── provides  integration trigger "ticketing-major-incident" (IIntegrationGateway, default: log)
  └── provides  notifications and KPIs to the SOC
```

---

## C8 — Motivation View

### C8.1 Drivers

| Driver | Category | Description |
|--------|----------|-------------|
| Regulatory compliance | external | ISO 27001 and SOC 2 require monitoring, incident records and access control |
| Threat landscape | external | automated detection and threat intelligence are mandatory |
| Managed SOC business | internal | the provider serves several customers: multi-tenancy with isolation |
| MTTA / MTTR reduction | internal | measurable detection and response performance |
| Operability | internal | a single binary, configurable storage, BTP and Kubernetes deployment |

### C8.2 Goals and objectives

| Goal | Measurable objective |
|------|----------------------|
| Rapid acknowledgement | MTTA shown on the launchpad; critical alerts notify every analyst |
| Structured response | 100 % of incidents have an SLA due date; SLA breaches appear under *Needs Attention* |
| Detection quality | false-positive rate visible; rules are tested before they are enabled |
| Isolation | no endpoint returns data of another tenant (covered by use-case tests and the smoke test) |
| Accountability | logins, user, role and tenant changes are in the audit log |

### C8.3 Constraints

| Constraint | Type | Description |
|------------|------|-------------|
| Document store | technical | entities are stored as JSON documents per tenant; no time-series index for very high event rates |
| In-process event bus | technical | correlation runs synchronously during ingestion; scaling out needs a shared store and a disabled cache |
| XSUAA tenant mode | deployment | `dedicated`: tenants are managed in the application; SaaS subscription callbacks are not implemented |
| Languages | UX | English and German |

---

## L — Logical View

### L1 — Logical nodes

```text
┌──────────────┐   ┌──────────────────────────────────────────────────────────────────────────────┐
│   Browser    │   │ SIEM service (one process, vibe.d)                                           │
│ Fiori app /  │──►│ presentation:  http (REST, pipeline: auth → tenant → scope, i18n errors)     │
│ web UI       │   │                web (Diet / tabler.io SSR)   cli (--check-config …)           │
└──────────────┘   │ application:   ManageEntities<T> · SecurityOperations · Authentication       │
       ▲           │                ManageUsers · ManageRoles · ManageTenants · Notifications     │
       │           │                Overview · Search                                             │
┌──────┴───────┐   │ domain:        entities · enumerations · validator · risk · exceptions       │
│  Approuter   │   │ ports:         repositories · storages · messaging (domain events) · gateways│
│  (XSUAA)     │   │ infrastructure: config · JWT/XSUAA · PBKDF2 · logging · monitoring · container│
└──────────────┘   │ persistence:   tenant-scoped document repositories · storages · mappers      │
                   └───────────────────────────────┬──────────────────────────────────────────────┘
                                                   ▼
                                  memory | file | PostgreSQL | MongoDB
```

### L2 — Information flow: detection to response

```text
event ──► ingest (validate, link asset) ──► domain event "security-events.created"
      ──► correlation (rules of the tenant, threshold window, indicators)
      ──► alert (new or extended) ──► notification (assignee / analysts by severity)
      ──► triage (assign, acknowledge, investigate) ──► escalate ──► incident (SLA, timeline)
      ──► response phases ──► close (summary, lessons learned) ──► alerts resolved, KPIs
```

---

## P — Physical Resource View

| Resource | Specification | Notes |
|----------|---------------|-------|
| Container image | Alpine 3.20, LDC build, multi-stage | `Dockerfile` / `Containerfile` |
| Port | 8175/TCP | `SIEM_PORT` / `PORT` |
| CPU request / limit | 100m / 500m | `k8s/deployment.yaml` |
| Memory request / limit | 64 Mi / 256 Mi | `k8s/deployment.yaml` |
| Volume | 1 Gi PVC for the file store | `/app/backend/data/store` |
| Probes | `GET /api/v1/health` (liveness 10 s / 30 s, readiness 5 s / 10 s) | `503` if storage is unavailable |
| Secrets | `siem-secrets`: `SIEM_JWT_SECRET`, `SIEM_ADMIN_PASSWORD`, database URLs | Kubernetes Secret or BTP service bindings |
| SAP BTP | MTA `uim-siem`: backend, frontend, approuter, XSUAA (`application` plan), PostgreSQL | `mbt build && cf deploy` |
