# User Guide – Materials Management

<!-- markdownlint-disable MD013 MD060 -->

This guide is for buyers, warehouse clerks, purchasing managers and viewers working with the Fiori app (`/`) or the web UI (`/ui/`). The in-app help (question mark in the header) contains the same topics in English and German.

## Signing in and the header

1. Open the application and sign in with your user name and password. You can choose the language on the sign-in page.
2. The header (shell bar) offers:
   - **Search**: type a number, name or description (at least two characters). Suggestions appear while you type; *Enter* opens the result page with hits grouped by object type. *Show all* opens the filtered list.
   - **Notifications** (bell): exceptions that need attention, most severe first – overdue deliveries, materials below the reorder point, documents to release or order, stock in quality inspection or blocked, expired info records. Each entry opens the matching list. The counter refreshes every minute.
   - **Help** (question mark): opens the help topic of the current page.
   - **User menu** (your initials):
     - **Language EN / DE**: switches immediately; the application reloads and the choice is stored in your profile.
     - **My Profile**: change display name, e-mail and preferred language; roles and authorizations are shown.
     - **Settings**: language and theme (SAP Quartz Light / Dark, High Contrast) of this browser.
     - **Change Password**, **Users and Roles** (administrators only), **Help**, **Sign Out**.

With SAP BTP sign-in (XSUAA) your personal data and password are managed by your organization's identity provider; the profile is read-only.

## Home page

- **Needs attention** strips with a *Show* link to the list.
- KPI tiles: on-time delivery, open purchase orders and their value, goods receipts and returns today, stock value.
- **Deliveries due**: released orders by delivery date with the received percentage; overdue ones are red.
- **Materials below reorder point**: unrestricted stock compared with the reorder point and the quantity on order.
- Tile groups *Master Data*, *Procurement* and *Inventory* open the list reports.

## Typical flow

| Step | Who | Where | Action |
|------|-----|-------|--------|
| 1 | Buyer | Purchase Requisitions → *Create* | Material, plant, storage location, quantity, required date, optionally desired vendor |
| 2 | Purchasing Manager | Requisition object page | *Release* |
| 3 | Buyer | Requisition object page | *Create Purchase Order* – vendor, price, currency and delivery date are proposed from the info record; the new order opens |
| 4 | Purchasing Manager | Order object page | *Release* (the order is transmitted to the vendor) |
| 5 | Warehouse Clerk | Order object page | *Post Goods Receipt* – opens a new goods receipt with the open quantity; choose storage location and stock type, *Save* |
| 6 | everyone | Material object page | *Stock Overview* shows the stock per storage location and the quantity still on order |
| 7 | Purchasing Manager | Order object page | *Close* once the order is complete |

Corrections:

- **Return to vendor**: create a goods receipt with movement type *Return to Vendor*.
- **Reverse** a goods receipt (purchasing manager, with reason) as long as the stock is still there.
- **Cancel** an order before the first receipt; its requisition is released again.

## Lists and object pages

- Lists: search field, status filter, sorting by column, CSV export. Deep links such as `#/purchase-orders?status=created` can be bookmarked.
- Object pages: *Edit* / *Save* / *Cancel*; errors are shown at the field and in the message button of the footer. Quick actions appear only when the status and your authorization allow them; the backend checks the same rules.
- Related objects (e.g. the orders and receipts of a material) are listed at the bottom.

## Roles

| Role | May |
|------|-----|
| Viewer | display everything |
| Warehouse Clerk | maintain master data and stock, post goods receipts and returns |
| Buyer | maintain vendors and info records, create requisitions and purchase orders |
| Purchasing Manager | additionally release requisitions and orders, close orders, reverse goods receipts, block and archive vendors |
| Administrator | additionally manage users and roles |
