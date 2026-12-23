# User Guide – Asset Strategy and Performance Management

<!-- markdownlint-disable MD013 MD060 -->

This guide is for maintenance technicians, reliability engineers, asset managers and everyone else who works with asset data. It covers the web UI (`/ui/`) and the Fiori app (`/`). The question mark in the header opens the same topics inside the application, in English and German.

## Sign in

Enter your tenant, user name and password. Leave the tenant empty if you belong to the provider organization.

After five failed attempts the account is locked for 15 minutes. Your administrator can unlock it earlier.

## The header

- **Search** finds equipment (also by serial number), locations, models, functions, failure modes, assessments, instructions and indicators by number, name or any text field. *Enter* opens the full result.
- **Bell**: your messages, for example:
  - critical and warning readings
  - new high-risk failure modes and assignments
  - assessments to approve, approved or rejected
  - released instructions and published models
  - decommissioned equipment
  - overdue maintenance, mitigations and reviews

  *Needs Attention* lists everything that is open, most severe first.
- **Question mark**: help for the current page.
- **Your initials**: language (EN / DE), profile, settings, change password and sign out. Administrators also find users, roles and tenants here.

## Sidebars (web UI)

- **Left**: the navigation, grouped into asset register, asset strategy and condition monitoring. Collapse it to icons with the button at the bottom or in the header, or with the `[` key.
- **Right**: help for the current page. Open and close it with the question mark, or with the `]` or `?` key. `Esc` closes it.

Your browser remembers both. The `/` key jumps to the search.

## Home page

The top of the page shows what needs attention:

- critical indicators and equipment in critical condition
- new critical failure modes
- overdue maintenance, mitigations and assessment reviews
- indicators in warning
- assessments waiting for approval, instructions waiting for release, equipment not assessed yet

*Show* opens the matching list.

Below that are:

- the key figures: equipment, availability, critical equipment, open failure modes, average RPN, critical indicators and the share of assessed equipment
- the **risk matrix**: likelihood × consequence of the approved assessments of the equipment in service. A cell with one piece of equipment opens it; other cells open the equipment list of that criticality.
- the **pending decisions**, oldest first
- the **equipment at risk**: highest criticality, then the highest open RPN, then the condition
- the equipment by criticality, by condition and by maintenance strategy

## Lifecycles

| Object | Statuses |
|--------|----------|
| Functional location | Under Construction → Active ↔ Inactive → Decommissioned |
| Model | Draft ↔ Published → Obsolete |
| Equipment | Planned → Active ↔ In Maintenance / Standby → Decommissioned |
| Failure mode | Identified → Analyzed → Mitigation Planned → Mitigated → Closed (or Risk Accepted) |
| Assessment | Draft → In Progress → Completed → Approved / Rejected → Archived |
| Instruction | Draft → In Review → Released → Obsolete |

The object page shows the actions allowed in the current status, for example *Put into Service*, *Plan Mitigation*, *Approve* or *Release*. Buttons you may not use are not shown.

- **Decisions** need an asset manager: decommissioning, publishing or making a model obsolete, accepting a risk, approving or rejecting an assessment, releasing and revising an instruction.
- **Released instructions and approved assessments are locked.** Only their status can change. Revise an instruction to change it; for a new rating, create a new assessment.
- **Decommissioned, obsolete, closed and archived** objects can no longer be changed.

## Build the asset register

1. Create the **functional locations** from the top down: the site, then its areas and systems. Choose the parent location; the level is calculated, and a location can never lie below itself.
2. Create the **models** of your manufacturers with design life and the indicator types they support, and publish them.
3. Create the **equipment** at its location, with model, serial number, dates, maintenance strategy and interval. The manufacturer comes from the model. Put it into service with *Put into Service*.

The system checks that:

- serial numbers are unique, and equipment numbers too
- the installation date is not after the commissioning date, and the next maintenance is not before the last one
- new equipment does not use an obsolete model or a decommissioned location
- a location is only decommissioned when no equipment in service is installed there

The location page lists the **installed equipment** of the location and of everything below it.

## Maintenance

Enter the last maintenance date and the interval in days. The next maintenance date is calculated if you leave it empty. When it has passed, the equipment is shown as overdue and the reliability engineers are notified. During work, set the equipment to *In Maintenance* and back with *Back in Service*; *Standby* marks a redundant unit.

## Risk & criticality

1. On the equipment page choose *Assess Risk*. Rate the **likelihood** (1–5) and the **impacts** on safety, environment, production and cost (1–5).
2. The consequence is the worst impact. The **score** is likelihood × consequence and gives the risk level: critical from 15, high from 10, medium from 5.
3. The **criticality** is *high* from a score of 12 or a catastrophic safety or environmental impact, *medium* from 6, otherwise *low*.
4. Write the findings and recommendations, set the next review date and choose *Complete*. The asset managers are notified.
5. The asset manager chooses *Approve* or *Reject*. Approval moves the criticality and the score onto the equipment and archives the previous approved assessment.

When the review date of an approved assessment has passed, it is shown as overdue.

## FMEA

- **Functions** describe what the equipment must do (performance standard) and what counts as a functional failure.
- **Failure modes** describe a cause, its effect and how it is detected. Rate **severity**, **occurrence** and **detection** from 1 to 10 (10 = cannot be detected).
- The **risk priority number** S × O × D and the risk level are calculated: critical from 300 or severity 9+, high from 150 or severity 8, medium from 60.
- On the equipment page choose *Report Failure Mode*. The equipment is filled in for you.
- *Plan Mitigation* needs a description of the mitigation; set an assignee and a due date. Mitigations past their due date are overdue.
- *Accept Risk* is a decision of the asset manager. Reliability engineers close failure modes.

The equipment page shows the **risk profile**: failure modes by RPN, indicators, assessments and the instructions that apply.

## Maintenance instructions

Create an instruction for a piece of equipment or for a whole model, optionally against a failure mode. Enter one step per line, the safety notes, tools, estimated hours, interval and priority. *Submit for Review* hands it to the asset manager, who releases it. A released instruction needs at least one step. *Revise* opens it again and moves the revision on: A → B.

## Condition monitoring

An indicator holds the latest reading of the equipment, for example temperature, vibration or pressure, with a warning and a critical threshold. The direction says whether high values (*above*) or low values (*below*) are bad.

Enter a new value as *Current Value*; the time is stamped and the previous reading kept. The status turns normal, warning or critical. Warning and critical readings notify the field team and count as breaches. The worst indicator gives the condition of the equipment.

## Files and attachments

- **Files** in the navigation lists the files of your organization, uploads and downloads them, and shows how much space is used.
- Every object page has an **Attachments** card, for example for the photo of a damage, an inspection report, a P&ID or a data sheet.
- To upload, click the upload area or drag a file onto it. The area shows the file's name and size before you choose *Upload*. A file over the size limit is rejected before it is sent.
- Everyone can download files. Photos (PNG, JPEG, GIF, WebP) and text files also have a **preview** (eye icon) that opens in a new tab; other files are downloaded.
- Technicians and engineers can upload files, change the description of their own files (*Edit description* below the file name) and delete them. Asset managers can do this for files of others too.

## Who may do what

| Role | May |
|------|-----|
| Viewer | see everything |
| Maintenance Technician | also record readings, report and analyse failure modes, plan mitigations, perform assessments and upload files |
| Reliability Engineer | also create and change locations, models, equipment, functions and instructions, and close failure modes |
| Asset Manager | also approve and reject assessments, accept risks, release and revise instructions, publish models and decommission |
| Administrator | also manage users and roles |

Your administrator can also give you a custom role, for example *Shift Lead*.
