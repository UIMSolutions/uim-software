# Project System (PS) – Enhanced Architecture Specification

Reference blueprint for implementation. Date: 2026-12-24. Base: the vibed-ch-architecture (D, vibe.d 0.10.7, hexagonal layers, tabler.io with Diet templates and htmx) applied to the PS service in this repository.

Each item is marked as one of:

- [exists]: in the code today and kept as it is
- [change]: an existing part that is extended
- [new]: to be built

# 1. Overview

## 1.1 Goal

PS covers the core of SAP S/4HANA Project System: projects, work breakdown structure, activities, milestones, costs and budgets. This specification adds:

- a server-rendered web interface with a collapsible left and a collapsible right sidebar
- web screens for role and rights management
- file storage with attachments on project objects
- an English and German interface
- the parts of the SAP PS data model that are still missing

## 1.2 Key decisions

- The new interface is a second driving adapter, presentation/web, mounted under /ui. It calls the same use cases as the REST API and contains no business rules.
- The OpenUI5 frontend at / and the REST API under /api/v1 stay in service. They need no changes for the web interface.
- The six scopes and six built-in roles stay the only source of rights. File rights are derived from them, so custom roles, tokens and xs-security.json remain valid.
- File metadata goes into the document store. File content goes into a separate blob store.
- Each text has one source. The web interface reuses the labels of the OpenUI5 bundles.
- The sibling project gtt already contains a web interface of this kind. Use its presentation/web, views, public and blob store code as the starting point. Section 8.2 lists what must not be copied unchanged.

## 1.3 What is preserved

- Layer separation, the ports and the Container as the only composition root
- The generic entity interactor, which provides REST, metadata, validation and lifecycle rules for every entity in BusinessEntities
- StatusPolicy, PsEngine, budget control, roll-ups, notifications and housekeeping
- Tenant isolation, local sign-in, XSUAA mode, password policy and lockout
- The memory, file, PostgreSQL and MongoDB stores

# 2. Updated Architecture

## 2.1 Request paths

- /api/v1/... goes to ApiPipeline: bearer token, JSON errors [exists]
- /ui/... goes to WebController: session cookie, CSRF token, HTML pages and htmx fragments [new]
- / and all other paths go to the static OpenUI5 frontend [exists]

The router registers them in this order. The static handler matches every path, so /ui must be registered before it.

Both pipelines call authenticateToken, which checks the token, the tenant status and the user status, and reloads the roles. A revoked right therefore takes effect with the next request in both interfaces.

## 2.2 Directory structure (additions only)

```text
backend/
  views/                                  Diet templates [new]
    layout.dt, head.dt, login.dt, error.dt
    dashboard.dt, list.dt, list_rows.dt, form.dt, search.dt
    project_structure.dt, project_costs.dt
    files.dt, file_rows.dt, context_panel.dt
    admin_users.dt, admin_user_form.dt
    admin_roles.dt, admin_role_form.dt
    admin_tenants.dt, admin_tenant_form.dt, admin_audit.dt
    profile.dt, settings.dt, help.dt, notifications.dt
  public/ps.css, public/ps.js             embedded, served under /ui/static [new]
  data/i18n/ui.properties, ui_de.properties    texts used only by the web interface [new]
  source/uim/platform/ps/
    domain/entities/stored_file.d         [new]
    domain/services/file_policy.d         file names, content types [new]
    application/usecases/manage_files.d   [new]
    ports/storages/package.d              adds IBlobStore [change]
    ports/repositories/package.d          adds IFileRepository [change]
    persistence/storages/blobs.d          memory and filesystem [new]
    persistence/storages/blobs_s3.d       object storage [new, phase 5]
    presentation/http/files.d             upload and download helpers [new]
    presentation/http/controllers/files.d REST API [new]
    presentation/web/                     [new]
      controller.d, session.d, models.d, forms.d
      admin_pages.d, file_pages.d
```

## 2.3 Data model: SAP PS and this service

Existing entities, unchanged by the five features:

