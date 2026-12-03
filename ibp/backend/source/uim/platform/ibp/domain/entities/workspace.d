/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.workspace;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Collaboration workspace: a planning topic discussed with internal teams, suppliers or customers,
/// closed with a documented decision.
struct Workspace {
    enum entitySet = "workspaces";
    enum collection = "ibp_workspaces";
    enum icon = "sap-icon://collaborate";

    mixin EntityKey;
    @Required @Column string title;
    @Required @Ref("planning-areas") string planningAreaId;
    @Column @Ref("sop-cycles") string sopCycleId;
    @Column PartnerType partnerType = PartnerType.internal;
    @Column string partner;
    string participants;
    @LongText string topic;
    @LongText string decision;
    @Column @DateValue string dueDate;
    @Column WorkspaceStatus status = WorkspaceStatus.open;
    @DateTimeValue string resolvedAt;
    mixin AuditTrail;
}
