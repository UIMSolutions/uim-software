/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.batch;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Batch of a material: produced by a production order or received from a supplier. Produced batches start
/// in quality hold; only released batches can be consumed. `quantity` is the remaining quantity.
struct Batch {
    enum entitySet = "batches";
    enum collection = "mes_batches";
    enum icon = "sap-icon://tag";

    mixin EntityKey;
    @Required @Column string batchNumber;
    @Required @Column @Ref("materials") string materialId;
    @Column @Ref("production-orders") string productionOrderId;   /// producing order (empty for purchased batches)
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @Column @DateValue string manufactureDate;
    @DateValue string expiryDate;
    string supplier;
    string supplierBatch;
    string blockReason;
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
    @Column BatchStatus status = BatchStatus.qualityHold;
    mixin AuditTrail;
}