- Project: project definition (SAP table PROJ), collection ps_projects
- WBSElement: WBS element with hierarchy (PRPS, PRHI), ps_wbs_elements
- NetworkActivity: activity of a network (AFVC, AFVV), ps_network_activities
- Milestone: milestone with billing amount (MLST), ps_milestones
- ProjectCost: planned, committed and actual cost records, ps_costs. In SAP these are postings in ACDOCA and the commitment tables.
- ProjectBudget: budget with supplement, return and transfer (BPGE, BPJA), ps_budgets
- User, RoleDefinition, Tenant, Notification

New entity for file storage:

- StoredFile, ps_files. Described in section 6.

New entities that close gaps in the SAP PS model. They are independent of the five features and come last (phase 6):

- Network (AUFK, AFKO), ps_networks
  - Fields: networkNumber, name, projectId, wbsElementId, networkProfile, scheduling type, planned dates, status
  - NetworkActivity gets an optional networkId. Activities without a network remain valid.
- ActivityRelationship (AFAB), ps_activity_relationships
  - Fields: projectId, predecessorId, successorId, type (finishToStart, startToStart, finishToFinish, startToFinish), lagDays
  - Replaces the comma-separated field predecessors. Existing values are migrated as finishToStart with lag 0. The field stays readable, and writing it creates or removes relationships.
  - The existing cycle check moves to these records.
- WorkConfirmation (AFRU), ps_confirmations
  - Fields: projectId, activityId, postingDate, work, remainingWork, finalConfirmation, person, reversalOf
  - Records are never changed, only reversed. actualWork becomes their sum.
  - A client that still sends actualWork creates a confirmation for the difference, so the API stays compatible.
- SettlementRule (COBRA, COBRB), ps_settlement_rules
  - Fields: projectId, wbsElementId, receiverType (costCenter, asset, order, profitabilitySegment), receiver, percentage, validFrom, validTo
  - The percentages of one sender must not exceed 100. Settlement itself is triggered through IIntegrationGateway.

Rules for all four:

- They are added to BusinessEntities, PsSources and numberFieldOf. REST, metadata and web forms follow from that.
- They carry projectId, so the frozen-project rule applies.
- Scopes: Collaborate to create a WorkConfirmation, Edit for everything else.

## 2.4 Web session

- Local mode: POST /ui/login calls the existing AuthenticationUseCase. The JWT is stored in the server-side session and never reaches the browser. The session id changes at sign-in.
- XSUAA mode: the approuter forwards the token in the Authorization header. The web pipeline reads the principal from that header and uses the session only for CSRF token, language and theme.
- The session token is renewed in the last ten minutes before it expires (local mode).
- Cookie: ps.session, HttpOnly, SameSite=Strict. Secure is set by configuration, because behind a TLS proxy the service itself sees plain HTTP.
- Every POST needs a valid CSRF token, sent as form field _csrf or as header X-CSRF-Token.
- An expired session leads to the sign-in page. For htmx requests the response uses HX-Redirect; otherwise the sign-in page would be inserted into a table.

## 2.5 Pages of the web interface

- /ui/ launchpad: attention list, key figures, pending decisions, projects at risk, next milestones (OverviewUseCase)
- /ui/:set and /ui/:set/:id: list and object page for every entity, generated from the entity metadata
- /ui/projects/:id/structure and /ui/projects/:id/costs: existing project structure and cost report
- /ui/files: file storage
- /ui/admin/users, /ui/admin/roles, /ui/admin/tenants, /ui/admin/audit: administration
- /ui/search, /ui/notifications, /ui/profile, /ui/settings, /ui/help
- /ui/login, /ui/logout, /ui/static/:file

Fixed paths are registered before /ui/:set. No entity set may be named admin, files, search or like any other fixed path.

# 3. Feature: Collapsible Left Sidebar

## 3.1 Purpose and content

Main navigation. The server renders only the entries the user may open.

- Overview
- Projects: projects, WBS elements, activities, milestones
- Controlling: costs, budgets
- Workspace: files
- Administration: users, roles and audit log (scope Admin); tenants (scope TenantAdmin in the provider tenant)
- Help

