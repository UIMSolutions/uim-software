/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.warehouse_task;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Warehouse task: an executable stock movement from a source to a destination bin.
/// Confirming the task posts the movement to the quants.
struct WarehouseTask {
    enum entitySet = "warehouse-tasks";
    enum collection = "ewm_warehouse_tasks";
    enum icon = "sap-icon://task";

    mixin EntityKey;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Column ProcessType processType = ProcessType.putaway;
    @Required @Column @Ref("products") string productId;
    string batch;
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @Column @Ref("storage-bins") string sourceBinId;
    @Column @Ref("storage-bins") string destinationBinId;
    @Ref("handling-units") string handlingUnitId;
    @Ref("inbound-deliveries") string inboundDeliveryId;
    @Ref("outbound-deliveries") string outboundDeliveryId;
    @Ref("resources") string resourceId;
    string queue;
    Priority priority = Priority.medium;
    @Column TaskStatus status = TaskStatus.open;
    @Range(0, 1e12) double confirmedQuantity = 0;
    UserId confirmedBy;
    @DateTimeValue string confirmedAt;
    mixin AuditTrail;
}
