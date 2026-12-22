/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.equipment;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Piece of equipment (technical object) installed at a functional location. Its criticality and risk score come
/// from the approved risk & criticality assessment, its condition from the indicators, its risk exposure from the
/// open failure modes - all maintained by the system.
struct Equipment {
    enum entitySet = "equipment";
    enum collection = "asp_equipment";
    enum icon = "sap-icon://machine";

    mixin EntityKey;
    @Column string equipmentNumber;                       /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column @Ref("models") string modelId;
    @Required @Column @Ref("locations") string locationId;
    @Column string serialNumber;                          /// unique per tenant when given
    string manufacturer;                                  /// defaults to the manufacturer of the model
    string operatorName;
    @DateValue string installationDate;
    @DateValue string commissioningDate;
    @DateValue string warrantyEndDate;
    @Column MaintenanceStrategy maintenanceStrategy = MaintenanceStrategy.timeBased;
    @Range(0, 36_500) long maintenanceIntervalDays;
    @DateValue string lastMaintenanceDate;
    @DateValue string nextMaintenanceDate;                /// derived from the last maintenance and the interval when empty
    @System bool maintenanceOverdue;                      /// next maintenance date passed (system)
    string firmwareVersion;
    @System @Column Criticality criticality;              /// from the approved risk & criticality assessment (system)
    @System long riskScore;                               /// likelihood × consequence of that assessment, 0..25 (system)
    @System long highestRpn;                              /// highest risk priority number of the open failure modes (system)
    @System long openFailureModes;                        /// failure modes not yet mitigated, accepted or closed (system)
    @System @Column IndicatorStatus conditionStatus;      /// worst state of the indicators (system)
    @Column EquipmentStatus status = EquipmentStatus.planned;
    mixin AuditTrail;
}
