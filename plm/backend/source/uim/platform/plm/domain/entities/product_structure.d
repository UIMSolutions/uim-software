/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.product_structure;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Node of the product structure (variant-independent breakdown of a product into assemblies, modules and parts).
struct ProductStructure {
    enum entitySet = "product-structures";
    enum collection = "plm_product_structures";
    enum icon = "sap-icon://org-chart";

    mixin EntityKey;
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("products") string productId;
    @Column NodeType nodeType = NodeType.assembly;
    @Column @Ref("product-structures") string parentNodeId;
    @Ref("products") string componentProductId;          /// product that realizes the node (optional)
    long position = 10;
    @Range(0, 1_000_000_000) double quantity = 1;
    bool mandatory = true;
    @System long level;                                   /// depth below the root node (system)
    mixin ReleaseInfo;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    mixin AuditTrail;
}
