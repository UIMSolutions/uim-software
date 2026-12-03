/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.resource;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Warehouse resource (worker or equipment) that executes the tasks of a queue.
struct Resource {
    enum entitySet = "resources";
    enum collection = "ewm_resources";
    enum icon = "sap-icon://machine";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Column ResourceType resourceType = ResourceType.worker;
    @Column string queue;
    string qualification;
    string assignedUser;
    @Column ResourceStatus status = ResourceStatus.available;
    mixin AuditTrail;
}
