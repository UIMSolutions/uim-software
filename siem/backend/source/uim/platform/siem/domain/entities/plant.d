/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.plant;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Plant: organizational unit in which materials are procured, received and stored.
struct Plant {
    enum entitySet = "plants";
    enum collection = "siem_plants";
    enum icon = "sap-icon://factory";

    mixin EntityKey;
    @Required @Column string plantCode;
    @Required @Column string name;
    @Column string companyCode;
    @Column @Code(2) string country;
    string city;
    string purchasingOrg;        /// default purchasing organization of the plant
    @LongText string description;
    @Column PlantStatus status = PlantStatus.active;
    mixin AuditTrail;
}
