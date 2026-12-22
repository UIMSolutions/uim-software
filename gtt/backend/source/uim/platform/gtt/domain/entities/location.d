/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities.location;

import uim.platform.gtt.domain.entities.base;
import uim.platform.gtt.domain.enumerations;
import uim.platform.gtt.domain.types;

@safe:

/// Place in the logistics network: plant, warehouse, port, customer site.
struct Location {
    enum entitySet = "locations";
    enum collection = "gtt_locations";
    enum icon = "sap-icon://map";

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Column LocationType locationType = LocationType.warehouse;
    string address;
    string postalCode;
    @Column string city;
    @Required @Column string country;
    string latitude;                                      /// decimal degrees, -90..90
    string longitude;                                     /// decimal degrees, -180..180
    string timezone;                                      /// e.g. Europe/Berlin
    @Column string sourceSystem;
    mixin AuditTrail;
}