## 3.2 Where it fits

- Frontend: tabler vertical navbar in views/layout.dt; behaviour in public/ps.js; widths in public/ps.css
- Backend: WebController builds the entries from BusinessEntities and the scopes of the principal
- Data model: no change

## 3.3 Behaviour

- From 992 px: toggles between full width and an icon bar. In the icon bar the labels appear as tooltips.
- Below 992 px: hidden behind a menu button and opened as a collapsible menu.
- Toggle: button in the top bar, button at the bottom of the sidebar, or the [ key outside input fields.
- State: localStorage key ps.sidebar.left.collapsed. ps.js runs in the head, so the state applies before the first paint and the page does not jump.
- Accessibility: aria-expanded and aria-controls on the toggles, aria-current on the active entry.

# 4. Feature: Collapsible Right Sidebar

## 4.1 Purpose and content

Context for the current page, in two tabs:

- Details, on object pages only: status and next lifecycle steps, key dates, created and changed by, attached files with upload
- Help: help topics for the current page and keyboard shortcuts

Pages without an object show only Help.

## 4.2 Where it fits

- Frontend: aside element in views/layout.dt. The Details tab is an htmx fragment (context_panel.dt), loaded when the panel is first opened.
- Backend: GET /ui/:set/:id/context. It reads the object through its use case and the files through ManageFilesUseCase, so both checks apply.
- Data model: no change

## 4.3 Behaviour

- Closed by default.
- From 1200 px: takes its own column and the content becomes narrower.
- Below 1200 px: overlays the content with a backdrop. Focus moves into the panel, and Esc closes it and returns the focus.
- Toggle: button in the top bar, or the ] or ? key outside input fields.
- State: localStorage key ps.sidebar.right.open, applied from 1200 px only.
- After a file upload or a status change, the server sends the event ps:context-changed through HX-Trigger and the panel reloads.

## 4.4 Interaction of the two sidebars

- They have separate keys and separate CSS classes and never change each other's state.
- Between 992 px and 1200 px the left sidebar is in the layout and the right one is an overlay. The content keeps a usable width.
- On small screens, opening one closes the other.

# 5. Feature: Role and Rights Management

## 5.1 Permission model

A user holds roles, a role grants scopes, and a scope allows actions. Rights apply to the whole tenant. The rights of a user are the union of all assigned roles; there are no denials.

Scopes [exists]:

- Display: read all project data
- Collaborate: confirm released activities and report milestones
- Edit: maintain projects, WBS elements, activities, milestones, costs and planned budgets
- Approve: release, lock and close projects; approve, release and lock budgets
- Admin: users, roles, audit log and metrics of the own tenant
- TenantAdmin: tenants; effective only in the provider tenant and never part of a custom role

Built-in roles [exists], read-only:

- Viewer: Display
- TeamMember: Display, Collaborate
- ProjectPlanner: Display, Collaborate, Edit
- ProjectManager: Display, Collaborate, Edit, Approve
- Administrator: Display, Collaborate, Edit, Approve, Admin
- PlatformOperator: Display, TenantAdmin

Custom roles [exists]: named sets of scopes per tenant. Display is always included.

Further checks that apply on top of the scopes [exists]:

- StatusPolicy: which status change needs Approve or Edit
- Team rule: without Edit, only the fields for work and milestone reporting may change
- Frozen projects: nothing changes in locked or closed projects

## 5.2 Where it fits

- Domain: Scope, Role, scopesOf, StatusPolicy [exists]
- Application: requireScope, RoleResolver, ManageUsersUseCase, ManageRolesUseCase, ManageTenantsUseCase [exists]
- Presentation: admin_pages.d and the admin_*.dt templates [new]
- Data model: ps_users and ps_roles, unchanged

Use cases enforce the rights. Templates only hide what the user cannot do; a hidden button is never the protection.

## 5.3 Screens of the admin interface

All screens need Admin, except Tenants, which needs TenantAdmin.

Users, /ui/admin/users

