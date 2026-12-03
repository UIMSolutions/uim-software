/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.equipment;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// A physical asset instance (ISO 14224 equipment unit).
struct Equipment {
    enum collection = "equipment";
    enum idPrefix = "eq";

    EquipmentId id;
    TenantId tenantId;
    ModelId modelId;
    LocationId locationId;
    string serialNumber;
    string name;
    string description;
    EquipmentStatus status = EquipmentStatus.active;
    string manufacturer;
    string operatorId;
    string installationDate;
    string commissioningDate;
    string warrantyEndDate;
    Criticality criticality = Criticality.medium;
    string maintenanceStrategy;
    string lastMaintenanceDate;
    string nextMaintenanceDate;
    string firmwareVersion;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
