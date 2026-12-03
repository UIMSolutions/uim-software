/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.entities.location;

import uim.software.asset_performance.domain.types;
import uim.software.asset_performance.domain.enumerations;

@safe:

/// Functional or spatial location in the plant hierarchy.
struct Location {
    enum collection = "locations";
    enum idPrefix = "loc";

    LocationId id;
    TenantId tenantId;
    string name;
    string description;
    LocationType locationType = LocationType.functional;
    LocationStatus status = LocationStatus.active;
    string parentLocationId;
    string latitude;
    string longitude;
    string address;
    string building;
    string floor;
    string room;
    string createdBy;
    string modifiedBy;
    string createdAt;
    string modifiedAt;
}
