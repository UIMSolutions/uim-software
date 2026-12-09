/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.material_consumption;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Goods issue of a component batch to a production order. Together with the output batch of the order it
/// forms the batch genealogy (where-used / where-from). Posting reduces the batch quantity; a supervisor can
/// reverse it.
struct MaterialConsumption {
    enum entitySet = "material-consumptions";
    enum collection = "mes_consumptions";
    enum icon = "sap-icon://move";

    mixin EntityKey;
    @Required @Column @Ref("production-orders") string productionOrderId;
    @Ref("operations") string operationId;
    @Required @Column @Ref("batches") string batchId;
    @Column @Ref("materials") string materialId;                  /// from the batch (system)
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @System UserId postedBy;
    @System @DateTimeValue string postedAt;
    string reversalReason;
    @Column ConsumptionStatus status = ConsumptionStatus.posted;
    mixin AuditTrail;
}
