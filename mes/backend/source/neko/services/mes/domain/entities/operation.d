/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.operation;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Operation of a production order (routing step / SFC step) at a work center. Operators start, hold and
/// complete it; production confirmations post its yield and scrap.
struct Operation {
    enum entitySet = "operations";
    enum collection = "mes_operations";
    enum icon = "sap-icon://process";

    mixin EntityKey;
    @Required @Column @Ref("production-orders") string productionOrderId;
    @Required @Column string operationNumber;            /// "0010", "0020", … (sequence)
    @Required @Column string name;
    @Required @Column @Ref("work-centers") string workCenterId;
    @Range(0, 1e12) double plannedQuantity = 0;
    @Column @Range(0, 1e12) double confirmedQuantity = 0; /// yield (system)
    @Range(0, 1e12) double scrapQuantity = 0;             /// scrap (system)
    string unit = "EA";
    @Range(0, 1e6) double setupMinutes = 0;
    @Range(0, 1e6) double runMinutesPerUnit = 0;
    @LongText string instructions;
    string holdReason;
    @System UserId startedBy;
    @System @DateTimeValue string startedAt;
    @System UserId completedBy;
    @System @DateTimeValue string completedAt;
    @Column OperationStatus status = OperationStatus.queued;
    mixin AuditTrail;
}
