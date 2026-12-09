/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.production_confirmation;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Production confirmation: yield, scrap and activity time reported for an operation. A posted confirmation
/// is immutable; a supervisor can reverse it. Order and work center are derived from the operation.
struct ProductionConfirmation {
    enum entitySet = "production-confirmations";
    enum collection = "mes_confirmations";
    enum icon = "sap-icon://accept";

    mixin EntityKey;
    @Required @Column @Ref("operations") string operationId;
    @Column @Ref("production-orders") string productionOrderId;   /// from the operation (system)
    @Column @Ref("work-centers") string workCenterId;             /// from the operation (system)
    @Column @Range(0, 1e12) double yieldQuantity = 0;
    @Column @Range(0, 1e12) double scrapQuantity = 0;
    string unit = "EA";
    string scrapReason;
    @Range(0, 1e6) double laborMinutes = 0;
    @Range(0, 1e6) double machineMinutes = 0;
    bool finalConfirmation;                                         /// completes the operation
    @System UserId postedBy;
    @System @DateTimeValue string postedAt;
    string reversalReason;
    @Column ConfirmationStatus status = ConfirmationStatus.posted;
    mixin AuditTrail;
}
