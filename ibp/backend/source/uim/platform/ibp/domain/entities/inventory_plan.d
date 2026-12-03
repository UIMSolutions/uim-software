/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.entities.inventory_plan;

import uim.platform.ibp.domain.entities.base;
import uim.platform.ibp.domain.enumerations;
import uim.platform.ibp.domain.types;

@safe:

/// Inventory targets of a product at a location: safety stock, reorder point, target stock and the
/// projected stock at the end of the planning horizon.
struct InventoryPlan {
    enum entitySet = "inventory-plans";
    enum collection = "ibp_inventory_plans";
    enum icon = "sap-icon://inventory";

    mixin EntityKey;
    @Required @Column string name;
    @Required @Ref("planning-areas") string planningAreaId;
    @Required @Column string productId;
    @Required @Column string location;
    @Column @Range(0, 1e12) double safetyStock = 0;
    @Range(0, 1e12) double reorderPoint = 0;
    @Range(0, 1e12) double targetStock = 0;
    @Column @Range(-1e12, 1e12) double projectedStock = 0;
    @Range(0, 100) double serviceLevel = 95;       /// target cycle service level in percent
    string unit = "EA";
    @Column PlanStatus status = PlanStatus.draft;
    string planner;
    UserId approvedBy;
    @DateTimeValue string approvedAt;
    mixin AuditTrail;
}
