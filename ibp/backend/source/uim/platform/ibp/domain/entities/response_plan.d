/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.response_plan;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Order-based response plan: confirms a customer order against constrained supply
/// (SAP IBP for response and supply).
struct ResponsePlan {
    enum entitySet = "response-plans";
    enum collection = "ibp_response_plans";
    enum icon = "sap-icon://sales-order";

    mixin EntityKey;
    @Required @Column string orderNumber;
    @Column string customer;
    @Required @Ref("planning-areas") string planningAreaId;
    @Ref("supply-plans") string supplyPlanId;
    @Required @Column string productId;
    @Range(0, 1e12) double requestedQuantity = 0;
    @Column @Range(0, 1e12) double confirmedQuantity = 0;
    string unit = "EA";
    @Column @DateValue string requestedDate;
    @DateValue string confirmedDate;
    @Column Priority priority = Priority.medium;
    @Column ResponseStatus status = ResponseStatus.open;
    UserId confirmedBy;
    @LongText string notes;
    mixin AuditTrail;
}
