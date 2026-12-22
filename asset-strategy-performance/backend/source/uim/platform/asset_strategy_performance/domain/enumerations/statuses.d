/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.enumerations.statuses;

import std.ascii : isAlphaNum, toLower;

@safe:

/// Lifecycle of a functional location: underConstruction → active ↔ inactive → decommissioned (Approve).
enum LocationStatus {
    active,
    inactive,
    underConstruction,
    decommissioned
}

enum LocationType {
    site,
    functional,
    spatial,
    processRelated,
    system
}

enum ModelCategory {
    mechanical,
    electrical,
    electronic,
    hydraulic,
    pneumatic,
    rotating,
    structural,
    instrumentation,
    custom
}

/// Lifecycle of an equipment model (manufacturer template): draft → published (Approve) → obsolete (Approve).
/// A published model can be taken back to draft for rework.
enum ModelStatus {
    draft,
    published,
    obsolete
}

/// Lifecycle of a piece of equipment: planned → active ↔ inMaintenance / standby → decommissioned (Approve).
enum EquipmentStatus {
    planned,
    active,
    inMaintenance,
    standby,
    decommissioned
}

/// Maintenance strategy of a piece of equipment (reliability centered maintenance decision).
enum MaintenanceStrategy {
    runToFailure,
    timeBased,
    conditionBased,
    predictive,
    reliabilityCentered
}

/// ABC classification derived from the approved risk & criticality assessment (high = A, medium = B, low = C).
enum Criticality {
    unassessed,
    low,
    medium,
    high
}

/// Risk level of a failure mode (risk priority number) or an assessment (likelihood × consequence).
enum RiskLevel {
    low,
    medium,
    high,
    critical
}

enum FunctionType {
    primary,
    secondary,
    protective
}

/// Operating condition of a function; changes freely (no lifecycle).
enum FunctionStatus {
    operational,
    degraded,
    failed,
    unknown
}

enum FailureCategory {
    mechanical,
    electrical,
    instrumentation,
    processRelated,
    structural,
    corrosion,
    fatigue,
    wear,
    external,
    other
}

/// FMEA workflow of a failure mode: identified → analyzed → mitigationPlanned → mitigated → closed.
/// Instead of a mitigation the risk can be accepted (Approve); identified, analyzed and planned failure modes can be
/// closed as not relevant.
enum FailureModeStatus {
    identified,
    analyzed,
    mitigationPlanned,
    mitigated,
    accepted,
    closed
}

enum AssessmentType {
    riskCriticality,
    fmea,
    rcm,
    checklist
}

/// Assessment workflow: draft → inProgress → completed → approved / rejected (Approve) → archived.
/// A rejected assessment is reworked (inProgress); an approved one is archived by its successor.
enum AssessmentStatus {
    draft,
    inProgress,
    completed,
    approved,
    rejected,
    archived
}

enum InstructionType {
    maintenance,
    inspection,
    repair,
    replacement,
    calibration,
    lubrication,
    cleaning,
    testing
}

enum Priority {
    low,
    medium,
    high,
    critical
}

/// Lifecycle of maintenance instructions: draft → inReview → released (Approve) → obsolete (Approve). Released
/// instructions are locked; a revision (released → inReview, Approve) increments the revision.
enum ReleaseStatus {
    draft,
    inReview,
    released,
    obsolete
}

enum IndicatorType {
    temperature,
    pressure,
    vibration,
    humidity,
    voltage,
    current,
    rpm,
    flowRate,
    oilAnalysis,
    corrosionRate,
    custom
}

/// Condition of an indicator, derived from the last reading and the thresholds (system).
enum IndicatorStatus {
    unknown,
    normal,
    warning,
    critical
}

/// Direction in which a reading becomes worse: above the thresholds (temperature) or below them (oil pressure).
enum ThresholdDirection {
    above,
    below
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
    AssessmentStatus s;
    assert(tryEnum("in progress", s) && s == AssessmentStatus.inProgress);
    assert(tryEnum("APPROVED", s) && s == AssessmentStatus.approved);
    assert(!tryEnum("nowhere", s) && !tryEnum("", s));
    MaintenanceStrategy t;
    assert(tryEnum("Condition Based", t) && t == MaintenanceStrategy.conditionBased);
}
