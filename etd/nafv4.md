# NAFv4 Architecture Notes - ETD Service

## Scope

This document maps the ETD service to a NAFv4-style viewpoint set for operational cyber threat detection in cloud-centric enterprise landscapes.

## Capability View (CV)

- CV-1 Capability Taxonomy:
  - Detect suspicious activity patterns from telemetry.
  - Correlate indicators and incidents.
  - Coordinate response handoff.
  - Integrate with external threat intelligence.
  - Manage users, roles and sessions.
  - Serve multinational teams in 30 languages (NATO members and Japanese).
- CV-2 Capability Dependencies:
  - Detection rule lifecycle supports incident generation quality.
  - Threat indicator enrichment supports triage speed and confidence.

## Operational View (OV)

- OV-1 High-level Operational Concept:
  - Analysts, security leads, auditors and administrators work in a Fiori 3 web application; other systems use the same REST API.
  - Each role sees and changes only what its scopes allow (Display, Edit, Approve, Admin).
  - ETD service provides consistent threat-state data and response metadata.
- OV-5 Operational Activity Model:
  - Ingest security event -> correlate with rules and indicators -> triage alert -> escalate to incident -> contain, recover and close.
  - Create user -> hand over initial password -> user sets own password -> change roles, end sessions or deactivate.
- OV-6 Event-Trace:
  - Rule trigger and IOC matches can drive incident updates and integration workflows.

## Service-Oriented View (SOV)

- SOV-1 Service Interface:
  - REST interfaces under `/api/v1/etd` (security data), `/api/v1/auth` (sign-in) and `/api/v1/iam` (users); description at `/api/v1/openapi.json`.
- SOV-2 Service Realization:
  - Inbound adapters: HTTP controllers.
  - Application services: use-case classes.
  - Outbound adapters: document stores (memory, file, PostgreSQL, MongoDB) and a threat-intel gateway stub.

## Logical View (LV)

- Domain entities:
  - Incident
  - ThreatIndicator
  - DetectionRule
  - Alert
  - SecurityEvent
  - LogSource
  - User
- Bounded context:
  - Enterprise Threat Detection context with explicit repository and gateway ports.

## Security Considerations

- Authentication: local users with JWT, or XSUAA on SAP BTP.
- Authorization: checked in every use case, against the roles currently stored for local users.
- Sessions: can be ended for one token (sign-out) or for a whole user (password change, deactivation, administrator).
- Passwords: PBKDF2-HMAC-SHA256 with 600,000 iterations, account lock after repeated failures, initial passwords must be replaced.
- Transport and API: optional TLS, HSTS, content security policy, JSON-only bodies, rate limits per client.
- Traceability: sign-ins, refused requests and user administration are audited.
- Residual risks: audit log, sign-out list and rate limit counters are kept in memory per process; the OpenUI5 library is loaded from an external CDN.

## Deployment Notes

- Local: one process serves the API and the frontend; memory storage by default.
- SAP BTP: approuter, backend, XSUAA and PostgreSQL as described in `mta.yaml`.
- Several instances need a shared `ETD_JWT_SECRET` in local mode. Rate limits, sign-outs and the audit log are then still separate per instance.
