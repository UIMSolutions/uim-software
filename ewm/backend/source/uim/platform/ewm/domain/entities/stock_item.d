/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.entities.stock_item;

import uim.platform.ewm.domain.entities.base;
import uim.platform.ewm.domain.enumerations;
import uim.platform.ewm.domain.types;

@safe:

/// Quant: quantity of a product (and batch) in a storage bin with its stock type.
/// Confirmed warehouse tasks and posted physical inventory documents update the quants.
struct StockItem {
    enum entitySet = "stock-items";
    enum collection = "ewm_stock_items";
    enum icon = "sap-icon://inventory";

    mixin EntityKey;
    @Required @Column @Ref("warehouses") string warehouseId;
    @Required @Column @Ref("storage-bins") string storageBinId;
    @Required @Column @Ref("products") string productId;
    @Column string batch;
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @Column StockStatus status = StockStatus.unrestricted;
    @Ref("handling-units") string handlingUnitId;
    @DateValue string goodsReceiptDate;
    @Column @DateValue string bestBeforeDate;
    mixin AuditTrail;
}
