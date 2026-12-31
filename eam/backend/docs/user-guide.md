# User Guide – Enterprise Asset Management

<!-- markdownlint-disable MD013 MD060 -->

This guide is for technicians, maintenance planners, supervisors and viewers working with the Fiori app (`/`) or the web UI (`/ui/`). The in-app help (question mark in the header) has the same topics in English, French, German and Japanese.

## Signing in and the header

1. Open the application and sign in with your user name and password. You can choose the language on the sign-in page.
   - Fill in **Tenant** only if the sign-in asks for it, which happens when your user name exists in more than one tenant. Your administrator gives you the tenant key.
2. The header (shell bar) offers:
   - **Search**: type a number, name or description (at least two characters), for example an equipment number, a pump name or an order number.
     - Suggestions appear while you type.
     - *Enter* opens the result page with hits grouped by object type.
     - *Show all* opens the filtered list.
   - **Notifications** (bell): exceptions that need attention, most severe first. They are open breakdowns, overdue orders, urgent notifications, orders to release or close, maintenance plans due and expiring warranties. Each entry opens the matching list; the counter refreshes every minute.
   - **Help** (question mark): opens the help topic of the current page.
   - **User menu** (your initials) shows your name, roles and tenant and contains:
     - **Language EN / FR / DE / JA**: switches immediately; the application reloads and the choice is stored in your profile.
     - **My Profile**: display name, e-mail and preferred language; roles and authorizations are shown.
     - **Settings**: language and theme (SAP Quartz Light / Dark, High Contrast) of this browser.
     - **Change Password**, **Users and Roles** (administrators), **Tenants** (platform administrators), **Help**, **Sign Out**.

With SAP BTP sign-in (XSUAA), your organization's identity provider manages your personal data and password, so the profile is read-only.

## Home page

- **Needs attention** strips, each with a *Show* link to the list.
- KPI tiles:
  - equipment availability, with the mean time to repair
  - open maintenance orders, with the backlog in hours and days of capacity
  - open notifications, with the share of planned maintenance
  - maintenance cost of the year
- **Orders due**: open orders by planned start; overdue ones are red.
- **Preventive maintenance due**: active plans by next due date. Plans within their call horizon are orange, overdue ones red.
- **Schedule Due Plans** (planners): creates the orders of all plans that are due.
- The tile groups *Technical Objects*, *Execution* and *Preventive Maintenance* open the list reports.

## Corrective maintenance

| Step | Who | Where | Action |
|------|-----|-------|--------|
| 1 | Technician | Maintenance Notifications → *Create* | Short text, type (e.g. *Breakdown*), priority and equipment. The functional location, the required dates (from the priority) and the malfunction start of a breakdown are filled in |
| 2 | Technician or planner | Notification object page | *Create Order*: optionally choose the work center and planned hours. A breakdown becomes an emergency order; the notification is now *In Process* |
| 3 | Planner | Order object page | *Edit*: planned dates and hours, assignee. The cost estimate follows the work center's hourly rate |
| 4 | Supervisor | Order object page | *Release* (needs a work center) |
| 5 | Technician | Order object page | *Start Work*. For a repair, the equipment is now *In Maintenance* |
| 6 | Technician | Order object page | *Complete*: enter actual hours and findings. The equipment is back in operation, the notification is completed and the actual cost is calculated |
| 7 | Supervisor | Order object page | *Close* once costs and documentation are final; the order can no longer be changed |

Corrections:

- **Reopen** a completed order to continue the work.
- **Reset to Created** a released order.
- **Cancel** an order before work starts; its notification goes back to *Outstanding*.
- **Postpone** or **Cancel** a notification that will not be handled now.

## Preventive maintenance

1. **Create a maintenance plan** (planner) with a cycle and a call horizon (*lead time*). A cycle is every n days, weeks, months or years. The first due date defaults to the start date.
2. **Add maintenance items**: the equipment or location, order type, planned hours and task list. The work center defaults from the equipment.
3. **Schedule** the plan from its object page, or with *Schedule Due Plans* on the home page. One order is created per active item for the due date, and the plan moves on by one cycle. Scheduling the same due date twice creates no duplicates.
4. Release and execute the orders like corrective orders.

Plans counted in operating hours or kilometers are scheduled manually; they have no calendar due date. Planners can **Suspend** and **Resume** a plan; a supervisor **Completes** it. Completed plans take no new items.

## Technical objects

- **Functional locations** form the plant structure through the *parent location*. Cycles are rejected.
- **Equipment** is installed at a functional location and has a main work center, a criticality, warranty dates and spare parts. Its object page shows the **maintenance history**:
  - open orders and notifications
  - breakdowns and the mean time to repair
  - maintenance cost of the year
  - warranty
  - the maintenance plans that cover it
- **Decommission** (supervisor) is final. Equipment with open orders cannot be decommissioned. Decommissioned objects take no new notifications or orders.
- **Spare parts** are numbered per equipment (`0010`, `0020`, …); mark critical parts to keep them on stock.

## Lists and object pages

- Lists offer a search field, a status filter, sorting by column and CSV export. You can bookmark deep links such as `#/maintenance-orders?status=created`.
- On object pages, use *Edit*, *Save* and *Cancel*. Errors appear at the field and in the message button of the footer.
- Process buttons appear only when the status and your authorization allow them; the backend checks the same rules.
- Related objects, such as the spare parts, notifications and orders of an equipment, are listed at the bottom.

## Roles

| Role | May |
|------|-----|
| Viewer | Display everything |
| Technician | Report malfunctions; create orders from notifications; start, complete and reopen orders |
| Maintenance Planner | Maintain technical objects, spare parts, work centers, plans and items; plan and schedule orders |
| Maintenance Supervisor | Additionally release and close orders, decommission equipment and locations, complete plans |
| Administrator | Additionally manage the users of the tenant |
| Platform Administrator | Additionally manage tenants (provider only) |
