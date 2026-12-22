# User Guide – Asset Strategy and Performance Management

<!-- markdownlint-disable MD013 MD060 -->

This guide is for engineers, change managers, suppliers and everyone else who works with product data. It covers the web UI (`/ui/`) and the Fiori app (`/`). The question mark in the header opens the same topics inside the application, in English and German.

## Sign in

Enter your tenant, user name and password. Leave the tenant empty if you belong to the provider organization.

After five failed attempts the account is locked for 15 minutes. Your administrator can unlock it earlier.

## The header

- **Search** finds products, structures, BOMs, specifications, recipes, documents, change requests and collaborations by number, name or any text field. *Enter* opens the full result.
- **Bell**: your messages, for example:
  - submitted, approved, rejected and implemented change requests
  - releases
  - assignments
  - quality issues
  - overdue work

  *Needs Attention* lists everything that is open.
- **Question mark**: help for the current page.
- **Your initials**: language (EN / DE), profile, settings, change password and sign out. Administrators also find users, roles and tenants here.

## Sidebars (web UI)

- **Left**: the navigation. Collapse it to icons with the button at the bottom or in the header, or with the `[` key.
- **Right**: help for the current page. Open and close it with the question mark, or with the `]` or `?` key. `Esc` closes it.

Your browser remembers both. The `/` key jumps to the search.

## Home page

The top of the page shows what needs attention:

- blocked products
- critical and overdue change requests
- open quality issues
- objects waiting for release

*Show* opens the matching list.

Below that are:

- the key figures: portfolio, release rate, open changes, change cycle time, collaborations, documents
- the **pending decisions**, oldest first
- the **change hotspots**: products with the most open change requests
- the active products by type

## Lifecycles

| Object | Statuses |
|--------|----------|
| Product | In Design → In Review → Released → Phase-Out / Blocked → Obsolete |
| Structure, BOM, specification, recipe, document | Draft → In Review → Released → Obsolete |
| Change request | Draft → Submitted → In Review → Approved / Rejected → Implemented → Closed (or Cancelled) |
| Collaboration | Open → In Progress → Resolved → Closed (or Cancelled) |

The object page shows the actions allowed in the current status, for example *Submit for Review*, *Release*, *Revise* or *Approve*. Buttons you may not use are not shown.

- **Released versions are locked.** Only their status can change. To change one, choose *Revise* (change managers) or *Raise Change Request*.
- **Revise** opens a released object for review and moves its revision on: A → B, Z → AA, 01 → 02.
- **Obsolete** objects can no longer be changed.

## Build a product

1. Create the components and materials as products. Their type is *component*, *raw material*, *packaging* and so on.
2. Create the finished product and its **BOM**. Enter one component per line or separate them with commas, as `<product key>:<quantity>[ <unit>]`. For example: `PRD-1101:1` or `PRD-1300:0.4 KG`.
3. Add specifications, documents and, for process materials, recipes. *Create* on the product page fills in the product for you.
4. Release from the bottom up: components first, then the BOM, then the product.

The system checks that:

- every line of a BOM is valid and every component exists
- a BOM never contains itself, not even through a sub-assembly
- a BOM is only released when all its components are released or in phase-out
- a finished or semi-finished product is only released when it has a released BOM
- a product that is still used cannot be made obsolete

## BOM explosion and where-used

The product page shows:

- **BOM explosion**: every component on every level, with the quantity per assembly and the total quantity for one product. Cycles are marked red.
- **Where used**: every BOM, recipe and structure node that uses the product.

Choose a line to open the component or the BOM.

## Change requests

1. Open the product or the released object and choose *Raise Change Request*. The object is entered as affected.
2. Describe the change. Name the affected BOMs, specifications, recipes and documents, then choose *Submit*. A submitted change needs a reason.
3. The change managers are notified. They choose *Start Review*, then *Approve* or *Reject*.
4. Approval opens the affected released objects for revision. Each one gets the next revision, and the assignee is notified.
5. The engineer changes the objects and chooses *Mark as Implemented*. The objects are released again in the name of the change manager who decided.
6. *Close* finishes the change.

The **Affected Objects** panel shows the status and revision of each affected object. It also shows the assemblies the change ripples into and whether collaborations still refer to the change.

Only engineers can mark a change as implemented or close it. Cancelling an approved change needs a change manager.

## Collaborations

Collaborations are work items about a product:

- design reviews
- supplier inquiries
- quality issues
- compliance checks
- tasks

Give each one an assignee, participants and a due date. A collaboration can refer to a document or a change request.

The assignee is notified, and a new quality issue is also sent to the change managers. When the work is done, choose *Resolve* and describe the resolution. *Close* finishes it.

## Overdue

When the due date of a change request or a collaboration has passed, it is shown in red as *Overdue*, and its assignee is notified.

## Files and attachments

- **Files** in the navigation lists the files of your organization, uploads and downloads them, and shows how much space is used.
- Every object page has an **Attachments** card, for example for the drawing of a document or the certificate of a material.
- To upload, click the upload area or drag a file onto it. The area shows the file's name and size before you choose *Upload*. A file over the size limit is rejected before it is sent.
- Everyone can download files.
- Collaborators and engineers can upload files and delete their own. Change managers can also delete files of others.

## Who may do what

| Role | May |
|------|-----|
| Viewer | see everything |
| Collaborator | also raise change requests, work on collaborations and upload files |
| Product Engineer | also create and change products, structures, BOMs, specifications, recipes and documents, and implement changes |
| Change Manager | also release, revise, block and obsolete objects, and approve or reject change requests |
| Administrator | also manage users and roles |

Your administrator can also give you a custom role, for example *Supplier Quality*.
