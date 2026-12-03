/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.handling_unit;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Handling unit (pallet, carton, container) identified by its SSCC; packed for an outbound delivery
/// or received with an inbound delivery. Goods issue ships the handling units of the delivery.
struct HandlingUnit {
    enum entitySet = "handling-units";
    enum collection = "ewm_handling_units";
    enum icon = "sap-icon://tag";

    mixin EntityKey;
    @Required @Column string huNumber;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Column @Ref("storage-bins") string storageBinId;
    @Column string packagingMaterial;
    @Ref("inbound-deliveries") string inboundDeliveryId;
    @Column @Ref("outbound-deliveries") string outboundDeliveryId;
    @Range(0, 1e5) double grossWeightKg = 0;
    @Range(0, 1e5) double maxWeightKg = 0;
    @Column HandlingUnitStatus status = HandlingUnitStatus.created;
    mixin AuditTrail;
}
