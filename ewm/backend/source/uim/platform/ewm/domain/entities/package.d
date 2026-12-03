/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.ewm.domain.entities.base;
    import uim.platform.ewm.domain.entities.warehouse;
    import uim.platform.ewm.domain.entities.storage_bin;
    import uim.platform.ewm.domain.entities.product;
    import uim.platform.ewm.domain.entities.stock_item;
    import uim.platform.ewm.domain.entities.handling_unit;
    import uim.platform.ewm.domain.entities.inbound_delivery;
    import uim.platform.ewm.domain.entities.outbound_delivery;
    import uim.platform.ewm.domain.entities.warehouse_task;
    import uim.platform.ewm.domain.entities.resource;
    import uim.platform.ewm.domain.entities.physical_inventory;
    import uim.platform.ewm.domain.entities.user;
}

/// All business entities, in launchpad order (structure → stock → inbound → outbound → execution → inventory).
alias BusinessEntities = AliasSeq!(Warehouse, StorageBin, Product, StockItem, HandlingUnit,
    InboundDelivery, OutboundDelivery, WarehouseTask, Resource, PhysicalInventory);
