/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.plm.domain.entities.base;
    import uim.platform.plm.domain.entities.product;
    import uim.platform.plm.domain.entities.product_structure;
    import uim.platform.plm.domain.entities.bill_of_material;
    import uim.platform.plm.domain.entities.specification;
    import uim.platform.plm.domain.entities.recipe;
    import uim.platform.plm.domain.entities.document;
    import uim.platform.plm.domain.entities.change_request;
    import uim.platform.plm.domain.entities.collaboration;
    import uim.platform.plm.domain.entities.user;
    import uim.platform.plm.domain.entities.role;
    import uim.platform.plm.domain.entities.tenant;
    import uim.platform.plm.domain.entities.notification;
    import uim.platform.plm.domain.entities.stored_file;
}

/// All business entities, in launchpad order (product data → change & collaboration).
alias BusinessEntities = AliasSeq!(Product, ProductStructure, BillOfMaterial, Specification, Recipe, Document,
    ChangeRequest, Collaboration);

/// Versioned engineering objects with the release lifecycle (draft → inReview → released → obsolete).
alias ReleasableObjects = AliasSeq!(BillOfMaterial, ProductStructure, Specification, Recipe, Document);

/// Objects with a document number that is unique per tenant.
alias NumberedObjects = AliasSeq!(Product, BillOfMaterial, Specification, Recipe, Document, ChangeRequest);

/// Work items with a due date.
alias WorkItems = AliasSeq!(ChangeRequest, Collaboration);
