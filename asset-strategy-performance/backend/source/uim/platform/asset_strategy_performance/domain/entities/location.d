/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.entities.location;

import uim.platform.asset_strategy_performance.domain.entities.base;
import uim.platform.asset_strategy_performance.domain.enumerations;
import uim.platform.asset_strategy_performance.domain.types;

@safe:

/// Functional location: the place in the technical structure (site → area → unit → system) where equipment is
/// installed. Locations form a hierarchy; criticality and condition of their equipment roll up.
struct Location {
    enum entitySet = "locations";
    enum collection = "asp_locations";
    enum icon = "sap-icon://factory";

    mixin EntityKey;
    @Column string locationNumber;                        /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column LocationType locationType = LocationType.functional;
    @Column @Ref("locations") string parentLocationId;
    string plant;
    string address;
    string building;
    string floor;
    string room;
    @Range(-90, 90) double latitude = 0;
    @Range(-180, 180) double longitude = 0;
    @System long level;                                   /// depth below the root location (system)
    @System @Column long equipmentCount;                  /// equipment installed directly here (system)
    @Column LocationStatus status = LocationStatus.active;
    mixin AuditTrail;
}
