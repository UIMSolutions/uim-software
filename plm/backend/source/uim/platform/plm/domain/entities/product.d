/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.product;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Product master: the finished good, assembly, component or material whose lifecycle is managed. Everything else
/// (structures, BOMs, specifications, recipes, documents, changes) belongs to a product.
struct Product {
    enum entitySet = "products";
    enum collection = "plm_products";
    enum icon = "sap-icon://product";

    mixin EntityKey;
    @Column string productNumber;                         /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Column ProductType productType = ProductType.finishedGood;
    @Column string category;
    @Required string baseUnit = "PC";
    @Column string revision = "A";
    string brand;
    string gtin;                                          /// global trade item number (EAN / UPC)
    double netWeight = 0;
    string weightUnit = "KG";
    @DateValue string validFrom;
    @DateValue string validTo;
    string productManager;                                /// username
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
    @System @Column long openChanges;                     /// open change requests (system)
    @Column ProductStatus status = ProductStatus.inDesign;
    mixin AuditTrail;
}
