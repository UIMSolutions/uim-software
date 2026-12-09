/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.equipment;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Equipment: an individual physical asset (machine, vehicle, instrument) that is maintained as a unit,
/// installed at a functional location and looked after by a main work center.
struct Equipment {
    enum entitySet = "equipment";
    enum collection = "eam_equipment";
    enum icon = "sap-icon://machine";

    mixin EntityKey;
    @Required @Column string equipmentNumber;
    @Required @Column string name;
    @LongText string description;
    @Column EquipmentCategory category = EquipmentCategory.machine;
    @Column @Ref("functional-locations") string functionalLocationId;
    @Ref("work-centers") string workCenterId;             /// main work center (default for orders)
    @Column Criticality criticality = Criticality.medium;
    string manufacturer;
    string modelNumber;
    string serialNumber;
    @DateValue string installationDate;
    @DateValue string warrantyEndDate;
    @Range(0, 1e12) double acquisitionValue = 0;
    @Code(3) string currency = "EUR";
    @Column EquipmentStatus status = EquipmentStatus.active;
    mixin AuditTrail;
}
