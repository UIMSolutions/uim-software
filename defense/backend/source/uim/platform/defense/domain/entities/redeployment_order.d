/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.domain.entities.redeployment_order;

import uim.platform.defense.domain.entities.base;
import uim.platform.defense.domain.enumerations;
import uim.platform.defense.domain.types;

@safe:

/// Relocation / redeployment of a contingent.
struct RedeploymentOrder {
    enum entitySet = "redeployment-orders";
    enum collection = "defense_redeployment_orders";
    enum icon = "sap-icon://shipping-status";

    mixin EntityKey;
    @Required @Column @Ref("contingents") string contingentId;
    @Column @Ref("missions") string missionPlanId;
    @Required string originLocationId;
    @Required @Column string destinationLocationId;
    @Column TransportMode transportType = TransportMode.road;
    @Column Priority priority = Priority.medium;
    string executionWindow;
    @Column RedeploymentStatus status = RedeploymentStatus.requested;
    @LongText string reason;
    UserId approvedBy;
    mixin AuditTrail;
}