- Table: name, user name, roles, status (active, inactive, locked), last sign-in
- Search and filter by role and status
- Actions: create, edit, unlock, delete with confirmation

User form, /ui/admin/users/new and /ui/admin/users/:id

- User name, display name, email, language, active
- Roles as checkboxes, built-in and custom. PlatformOperator appears only if the acting user may grant it.
- Effective rights: the scopes that result from the selected roles, updated by htmx before saving
- Initial password or password reset

Roles, /ui/admin/roles

- Matrix: roles in rows, scopes in columns, number of users per role
- Built-in roles carry a lock symbol; custom roles open for editing

Role form, /ui/admin/roles/new and /ui/admin/roles/:id

- Name (fixed after creation), description, scopes with an explanation of each
- List of users who hold the role
- Delete is available only when no user holds it

Tenants, /ui/admin/tenants

- Table: key, name, status, users, documents
- Actions: onboard with first administrator, edit limits and retention, suspend, resume, offboard

Audit log, /ui/admin/audit

- Time, action, user, object, result, details
- Filter by action group (sign-in, users, roles, files) and result

## 5.4 Safeguards

- At least one active administrator must remain, and administrators cannot lock themselves out [exists].
- Roles in use cannot be deleted [exists].
- PlatformOperator can be granted only by users allowed to do so [exists].
- A direct request to an admin page without the scope returns 403 and an error page [new].

## 5.5 XSUAA mode

Users and role assignments live in SAP BTP. The user screens are therefore hidden, the role screen shows the built-in roles read-only, and a note points to the BTP cockpit. Audit log and tenants work as in local mode.

# 6. Feature: File Storage

## 6.1 Storage approach

- Metadata: StoredFile in the document store, collection ps_files
- Content: port IBlobStore with put, get, remove, purgeTenant and healthy
- The content is addressed by tenant and generated file id. The original file name is never part of a path.

Adapters, selected with files.type:

- memory: development and tests; content is lost at restart
- filesystem: one folder per tenant; written to a temporary file, then renamed
- s3: S3-compatible object storage, needed for SAP BTP and for several instances without a shared volume
- disabled: no uploads; file entries are hidden in the interface
- auto (default):
  - memory with the memory document store
  - s3 if an object storage service is bound
  - disabled on Cloud Foundry without such a service, because local disks there do not survive a restart
  - filesystem otherwise

## 6.2 Data model: StoredFile

- id, tenantId
- name: cleaned original file name, at most 200 bytes
- contentType: as declared at upload, for information only
- size in bytes, sha256
- description, at most 1000 characters
- entitySet and entityId: the object it is attached to; both empty for a file of the tenant workspace
- createdBy, createdAt, modifiedBy, modifiedAt

Files can be attached to all entities in BusinessEntities. Content is immutable; a new version is a new file. StoredFile itself is not in BusinessEntities, because its content does not fit the generic JSON interactor.

## 6.3 Access control

- List, open and download: Display
- Upload: Collaborate or Edit
- Change description, delete: the uploader while holding Collaborate or Edit; Approve for files of others
- Locked or closed project: no upload, change or deletion of files attached to the project or its objects. Downloads remain possible.
- Workspace files are visible to every user of the tenant with Display. The upload form says so.

Effect on the built-in roles:

- Viewer: download
- TeamMember, ProjectPlanner: download, upload, manage own files
- ProjectManager, Administrator: download, upload, manage all files
- PlatformOperator: download within the provider tenant only

All rules live in ManageFilesUseCase. The REST API and the web interface call mayUpload and mayChange to decide which actions to offer.

## 6.4 REST API

- GET /api/v1/files with the filters entitySet, entityId and search
- POST /api/v1/files: multipart with file, description, entitySet and entityId
- GET /api/v1/files/usage: number, bytes, quota
- GET /api/v1/files/:id: metadata
- GET /api/v1/files/:id/content: download
- PATCH /api/v1/files/:id: description
- DELETE /api/v1/files/:id

## 6.5 Upload flow

