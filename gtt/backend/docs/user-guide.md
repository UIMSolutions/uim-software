# User Guide – Global Track and Trace

<!-- markdownlint-disable MD013 MD060 -->

For everyone who tracks shipments and orders. It covers the web UI (`/ui/`) and the Fiori app (`/`). The question mark in the header opens the same topics in the application, in English and German.

## Sign in

Enter your tenant, user name and password. Leave the tenant empty if you belong to the provider organization. After five failed attempts the account is locked for 15 minutes; your administrator can unlock it earlier.

## The header

- **Search** finds documents, events, locations and processes by number, name, carrier or place. *Enter* opens the full result.
- **Bell**: your messages, for example exceptions, overdue documents and arrivals. *Needs Attention* lists everything that is open.
- **Question mark**: help for the current page.
- **Your initials**: language (EN / DE), profile, settings, change password and sign out; for administrators also users, roles and tenants.

## Sidebars (web UI)

- **Left**: the navigation. Collapse it to icons with the button at the bottom or in the header, or with the `[` key.
- **Right**: help for the current page. Open and close it with the question mark, or with the `]` or `?` key.

Your browser remembers both. The `/` key jumps to the search.

## Home page

At the top you see what needs attention; *Show* opens the matching list. Below are the key figures, the next arrivals and the punctuality of your carriers.

## Follow a shipment

1. Create the locations and, if you like, a tracking model.
2. Create the shipment with carrier, origin, destination and planned times. Create its deliveries and connect them with the shipment and the order.
3. Events now arrive from the carrier. To enter one yourself, open the shipment and choose *Report Event*.
4. The timeline shows what has happened and which expected events are still missing.

| Event | What it does |
|-------|--------------|
| Departure | The shipment is in transit, and so are its deliveries |
| Location update | Changes the last location |
| Arrival at the destination | The shipment is delivered |
| Goods receipt | The delivery is received |
| Proof of delivery | The delivery is confirmed |
| Exception | Marks the object and notifies the tracking specialists |
| Status change | Sets the status you enter as milestone, for example `delayed` |

An arrival at another place only changes the last location. If events arrive in the wrong order, the latest one decides.

## Files and attachments

- **Files** in the navigation lists, uploads and downloads the files of your organization and shows how much space is used.
- Every object page has an **Attachments** card, for example for the proof of delivery of a shipment.
- Everyone can download files. Event Reporters and Tracking Specialists can upload files and delete their own; Control Tower Managers can also delete files of others.

## Events without an object

If nobody has created the shipment yet, its events are kept as *Not Matched*. They are matched when a shipment with that number is created. If the number was wrong, delete the event and report it again.

## Orders and processes

An order is shipped with its first delivery and fulfilled when all its deliveries have arrived.

A tracked process groups documents, such as an order with its delivery and shipment. The progress bar shows how many milestones of the tracking model have been reached. At 100 % the process is completed.

## Overdue

When the planned date has passed and the goods have not arrived, the document is marked red as *Overdue*. A shipment in transit also becomes *Delayed*.

## Who may do what

| Role | May |
|------|-----|
| Viewer | see everything |
| Event Reporter | also report events and upload files |
| Tracking Specialist | also create and change documents, processes and locations |
| Model Designer | also design tracking models |
| Control Tower Manager | also activate models and cancel documents |
| Administrator | also manage users and roles |

Buttons you may not use are not shown. Finished and cancelled documents can no longer be changed.
