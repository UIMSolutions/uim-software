# User Guide – BW (Business Warehouse)

<!-- markdownlint-disable MD013 MD060 -->

This guide is for modelers, data engineers, analysts, planners, BW architects and viewers. It covers the Fiori app (`/`) and the web UI (`/ui/`). The in-app help (question mark in the header) has the same topics in English and German.

## Signing in and the header

1. Open the application and sign in with your **tenant**, user name and password.
   - Leave the tenant field empty for the provider organization. The field is shown only when the service runs with several tenants, and the app remembers the last tenant you used.
   - You can choose the language on the sign-in page.
   - After 5 failed attempts the account is locked for 15 minutes.
2. The header (shell bar) shows your tenant next to the title and offers:
   - **Search**: type a technical name (e.g. `ZSALES_01`, `0CUSTOMER`), a name or a word of a description (at least two characters). Suggestions appear while you type. *Enter* opens the result page with hits grouped by object type.
   - **Notifications** (bell). The counter shows unread messages and refreshes every minute.
     - *Inbox*: personal messages, such as failed or successful runs of chains you started or are notified about, activated and obsolete objects, and analysis authorizations assigned to you. Open a message to go to its object. Use *Mark all as read* and *Dismiss all*, or swipe or close a single message.
     - *Needs Attention*: failed chains and loads, expiring analysis authorizations, chains that never ran, draft InfoObjects, revised CompositeProviders and locked data slices. Each entry opens the filtered list.
   - **Help** (question mark): opens the help topic of the current page.
   - **User menu** (your initials):
     - **Language EN / DE**: switches immediately. The app reloads and the choice is stored in your profile.
     - **My Profile**: display name, e-mail and preferred language. Shows your tenant, roles and authorizations.
     - **Settings**: language and theme of this browser.
     - **Change Password**: needs at least 10 characters with upper- and lower-case letters and a digit, and must not contain your user name.
     - **Users and Roles** (administrators), **Tenants** (platform operators), **Help**, **Sign Out**.

With SAP BTP sign-in (XSUAA), your organization's identity provider manages your personal data and password, so the profile is read-only.

## Home page (launchpad)

- **Needs Attention**: the items above; *Show* opens the filtered list.
- **KPIs** of the last 24 hours: process chain runs (with failed runs), success rate (with the average run time), loaded records (with the number of scheduled chains), query executions (with source systems and published APIs) and the number of warehouse objects with the share in productive use. Click a KPI to open the matching list.
- **Recent runs** (open the run log), **next scheduled chains**, **object versions** (draft, active, revised, obsolete), **source systems** and **most executed queries**.
- Tile groups *Modeling*, *Data Integration and Monitoring* and *Analytics, Planning and Governance*, one tile per object type with the number of objects and those still to activate (run logs: failed runs). Administrators also see the *Users*, *Roles*, *Tenants*, *Help* and *API* tiles.

## Object versions

| Status | Meaning | Next steps |
|--------|---------|------------|
| Draft | new, not yet in productive use | *Activate* (Approve) |
| Active | in productive use | a change makes it *Revised*; *Mark Obsolete* (Approve) |
| Revised | changed after activation; the change still has to be activated | *Activate* (Approve); *Mark Obsolete* |
| Obsolete | out of use, sealed (no more changes) | delete |

- An object can only be activated when the objects it references are active (for example a DTP needs an active transformation, a query an active provider).
- An object that is still referenced cannot be deleted; one that active objects still use cannot be marked obsolete. The **Where-Used** panel shows who uses it.
- Run logs are written by the system and are not versioned.

## Typical flow: from source to query

| Step | Who | Where | What |
|------|-----|-------|------|
| 1 | Modeler | *InfoAreas*, *InfoObjects* | Create the InfoArea and the characteristics and key figures (amounts and quantities with a unit InfoObject) |
| 2 | Modeler | *DataStore Objects*, *CompositeProviders* | Create the aDSO with key and data fields, and a CompositeProvider for reporting |
| 3 | Data engineer | *DataSources*, *Transformations*, *Data Transfer Processes* | Connect the source system, map source to target, define the load (full / delta) |
| 4 | Data engineer | *Process Chains* | Put the DTPs into a chain with a schedule and a start time; set *Notify User* |
| 5 | BW architect | object pages | *Activate* the objects, dependencies first |
| 6 | Data engineer | chain object page | *Run Now*; the dialog shows the chain run and its steps. Afterwards the scheduler runs the chain at its next run time |
| 7 | Modeler / analyst | *Queries* | Create a query on the provider (rows, columns, variables); after activation *Execute* asks for the variables and shows the result |