1. The browser checks the size against the limit and warns before sending.
2. The pipeline authenticates the user and checks the upload scope and Content-Length before it parses the form. A request that is not allowed is rejected without buffering its content.
3. vibe.d writes the parts to temporary files. The web pipeline then checks the CSRF token.
4. The use case checks name, size, quota, target object and project status.
5. It generates an id and repeats this until the id is unused, because put would overwrite existing content.
6. It computes the SHA-256 digest, stores the content and then the metadata. If the metadata cannot be saved, the content is removed again.
7. It writes an audit entry. The page shows a message and reloads the file list.

## 6.6 Download flow

1. The use case checks Display and loads the metadata for the tenant of the user. A file of another tenant returns 404.
2. It reads the content and writes an audit entry.
3. The response is always an attachment, with nosniff, a sandbox content security policy and no-store. Uploaded HTML or SVG can therefore not run in the application.

There are no public or pre-signed links. Every download passes the rights check.

## 6.7 Interaction with existing components

- ReferenceRegistry: an object with attached files cannot be deleted (409, as for other references). Use registerUsage for each entity set.
- ManageTenantsUseCase: offboarding purges ps_files and, through a new hook, the content of the tenant.
- Health check: also reports the blob store.
- Object pages and the Details tab of the right sidebar show the attached files.

## 6.8 Configuration

- files.type, PS_FILES_STORAGE: auto
- files.path, PS_FILES_PATH: data/files. In containers use data/store/files, which is on the existing volume.
- files.maxFileMb, PS_FILES_MAX_MB: 25
- files.tenantQuotaMb, PS_FILES_QUOTA_MB: 1024 (0 = unlimited)

# 7. Feature: Internationalization (English and German)

## 7.1 Where translations are stored

Properties files with one key per line, embedded into the binary at compile time:

- backend/data/i18n/messages.properties and messages_de.properties: errors, validation, notifications [exists]
- frontend/i18n/i18n_en.properties and i18n_de.properties: labels of fields, entities, values, roles and scopes, and help texts [exists], now also read by the backend
- backend/data/i18n/ui.properties and ui_de.properties: texts used only by the web interface, with the prefix ui., admin. or files. [new]

MessageCatalogs loads the three sets for each language into one catalog. This needs one line in dub.sdl:

```text
stringImportPaths "data/i18n" "views" "public" "../frontend/i18n"
```

The existing message and frontend bundles share no key. A unit test keeps it that way for all three sets.

## 7.2 How the language is chosen

The first match wins:

1. The parameter lang or sap-language in the URL
2. The choice stored in the session
3. The language in the user profile, copied into the session at sign-in
4. The Accept-Language header of the browser
5. English

## 7.3 How the language is switched

- User menu or /ui/settings: POST /ui/settings stores the choice in the session and in the user profile, then returns to the same page.
- The sign-in page has a language switch that works before sign-in.
- In XSUAA mode the profile is not editable, so the choice applies to the session.
- The OpenUI5 frontend keeps its own switch. Both interfaces write the profile, but OpenUI5 prefers the choice stored in the browser.

## 7.4 Rules

- Templates contain no literal texts; they call page.t with a key.
- Dates and numbers follow the language: 24.12.2026 and 1.234,56 in German, 12/24/2026 and 1,234.56 in English. Input fields and the API keep ISO dates and a decimal point.
- Enumeration values are stored as codes and translated on display.
- Data entered by users is not translated.
- The html element carries the lang attribute.
- Missing keys fall back to English, then to the key. A unit test fails if a key is missing in one language.
- Custom role names are shown as entered. Built-in roles and scopes are translated.

## 7.5 Where it fits

- Infrastructure: MessageCatalogs [change]
- Presentation: language in WebSessions, translator function in the page model [new]
- Domain and application: unchanged; they pass on keys and arguments, never texts
- Data model: User.language [exists]

# 8. Implementation Notes

## 8.1 Conflicts checked and their resolution

