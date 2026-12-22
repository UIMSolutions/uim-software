/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.usecases.overview;

import std.algorithm : count, filter, sort;
import std.array : array;
import std.conv : to;
import std.math : isNaN;
import std.traits : EnumMembers;
import vibe.data.json : Json;
import uim.platform.asset_strategy_performance.application.services;
import uim.platform.asset_strategy_performance.application.usecases.asp_operations : AspOperationsUseCase, AspSources, numberOf;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

/// KPI source of one entity set (launchpad tile).
struct KpiSource {
    string entitySet;
    string icon;
    size_t[string] delegate(const ref Principal actor) @safe statusCounts;
}

/// A situation that needs attention: launchpad card and attention tab of the notification center.
/// `entitySet`, `status` and `filter` (field=value) name the list report it opens.
struct Attention {
    string key;
    string entitySet;
    string status;
    string filter;
    string severity;    /// Error | Warning | Information (Fiori message types)
    string icon;        /// SAP icon
}

/// Situations in order of severity.
static immutable Attention[] attentionCatalog = [
    Attention("criticalIndicators", "indicators", "critical", "", "Error", "sap-icon://alert"),
    Attention("newCriticalRisks", "failure-modes", "identified", "riskLevel=critical", "Error", "sap-icon://quality-issue"),
    Attention("criticalCondition", "equipment", "", "conditionStatus=critical", "Error", "sap-icon://machine"),
    Attention("overdueMaintenance", "equipment", "", "maintenanceOverdue=true", "Warning", "sap-icon://lateness"),
    Attention("overdueMitigations", "failure-modes", "", "overdue=true", "Warning", "sap-icon://pending"),
    Attention("overdueReviews", "assessments", "", "overdue=true", "Warning", "sap-icon://inspection"),
    Attention("warningIndicators", "indicators", "warning", "", "Warning", "sap-icon://line-chart"),
    Attention("pendingAssessments", "assessments", "completed", "", "Information", "sap-icon://accept"),
    Attention("instructionsInReview", "instructions", "inReview", "", "Information", "sap-icon://wrench"),
    Attention("unassessedEquipment", "equipment", "", "criticality=unassessed", "Information", "sap-icon://machine"),
];

/// Asset performance cockpit: tile KPIs, situations that need attention, criticality and condition of the fleet,
/// availability, FMEA risk exposure, the risk matrix, decisions pending and the equipment with the highest risk.
class OverviewUseCase {
    private KpiSource[] tiles;
    private AspSources src;
    private AspOperationsUseCase operations;
    private IClock clock;

    this(KpiSource[] tiles, AspSources src, AspOperationsUseCase operations, IClock clock) {
        this.tiles = tiles;
        this.src = src;
        this.operations = operations;
        this.clock = clock;
    }

