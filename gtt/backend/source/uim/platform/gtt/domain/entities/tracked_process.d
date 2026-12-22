/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.tracked_process;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// End-to-end business process over several documents. Its progress follows from the milestones of the tracking
/// model, or from the finished documents if the model defines none.
struct TrackedProcess {
    enum entitySet = "tracked-processes";
    enum collection = "gtt_tracked_processes";
    enum icon = "sap-icon://process";

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Column ProcessType processType = ProcessType.endToEnd;
    @Required @Column @Ref("tracking-models") string trackingModelId;
    string shipmentIds;                                   /// comma-separated keys
    string deliveryIds;
    string purchaseOrderIds;
    string salesOrderIds;
    @System @Column string currentMilestone;
    @System string reachedMilestones;                     /// comma-separated (system)
    @System @Column long completionPercent;
    @DateTimeValue string startDate;
    @DateTimeValue string endDate;
    @Column ProcessStatus status = ProcessStatus.initiated;
    @System @DateTimeValue string lastEventAt;
    mixin AuditTrail;
}