When a step fails, the remaining steps are skipped, the chain shows *Failed*, the chain appears under *Needs Attention*, and the integrators and the notified user get a notification. Loads are simulated in this service: record counts are deterministic and no data is moved.

## Lists and object pages

- **Lists**: search field, status filter, sorting by column and CSV export.
  - Deep links such as `#/process-chains?lastRunStatus=failed` can be bookmarked. Field filters appear as tokens, and you remove one with its ×.
  - *Create* is shown when you hold the authorization that maintains the object type.
- **Object pages**: *Edit*, *Save* and *Cancel*. Errors are shown at the field and in the message button of the footer.
  - Header actions appear only when the status and your authorization allow them: *Activate*, *Mark Obsolete*, *Lineage*, *Execute* (queries) and *Run Now* (process chains). The backend checks the same rules.
- **Panels**: *Where-Used* (objects that reference this one), *Run History* (process chains, DTPs, queries) and *Related Objects*.
- **Lineage** shows the objects this object uses (upstream) and the objects that use it (downstream), up to three levels; choose an entry to open it.

## Roles

| Role | May |
|------|-----|
| Viewer | display everything |
| Analyst | execute queries |
| Modeler | maintain InfoAreas, InfoObjects, hierarchies, DataStore objects, CompositeProviders and queries; execute queries |
| Data Engineer | maintain DataSources, transformations, DTPs, process chains, data flows and open hub destinations; run chains |
| Planner | execute queries, maintain planning objects |
| BW Architect | all of the above, plus activate objects and mark them obsolete |
| Administrator | additionally manage users, custom roles, analysis authorizations, the audit log and metrics of the tenant |
| Platform Operator | onboard, suspend, resume and offboard tenants (provider only) |

Your administrator can also give you a **custom role** that combines individual authorizations.

## Files and attachments

- **Files** (left sidebar, *Workspace*): search, upload and download the files of your tenant. The usage bar shows the tenant quota.
- Drop a file onto the upload area, or click the area to choose one. Filter the list by file type and sort it by date, name or size.
- The pencil button edits the description of your own files (with *Approve*: of every file). The content of a file never changes: upload a new file instead.
- Every object page (DataSource, transformation, query, …) has an **Attachments** card where you can upload files directly to that object.
- Who may do what: *Display* downloads; *Edit*, *Integrate*, *Analyze* or *Plan* upload and delete own files; *Approve* also deletes files of others.
- Files are always downloaded, never opened in the browser. The SHA-256 digest is shown in the list.

## Sidebars, language and shortcuts

- The left navigation collapses to icons (button at the bottom, or the `[` key). Click a group heading (*Modeling*, *Data integration*, …) to fold that group away. The group of the current page always stays open.
- The right side panel opens with `]` or `?`. It has two tabs: *Help* (help for the current page, shortcuts) and *Notifications*. Drag its left edge, or focus the edge and use the arrow keys, to change its width. Double-click the edge to reset the width.
- Your browser remembers the collapsed navigation and groups, and whether the panel is open, its tab and its width.
- Switch between English and German in the user menu or under *Settings*. The choice is stored with your user. Dates and numbers follow the language (German: `22.12.2026 14:03`, `1,5 MB`).

## Administration in the app

- **Web UI**: *Administration › Users*, *Roles and authorizations* (authorization matrix) and *Audit log* in the left sidebar (administrators only).
- **Users and Roles** (Fiori: user menu or launchpad):
  - *Users* tab: create users with an initial password and roles, change roles, reset passwords, unlock accounts and deactivate users.
  - *Roles* tab: built-in roles are read only. Custom roles combine the authorizations Display, Edit, Integrate, Analyze, Plan, Approve and Admin.
  - Web UI: **Copy role** (in the matrix and on every role) starts a new custom role with the authorizations of an existing role, built-in roles included. The user form shows the user's **effective authorizations**, the union of all checked roles, and updates while you select.
  - The last administrator cannot be removed or demoted.
- **Tenants** (platform operators): onboard a tenant with key, name, user limit, run log retention and its first administrator. A tenant can also be edited, suspended (its sign-in is then refused), resumed, or offboarded (only when suspended; this deletes all of its data).
