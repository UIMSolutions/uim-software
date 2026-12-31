/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.entities.recipe;

import uim.platform.plm.domain.entities.base;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.types;

@safe:

/// Recipe (formulation) of a process-oriented product: ingredients, yield, batch size and instructions.
/// Ingredients are "<product key>:<quantity>" entries.
struct Recipe {
    enum entitySet = "recipes";
    enum collection = "plm_recipes";
    enum icon = "sap-icon://lab";

    mixin EntityKey;
    @Column string recipeNumber;                          /// unique per tenant; defaults to the key
    @Required @Column string name;
    @LongText string description;
    @Required @Column @Ref("products") string productId;
    @Column RecipeType recipeType = RecipeType.general;
    @LongText string ingredients;
    @System long ingredientCount;                         /// number of ingredient lines (system)
    @Range(0, 1_000_000_000) double yieldValue = 1;
    string yieldUnit = "KG";
    @Range(0, 1_000_000_000) double batchSize = 1;
    string batchUnit = "KG";
    @Range(0, 36_500) long shelfLifeDays;
    string storageConditions;
    @LongText string instructions;
    mixin ReleaseInfo;
    @Column ReleaseStatus status = ReleaseStatus.draft;
    mixin AuditTrail;
}
