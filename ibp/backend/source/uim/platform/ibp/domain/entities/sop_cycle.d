/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.sop_cycle;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Monthly sales & operations planning cycle of a planning area. Closing the cycle is the executive
/// sign-off; it requires a passed consensus gate (see ConsensusGate).
struct SopCycle {
    enum entitySet = "sop-cycles";
    enum collection = "ibp_sop_cycles";
    enum icon = "sap-icon://synchronize";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("planning-areas") string planningAreaId;
    @Required @Column string cyclePeriod;          /// YYYY-MM
    @Column SopStep status = SopStep.productReview;
    @Column string owner;
    @Column @DateValue string executiveMeeting;
    @LongText string decisions;
    UserId signedOffBy;
    @DateTimeValue string signedOffAt;
    mixin AuditTrail;
}
