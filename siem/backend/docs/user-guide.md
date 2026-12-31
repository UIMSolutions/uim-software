# User Guide – SIEM

<!-- markdownlint-disable MD013 MD060 -->

This guide is for SOC analysts, incident responders, detection engineers, SOC managers and viewers. It covers the Fiori app (`/`) and the web UI (`/ui/`). The in-app help (question mark in the header) has the same topics in English and German.

## Signing in and the header

1. Open the application and sign in with your **tenant**, user name and password.
   - Leave the tenant field empty for the provider organization. The field is shown only when the service runs with several tenants, and the app remembers the last tenant you used.
   - You can choose the language on the sign-in page.
   - After 5 failed attempts the account is locked for 15 minutes.
2. The header (shell bar) shows your tenant next to the title and offers:
   - **Search**: type an alert or incident number, a host, an IP, a user name or an indicator (at least two characters). Suggestions appear while you type. *Enter* opens the result page with hits grouped by object type.
   - **Notifications** (bell). The counter shows unread messages and refreshes every minute.
     - *Inbox*: personal messages, such as alerts raised or assigned to you, incidents opened or assigned to you, and rule changes. Open a message to go to its object. Use *Mark all as read* and *Dismiss all*, or swipe or close a single message.
     - *Needs Attention*: critical and high alerts, unassigned open alerts, active incidents and SLA breaches. Each entry opens the filtered list.
   - **Help** (question mark): opens the help topic of the current page.
   - **User menu** (your initials):
     - **Language EN / DE**: switches immediately. The app reloads and the choice is stored in your profile.
     - **My Profile**: display name, e-mail and preferred language. Shows your tenant, roles and authorizations.
     - **Settings**: language and theme of this browser.
     - **Change Password**: needs at least 10 characters with upper- and lower-case letters and a digit, and must not contain your user name.
     - **Users and Roles** (administrators), **Tenants** (platform operators), **Help**, **Sign Out**.

With SAP BTP sign-in (XSUAA), your organization's identity provider manages your personal data and password, so the profile is read-only.

## Home page (launchpad)

- **KPIs**: open alerts, alerts and events in the last 24 h, active incidents, SLA compliance, MTTA (mean time to acknowledge), MTTR (mean time to resolve) and false-positive rate. Click a KPI to open the matching list.
- **Severity breakdown** of the open alerts, **top alerts** by risk score, **top event sources** and **MITRE ATT&CK tactics**.
- Tile groups *Response* (alerts, incidents), *Detection* (security events, correlation rules, threat indicators) and *Inventory* (assets). Administrators also see the *Users*, *Roles*, *Tenants*, *Help* and *API* tiles.

## Typical flow: from event to closed incident

| Step | Who | Where | What |
|------|-----|-------|------|
| 1 | Log source / analyst | `POST /api/v1/siem/ingest` or *Security Events → Create* | Events arrive and are linked to an asset by host name or IP |
| 2 | System | Correlation engine | Enabled rules and active threat indicators raise an alert. Repeated matches extend the open alert |
| 3 | Analyst | Alert object page | *Assign to me* (acknowledges the alert), *Investigate*. Check the events, asset risk and indicator |
| 4a | Analyst | Alert object page | *Resolve* or *False Positive*, with a resolution |
| 4b | Responder | Alert object page | *Escalate*: creates an incident, or adds the alert to an existing one |
| 5 | Responder | Incident object page | *Investigate* → *Contain* (with containment actions) → *Eradicate* → *Recover*. The timeline lists alerts, events and status changes |
| 6 | SOC manager | Incident object page | *Close Incident* with a summary, plus lessons learned for high and critical incidents. The escalated alerts are resolved and the incident is sealed |

Each incident has an **SLA due date** based on its severity. Breached SLAs appear under *Needs Attention* and in the SLA compliance KPI.

## Detection engineering

- **Rule types**:
  - *Single event*: one matching event raises an alert.
  - *Threshold*: *n* matching events of one group (source IP, destination IP, user, host or asset) within a time window.
  - *Threat intelligence*: an event field equals an active indicator.
- **Lifecycle**: *Draft* → *Start Test Mode* → *Test Rule* (a dry run against the event history that shows matches and the alerts it would raise) → *Enable*, which needs the SOC manager. Further actions: *Disable* and *Retire*.
- **Threat indicators**: IP, domain, URL, file hash, e-mail, file name or user agent, each with TLP, confidence and validity. *Sightings* lists the matching events. An indicator can be expired, reactivated or revoked.

## Lists and object pages

- **Lists**: search field, status filter, sorting by column and CSV export.
  - Deep links such as `#/alerts?status=open&severity=critical` can be bookmarked. Field filters appear as tokens, and you remove one with its ×.
- **Object pages**: *Edit*, *Save* and *Cancel*. Errors are shown at the field and in the message button of the footer.
  - Actions appear only when the status and your authorization allow them. The backend checks the same rules.
- **Panels**: the incident *timeline*, the asset *risk* (score, open alerts and incidents), and the indicator *sightings*.

## Roles

| Role | May |
|------|-----|
| Viewer | display everything |
| Security Analyst | triage alerts (assign, acknowledge, investigate, resolve, false positive), ingest events, maintain assets and indicators |
| Incident Responder | additionally escalate alerts and work on incidents |
| Detection Engineer | additionally create, test, disable and retire correlation rules |
| SOC Manager | all of the above, plus enable rules, close incidents, revoke indicators and decommission assets |
| Administrator | additionally manage users, custom roles, the audit log and metrics of the tenant |
| Platform Operator | onboard, suspend, resume and offboard tenants (provider only) |

Your administrator can also give you a **custom role** that combines individual authorizations.

## Files and attachments

- **Files** (left sidebar, *Workspace*): search, upload and download the files of your tenant. The usage bar shows the tenant quota.
- Every object page (incident, alert, asset, …) has an **Attachments** card where you can upload files directly to that object.
- Who may do what: *Display* downloads, *Edit* uploads and deletes own files, *Approve* also deletes files of others.
- Files are always downloaded, never opened in the browser. The SHA-256 digest is shown in the list.

## Sidebars, language and shortcuts

- The left navigation collapses to icons (button at the bottom, or the `[` key). The right help panel opens with `]` or `?`. Your browser remembers both.
- Switch between English and German in the user menu or under *Settings*. The choice is stored with your user.

## Administration in the app

- **Web UI**: *Administration › Users*, *Roles and authorizations* (authorization matrix) and *Audit log* in the left sidebar (administrators only).
- **Users and Roles** (Fiori: user menu or launchpad):
  - *Users* tab: create users with an initial password and roles, change roles, reset passwords, unlock accounts and deactivate users.
  - *Roles* tab: built-in roles are read only. Custom roles combine the authorizations Display, Edit, Respond, Engineer, Approve and Admin.
  - The last administrator cannot be removed or demoted.
- **Tenants** (platform operators): onboard a tenant with key, name, user limit, retention and its first administrator. A tenant can also be edited, suspended (its sign-in is then refused), resumed, or offboarded (only when suspended; this deletes all of its data).
