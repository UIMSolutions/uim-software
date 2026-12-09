/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.nonconformance;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Nonconformance (quality notification): a defect found in production, its disposition by the material
/// review board and its root cause. Open major / critical nonconformances block the completion of the order.
struct Nonconformance {
    enum entitySet = "nonconformances";
    enum collection = "mes_nonconformances";
    enum icon = "sap-icon://quality-issue";

    mixin EntityKey;
    @Required @Column string title;
    @Column @Ref("production-orders") string productionOrderId;
    @Ref("operations") string operationId;
    @Column @Ref("work-centers") string workCenterId;
    @Ref("materials") string materialId;                           /// from the order (system)
    @Ref("batches") string batchId;
    @Ref("quality-inspections") string inspectionId;
    @Column Severity severity = Severity.minor;
    string defectCode;
    @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @LongText string description;
    @Column Disposition disposition = Disposition.none;
    @LongText string rootCause;
    string assignedTo;
    @System UserId dispositionBy;
    @System @DateTimeValue string dispositionAt;
    @System UserId closedBy;
    @System @DateTimeValue string closedAt;
    @Column NonconformanceStatus status = NonconformanceStatus.open;
    mixin AuditTrail;
}
