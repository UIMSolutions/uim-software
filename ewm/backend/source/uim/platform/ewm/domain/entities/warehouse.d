/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.warehouse;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Warehouse number: the organizational unit all bins, stock, deliveries and tasks belong to.
/// Blocking or closing the warehouse freezes its objects.
struct Warehouse {
    enum entitySet = "warehouses";
    enum collection = "ewm_warehouses";
    enum icon = "sap-icon://factory";

    mixin EntityKey;
    @Required @Column string warehouseNumber;     /// 4 characters, A-Z / 0-9 (e.g. 1710)
    @Required @Column string name;
    @Column string plant;
    string street;
    @Column string city;
    @Code(2) string country;
    string timeZone = "UTC";
    @Column string manager;
    @LongText string description;
    @Column WarehouseStatus status = WarehouseStatus.planned;
    mixin AuditTrail;
}
