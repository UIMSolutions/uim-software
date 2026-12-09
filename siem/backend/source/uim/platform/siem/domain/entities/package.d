/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.siem.domain.entities.base;
    import uim.platform.siem.domain.entities.plant;
    import uim.platform.siem.domain.entities.storage_location;
    import uim.platform.siem.domain.entities.material;
    import uim.platform.siem.domain.entities.vendor;
    import uim.platform.siem.domain.entities.purchasing_info_record;
    import uim.platform.siem.domain.entities.purchase_requisition;
    import uim.platform.siem.domain.entities.purchase_order;
    import uim.platform.siem.domain.entities.goods_receipt;
    import uim.platform.siem.domain.entities.stock_item;
    import uim.platform.siem.domain.entities.user;
}

/// All business entities, in launchpad order (organization → master data → procurement → inventory).
alias BusinessEntities = AliasSeq!(Plant, StorageLocation, Material, Vendor, PurchasingInfoRecord,
    PurchaseRequisition, PurchaseOrder, GoodsReceipt, StockItem);