    Json overview(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        immutable now = clock.nowUnix();

        auto tileArr = Json.emptyArray;
        foreach (t; tiles) {
            long total;
            auto byStatus = Json.emptyObject;
            foreach (status, n; t.statusCounts(actor)) {
                if (status.length) byStatus[status] = cast(long) n;
                total += n;
            }
            auto tile = Json.emptyObject;
            tile["entitySet"] = t.entitySet;
            tile["icon"] = t.icon;
            tile["total"] = total;
            tile["byStatus"] = byStatus;
            tileArr ~= tile;
        }

        auto fleet = src.equipment.findAll(tenant).filter!((ref e) => AspEngine.inService(e.status)).array;
        auto modes = src.failureModes.findAll(tenant);
        auto open = modes.filter!((ref f) => AspEngine.isOpen(f.status)).array;
        auto assessments = src.assessments.findAll(tenant);
        auto indicators = src.indicators.findAll(tenant);
        auto instructions = src.instructions.findAll(tenant);

        immutable operating = fleet.count!((ref e) => e.status == EquipmentStatus.active || e.status == EquipmentStatus.standby);
        immutable commissioned = fleet.count!((ref e) => e.status != EquipmentStatus.planned);
        double rpnSum = 0;
        foreach (ref f; open) rpnSum += f.riskPriorityNumber;

        auto metrics = Json.emptyObject;
        metrics["equipment"] = cast(long) fleet.length;
        metrics["criticalEquipment"] = cast(long) fleet.count!((ref e) => e.criticality == Criticality.high);
        metrics["availability"] = commissioned ? 100.0 * operating / commissioned : 0.0;
        metrics["inMaintenance"] = cast(long) fleet.count!((ref e) => e.status == EquipmentStatus.inMaintenance);
        metrics["maintenanceOverdue"] = cast(long) fleet.count!((ref e) => e.maintenanceOverdue);
        metrics["openFailureModes"] = cast(long) open.length;
        metrics["highRiskFailureModes"] = cast(long) open.count!((ref f) => f.riskLevel >= RiskLevel.high);
        metrics["averageRpn"] = open.length ? rpnSum / open.length : 0.0;
        metrics["indicatorsCritical"] = cast(long) indicators.count!((ref i) => i.status == IndicatorStatus.critical);
        metrics["indicatorsWarning"] = cast(long) indicators.count!((ref i) => i.status == IndicatorStatus.warning);
        metrics["assessedShare"] = fleet.length
            ? 100.0 * fleet.count!((ref e) => e.criticality != Criticality.unassessed) / fleet.length : 0.0;
        metrics["releasedInstructions"] = cast(long) instructions.count!((ref i) => i.status == ReleaseStatus.released);

        auto criticality = Json.emptyArray;
        foreach (c; EnumMembers!Criticality)
            criticality ~= Json(["criticality": Json(c.to!string), "count": Json(cast(long) fleet.count!((ref e) => e.criticality == c))]);
        auto strategies = Json.emptyArray;
        foreach (m; EnumMembers!MaintenanceStrategy)
            strategies ~= Json(["maintenanceStrategy": Json(m.to!string),
                "count": Json(cast(long) fleet.count!((ref e) => e.maintenanceStrategy == m))]);
        auto condition = Json.emptyArray;
        foreach (c; EnumMembers!IndicatorStatus)
            condition ~= Json(["conditionStatus": Json(c.to!string), "count": Json(cast(long) fleet.count!((ref e) => e.conditionStatus == c))]);

        // Decisions pending with the asset manager, oldest first.
        auto pending = Json[].init;
        void addPending(string set, string id, string number, string name, string status, string since, string level) @safe {
            auto j = Json.emptyObject;
            j["entitySet"] = set;
            j["id"] = id;
            j["number"] = number;
            j["name"] = name;
            j["status"] = status;
            j["since"] = since;
            j["riskLevel"] = level;
            immutable t = isoToUnix(since);
            j["waitingDays"] = t == long.min ? 0L : (now - t) / 86_400;
            pending ~= j;
        }
        foreach (ref a; assessments)
            if (a.status == AssessmentStatus.completed)
                addPending(Assessment.entitySet, a.id, a.id, a.name, a.status.to!string, a.modifiedAt, a.riskLevel.to!string);
        foreach (ref i; instructions)
            if (i.status == ReleaseStatus.inReview)
                addPending(Instruction.entitySet, i.id, i.instructionNumber, i.name, i.status.to!string, i.modifiedAt, "");
        foreach (ref f; open)
            if (f.status == FailureModeStatus.analyzed && f.riskLevel == RiskLevel.critical)
                addPending(FailureMode.entitySet, f.id, f.id, f.name, f.status.to!string, f.modifiedAt, f.riskLevel.to!string);
        pending.sort!((a, b) @trusted => a["since"].get!string < b["since"].get!string);
        auto approvals = Json.emptyArray;
        foreach (j; pending.length > 8 ? pending[0 .. 8] : pending) approvals ~= j;

        // Equipment with the highest risk: criticality, then the highest open RPN, then the condition.
        auto hot = fleet.filter!((ref e) => e.criticality >= Criticality.medium || e.highestRpn > 0
            || e.conditionStatus >= IndicatorStatus.warning).array;
        hot.sort!((a, b) => a.criticality != b.criticality ? a.criticality > b.criticality
            : a.highestRpn != b.highestRpn ? a.highestRpn > b.highestRpn
            : a.conditionStatus != b.conditionStatus ? a.conditionStatus > b.conditionStatus : a.equipmentNumber < b.equipmentNumber);
        auto hotspots = Json.emptyArray;
        foreach (ref e; hot.length > 6 ? hot[0 .. 6] : hot)
            hotspots ~= Json(["equipmentId": Json(e.id), "equipmentNumber": Json(e.equipmentNumber), "name": Json(e.name),
                "criticality": Json(e.criticality.to!string), "riskScore": Json(e.riskScore), "highestRpn": Json(e.highestRpn),
                "openFailureModes": Json(e.openFailureModes), "conditionStatus": Json(e.conditionStatus.to!string),
                "status": Json(e.status.to!string)]);

        auto attention = Json.emptyObject;
        attention["criticalIndicators"] = cast(long) indicators.count!((ref i) => i.status == IndicatorStatus.critical);
        attention["newCriticalRisks"] = cast(long) modes.count!((ref f) => f.status == FailureModeStatus.identified
            && f.riskLevel == RiskLevel.critical);
        attention["criticalCondition"] = cast(long) fleet.count!((ref e) => e.conditionStatus == IndicatorStatus.critical);
        attention["overdueMaintenance"] = cast(long) fleet.count!((ref e) => e.maintenanceOverdue);
        attention["overdueMitigations"] = cast(long) modes.count!((ref f) => f.overdue);
        attention["overdueReviews"] = cast(long) assessments.count!((ref a) => a.overdue);
        attention["warningIndicators"] = cast(long) indicators.count!((ref i) => i.status == IndicatorStatus.warning);
        attention["pendingAssessments"] = cast(long) assessments.count!((ref a) => a.status == AssessmentStatus.completed);
        attention["instructionsInReview"] = cast(long) instructions.count!((ref i) => i.status == ReleaseStatus.inReview);
        attention["unassessedEquipment"] = cast(long) fleet.count!((ref e) => e.criticality == Criticality.unassessed);

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = attention;
        j["metrics"] = metrics;
        j["criticality"] = criticality;
        j["strategies"] = strategies;
        j["condition"] = condition;
        j["riskMatrix"] = operations.riskMatrix(actor);
        j["approvals"] = approvals;
        j["hotspots"] = hotspots;
        j["generatedAt"] = clock.nowIso();
        return j;
    }

    /// Situations with a count (informational ones left out), most severe first: attention part of the
    /// notification center.
    Json attention(const ref Principal actor) {
        auto counts = overview(actor)["alerts"];
        auto items = Json.emptyArray;
        long total;
        foreach (a; attentionCatalog) {
            immutable n = counts[a.key].get!long;
            if (n <= 0 || a.severity == "Information") continue;
            auto j = Json.emptyObject;
            j["key"] = a.key;
            j["count"] = n;
            j["severity"] = a.severity;
            j["icon"] = a.icon;
            j["entitySet"] = a.entitySet;
            j["status"] = a.status;
            j["filter"] = a.filter;
            items ~= j;
            total += n;
        }
        auto j = Json.emptyObject;
        j["total"] = total;
        j["items"] = items;
        j["generatedAt"] = clock.nowIso();
        return j;
    }
}