- Request size: the listener accepts 1 MiB today, and vibe.d applies the limit to all routes. Raise it to maxFileMb + 1 MiB. JSON routes must keep 1 MiB: ApiContext.body_ reads at most that much, and other web forms are rejected by Content-Length.
- Memory: uploads and downloads are held in memory. Allow four transfers at a time, answer further ones with 503, and raise the container limit from 256 MB to 512 MB.
- CSRF and multipart: the token is in the form, so it can be checked only after parsing. Scope and size are therefore checked first (section 6.5).
- Approuter: today every path outside /api is served from local files. Add this route before the catch-all route, without the approuter's CSRF check because /ui has its own:

```text
source: ^/ui(/.*)?$    target: /ui$1    destination: ps-backend
authenticationType: xsuaa    csrfProtection: false
```

- Approuter API route: it keeps its CSRF check, so REST uploads through the approuter need the X-CSRF-Token header.
- Several instances: sessions and token revocations are kept in memory. Run one instance or use sticky sessions. A shared session store, for example Redis, is a later step.
- Session growth: the in-memory session store does not expire entries. Add a store with an idle timeout of eight hours and a shorter one for sessions without sign-in.
- Content security policy: the API policy forbids everything and stays. The web pages need their own policy that allows the application and the pinned tabler and htmx sources. No inline scripts.
- Audit log: file downloads add entries to a log that holds 2000 events in memory. All events are also written to the service log, which remains the permanent record. A persistent audit log is a later step.

## 8.2 Differences from the gtt implementation

Reuse the gtt code, with these corrections:

- Add the approuter route for /ui; gtt has none.
- Take the principal from the Authorization header in XSUAA mode; gtt reads only the session.
- Do not use the filesystem store on Cloud Foundry.
- Check that a generated file id is unused.
- Take field labels from the OpenUI5 bundles instead of a second copy.
- Set the Secure attribute of the cookie by configuration.
- Add the frozen-project rule for files, the Details tab and the tenant screens.

## 8.3 Build and deployment changes

- dub.sdl: the import paths of section 7.1
- Containerfile and Dockerfile: copy backend/views, backend/public and frontend/i18n into the build stage before dub build. frontend/i18n must be at /build/frontend/i18n.
- k8s: PS_FILES_PATH on the existing volume, memory limit 512Mi, server.secureCookies on
- mta.yaml: memory 512M, object storage service for files
- New setting server.secureCookies, PS_SECURE_COOKIES: false by default, true behind TLS

## 8.4 Order of implementation

Each phase can be released on its own.

1. Web foundation: session, pipeline, layout, sign-in, language catalogs and switch, list and object pages, approuter route
2. Both sidebars, with the Help tab
3. Administration screens
4. File storage: use case, memory and filesystem stores, REST API, file page, Details tab, offboarding
5. Object storage adapter for SAP BTP
6. SAP PS data model: networks and relationships first, then confirmations, then settlement rules

Internationalization comes first because every template depends on it.

## 8.5 Acceptance tests

- Rights: each built-in role against each page and file action, through both /api and /ui; 403 without the scope
- Tenants: a file id of another tenant returns 404; offboarding leaves no content behind
- Session: a POST without a CSRF token is rejected; a deactivated user loses access with the next request
- Files: size limit, quota, names with path segments, HTML and SVG served only as attachment, frozen project, object with files not deletable
- Languages: the same keys in both languages, no duplicate keys across the sets, switching before and after sign-in
- Sidebars: state survives a reload, keys do nothing inside input fields, use by keyboard only, widths 375, 1024 and 1440 px
- Regression: dub test and tests/smoke.sh pass unchanged after every phase

## 8.6 Limits of this specification

- Rights apply per tenant, not per project. SAP can restrict access further, for example by controlling area or person responsible. If this is needed, it must be checked in the repositories and use cases, not in the web interface.
- Uploaded files are not scanned for viruses. If required, add a scanning gateway before step 5 of the upload flow.
- Not covered: capacity planning, results analysis, claims, and scheduling with forward and backward calculation.

## 8.7 Documents to update with the implementation

- README.md: web interface, file API, new settings
- backend/docs/user-guide.md and administration.md: new screens, backup of files
- naf.md and uml.md: web adapter, blob store, new entities
