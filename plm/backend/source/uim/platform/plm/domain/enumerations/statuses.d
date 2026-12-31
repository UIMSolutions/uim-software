/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.enumerations.statuses;

import std.ascii : isAlphaNum, toLower;

@safe:

/// Lifecycle of a product: inDesign → inReview → released (Approve) → phaseOut → obsolete (Approve).
/// A released product can be blocked (quality hold) and revised (back to inReview).
enum ProductStatus {
    inDesign,
    inReview,
    released,
    phaseOut,
    blocked,
    obsolete
}

enum ProductType {
    finishedGood,
    semiFinished,
    component,
    rawMaterial,
    packaging,
    software,
    service
}

/// Lifecycle of the versioned engineering objects (BOMs, product structures, specifications, recipes, documents):
/// draft → inReview → released (Approve) → obsolete (Approve). Released objects are locked; a revision
/// (released → inReview) increments the revision and needs Approve or an approved change request.
enum ReleaseStatus {
    draft,
    inReview,
    released,
    obsolete
}

enum BomType {
    engineering,
    manufacturing,
    sales,
    service
}

enum NodeType {
    assembly,
    module_,       /// "module" in JSON
    part,
    software,
    document
}

enum SpecificationType {
    material,
    quality,
    performance,
    safety,
    regulatory,
    packaging
}

enum RecipeType {
    general,
    master,
    site,
    control
}

enum DocumentType {
    drawing,
    cadModel,
    specificationSheet,
    certificate,
    testReport,
    manual,
    other
}

enum ChangeType {
    design,
    bom,
    document,
    specification,
    recipe,
    process
}

enum Priority {
    low,
    medium,
    high,
    critical
}

/// Engineering change: draft → submitted → inReview → approved (Approve) → implemented → closed.
/// rejected (Approve) goes back to draft for rework or is closed; draft, submitted and approved changes can be cancelled.
enum ChangeStatus {
    draft,
    submitted,
    inReview,
    approved,
    rejected,
    implemented,
    closed,
    cancelled
}

enum CollaborationType {
    designReview,
    supplierInquiry,
    qualityIssue,
    complianceCheck,
    task
}

/// open → inProgress → resolved → closed; resolved can be reopened.
enum CollaborationStatus {
    open,
    inProgress,
    resolved,
    closed,
    cancelled
}

/// Spelling-independent form of a name: "In Review", "in-review" and "inReview" are the same.
string normalized(string s) pure nothrow {
    string result;
    foreach (char c; s)
        if (c.isAlphaNum) result ~= c.toLower;
    return result;
}

/// Looks up an enum member independent of case and separators.
bool tryEnum(E)(string text, out E value) pure if (is(E == enum)) {
    import std.traits : EnumMembers;

    immutable wanted = normalized(text);
    if (!wanted.length) return false;
    static foreach (i, m; EnumMembers!E)
        if (normalized(__traits(identifier, EnumMembers!E[i])) == wanted) {
            value = m;
            return true;
        }
    return false;
}

unittest {
    ChangeStatus s;
    assert(tryEnum("in review", s) && s == ChangeStatus.inReview);
    assert(tryEnum("APPROVED", s) && s == ChangeStatus.approved);
    assert(!tryEnum("nowhere", s) && !tryEnum("", s));
    ProductType t;
    assert(tryEnum("Finished Good", t) && t == ProductType.finishedGood);
}
