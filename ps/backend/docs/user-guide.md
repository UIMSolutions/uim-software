# User Guide – Project System

<!-- markdownlint-disable MD013 MD060 -->

For project team members, planners and project managers. The question mark in the header opens the same topics inside the application, in English and German.

## Sign in

Enter your tenant, user name and password. Leave the tenant empty if you belong to the provider organization.

After five failed attempts the account is locked for 15 minutes. Your administrator can unlock it earlier.

## The header

- **Search** finds projects, WBS elements, activities, milestones, costs and budgets by number, name or any text field. *Enter* opens the full result.
- **Bell**: your messages, for example released, completed and locked projects, budgets to release, reached milestones, budget warnings and overdue work. *Needs Attention* lists everything that is open.
- **Question mark**: help for the current page.
- **Your initials**: language (EN / DE), profile, settings, change password and sign out. Administrators also find users, roles and tenants here.

## Web interface

Under `/ui` the same projects are available as plain web pages. The menu on the left opens the lists; the data, rights and rules are the same as in the Fiori app. Differences:

- The object page is a form right away. Fields you may not change are shown as text; only what you changed is saved.
- Status changes are made in the field *Status*, which offers the steps you may take next.
- A project links to its structure, cost report and objects.
- Switch the language in the user menu or already on the sign-in page.
- The menu on the left can be reduced to a bar of icons, and the question mark opens help for the current page on the right. The browser remembers both on wide screens. On small screens the help covers the page.
- Keys, outside input fields: `[` for the menu, `]` or `?` for the help, `Esc` closes the help where it covers the page.
- You are signed out after eight hours without activity.

The following sections describe the Fiori app.

## Home page

The top shows what needs attention, for example exceeded budgets, overdue projects and budgets waiting for approval. *Show* opens the matching list. Below are the key figures, costs and budgets of the active projects, pending decisions (oldest first), projects at risk and the next milestones.

## Lifecycles

| Object | Statuses |
|--------|----------|
| Project | Created → Released → Technically Completed → Closed; Created or Released ↔ Locked |
| WBS element | Created → Released → Technically Completed → Closed |
| Activity | Created → Released → Confirmed → Technically Completed → Closed |
| Budget | Planned ↔ Approved → Released ↔ Locked |
| Milestone | not reached ↔ reached |

Completed and confirmed objects can be reopened; closed ones cannot be changed any more. The object page shows only the actions you may use in the current status.

## Plan a project

1. Create the **project** with its number, type, dates, currency and project manager. Switch on *Budget Control* if postings must stay within the budget.
2. On the project page choose *Add WBS Element*. On a WBS element, *Add WBS Element* creates the next level and *Add Activity* a work package.
3. Enter planned work, dates and predecessors of the **activities**.
4. Add **milestones**. A billing or payment milestone has an amount.
5. Enter the planned **costs** by category.
6. Create the **budget** for the project or for a WBS element with everything below it.
7. The project manager approves and releases the budget and releases the project. Then release the WBS elements and activities.

The currency cannot be changed once costs or budgets exist, and objects cannot be moved to another project.

## Confirm work and milestones

Open a released activity, choose *Edit* and enter the actual work and dates. *Confirm* reports it as finished. Before that, progress is actual work divided by planned work, at most 99 %.

Choose *Reached* on a milestone. The date of today is entered unless you set another one.

## Costs and budgets

- Actual and committed costs can be entered once the project is released. The WBS element is taken from the activity, the posting date defaults to today.
- The current budget is original + supplement − return + transfer. Budgets of WBS elements distribute the budget of the project; they are not added to it.
- With *Budget Control*, costs beyond a released budget are rejected. The message names the budget and the amount still available.
- A locked budget accepts no further costs, also without budget control.
- From 90 % the project is shown as *Nearly Used Up*, above 100 % as *Exceeded*.
- After approval only project managers change a budget.

The **cost report** on the project page compares planned, actual and committed costs by category with the budgets. The **project structure** lists all WBS elements, activities and milestones top down.

## Finish a project

Complete the WBS elements and activities, then choose *Technically Complete* on the project. The project managers are notified and close it. A project can be closed only when nothing in it is still created or released.

*Lock* stops a project for a while: nothing that belongs to it can be changed until it is unlocked.

## Who may do what

| Role | May |
|------|-----|
| Viewer | see everything |
| Team Member | also confirm activities and report milestones |
| Project Planner | also maintain projects, structure, activities, milestones, costs and planned budgets |
| Project Manager | also release, lock and close projects, and approve, release and lock budgets |
| Administrator | also manage users and roles |

Your administrator can also give you a custom role.
