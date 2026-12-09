/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.production_order;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Production order: what to produce, how much and by when. Released by a supervisor, executed through its
/// operations, completed when the completion gate is passed (the output batch is created) and finally closed.
/// Confirmed and scrap quantities are rolled up by the system from the production confirmations.
struct ProductionOrder {
    enum entitySet = "production-orders";
    enum collection = "mes_production_orders";
    enum icon = "sap-icon://documents";

    mixin EntityKey;
    @Required @Column string orderNumber;
    @Required @Column @Ref("materials") string materialId;
    @Column @Ref("work-centers") string workCenterId;    /// lead work center (default of generated operations)
    string plant;
    @Column @Range(0, 1e12) double plannedQuantity = 0;
    string unit = "EA";
    @DateValue string plannedStart;
    @Column @DateValue string plannedEnd;
    string salesOrder;
    @Column Priority priority = Priority.medium;
    @Range(0, 1e12) double confirmedQuantity = 0;        /// yield of the last operation (system)
    @Range(0, 1e12) double scrapQuantity = 0;            /// scrap of all operations (system)
    string holdReason;
    @System @DateTimeValue string actualStart;
    @System @DateTimeValue string actualEnd;
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
    @System @Ref("batches") string outputBatchId;                /// batch created at completion (system)
    @LongText string notes;
    @Column OrderStatus status = OrderStatus.created;
    mixin AuditTrail;
}
