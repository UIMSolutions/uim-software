# NAF v4 description

| Viewpoint | Content |
|---|---|
| C1 Capability taxonomy | Vulnerability management: record, assess (CVSS), assign, remediate, accept risk; identity and access management; audit |
| C2 Enterprise vision | One place that shows which known vulnerabilities affect which assets, and until when they must be fixed |
| S1 Service taxonomy | Authentication, users, vulnerabilities, assets, findings, overview, audit |
| S3 Service interfaces | REST/JSON over HTTPS, OpenAPI 3.1 at `/api/v1/openapi.json` |
| S4 Service functions | See the use cases in `backend/source/uim/platform/cve/application/usecases` |
| L2 Logical scenario | Analyst records a vulnerability and its findings; the owner fixes them; the manager decides on risk acceptance |
| L4 Logical activities | Finding: open -> in progress -> fixed, or accepted / false positive (manager only, with a reason) |
| L7 Logical data model | See `uml.md` |
| P1 Resource types | Service (D / vibe.d), web app (OpenUI5), approuter (Node.js, SAP BTP only) |
| P2 Resource structure | Browser -> TLS proxy or approuter -> service -> JSON files |
| P8 Policy | Roles Viewer, Analyst, Manager, Administrator; least privilege; security measures in `README.md` |
| A8 Standards | CVE, CWE, CVSS 3.1, JWT (RFC 7519), PBKDF2 (RFC 8018), BCP 47, OpenAPI 3.1 |
