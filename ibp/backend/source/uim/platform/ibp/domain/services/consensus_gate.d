/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.domain.services.consensus_gate;

import std.algorithm.comparison : min;
import uim.platform.ibp.domain.entities;
import uim.platform.ibp.domain.enumerations;

@safe:

/// Consensus situation of an S&OP cycle, the input of the executive sign-off.
struct CycleReadiness {
    long demandPlans;          /// relevant demand plans of the cycle (archived ones excluded)
    long approvedDemandPlans;  /// approved or released
    double totalDemand = 0;    /// sum of consensus quantities
    double totalSupply = 0;    /// sum of supply quantities, limited by the available capacity
    double supplyCoverage = 0; /// totalSupply / totalDemand, percent
    long capacityOverloads;    /// supply plans planned above their capacity
    long stockRisks;           /// inventory plans projected below safety stock
    long openWorkspaces;       /// collaboration workspaces of the cycle without decision
    bool ready;
    string[] blockers;         /// i18n keys of the unmet criteria (gate.*)
    string[] warnings;         /// i18n keys of risks that do not block the sign-off (gate.*)
}

/// S&OP consensus gate (pure domain service).
/// A cycle may be closed when it has demand, all its demand plans are approved, supply covers at
/// least minCoverage percent of the consensus demand and every collaboration topic has a decision.
/// Capacity overloads and stock risks are reported as warnings.
struct ConsensusGate {
    double minCoverage = 95;

    CycleReadiness evaluate(const(DemandPlan)[] demand, const(SupplyPlan)[] supply,
        const(InventoryPlan)[] inventory, const(Workspace)[] workspaces) const pure {
        CycleReadiness r;
        foreach (ref d; demand) {
            if (d.status == PlanStatus.archived) continue;
            r.demandPlans++;
            if (d.status == PlanStatus.approved || d.status == PlanStatus.released) r.approvedDemandPlans++;
            r.totalDemand += d.consensusQuantity;
        }
        foreach (ref s; supply) {
            if (s.status == PlanStatus.archived) continue;
            r.totalSupply += effectiveSupply(s);
            if (isOverloaded(s)) r.capacityOverloads++;
        }
        foreach (ref i; inventory)
            if (isStockRisk(i)) r.stockRisks++;
        foreach (ref w; workspaces)
            if (w.status == WorkspaceStatus.open || w.status == WorkspaceStatus.inDiscussion) r.openWorkspaces++;

        r.supplyCoverage = r.totalDemand > 0 ? 100.0 * r.totalSupply / r.totalDemand : 0;
        if (r.demandPlans == 0) r.blockers ~= "gate.noDemand";
        if (r.approvedDemandPlans < r.demandPlans) r.blockers ~= "gate.unapprovedDemand";
        if (r.totalDemand > 0 && r.supplyCoverage < minCoverage) r.blockers ~= "gate.supplyCoverage";
        if (r.openWorkspaces > 0) r.blockers ~= "gate.openWorkspaces";
        if (r.capacityOverloads > 0) r.warnings ~= "gate.capacityOverloads";
        if (r.stockRisks > 0) r.warnings ~= "gate.stockRisks";
        r.ready = r.blockers.length == 0;
        return r;
    }

    /// Supply that can actually be delivered: the planned quantity, limited by a capacity if one is set.
    static double effectiveSupply(const ref SupplyPlan s) pure nothrow {
        return s.availableCapacity > 0 ? min(s.plannedQuantity, s.availableCapacity) : s.plannedQuantity;
    }

    /// Supply plan that needs more capacity than available.
    static bool isOverloaded(const ref SupplyPlan s) pure nothrow {
        return s.status != PlanStatus.archived && s.availableCapacity > 0 && s.plannedQuantity > s.availableCapacity;
    }

    /// Inventory plan whose projected stock falls below the safety stock.
    static bool isStockRisk(const ref InventoryPlan i) pure nothrow {
        return i.status != PlanStatus.archived && i.projectedStock < i.safetyStock;
    }
}

unittest {
    ConsensusGate gate;
    DemandPlan d;
    d.status = PlanStatus.approved;
    d.consensusQuantity = 1000;
    SupplyPlan s;
    s.plannedQuantity = 1200;
    s.availableCapacity = 980;        // overloaded, delivers 980 = 98 %
    auto r = gate.evaluate([d], [s], null, null);
    assert(r.ready && r.supplyCoverage == 98 && r.capacityOverloads == 1);
    assert(r.warnings == ["gate.capacityOverloads"]);

    d.status = PlanStatus.inReview;
    s.availableCapacity = 500;
    Workspace w;
    InventoryPlan i;
    i.safetyStock = 100;
    i.projectedStock = 40;
    r = gate.evaluate([d], [s], [i], [w]);
    assert(!r.ready && r.stockRisks == 1);
    assert(r.blockers == ["gate.unapprovedDemand", "gate.supplyCoverage", "gate.openWorkspaces"]);

    assert(gate.evaluate(null, null, null, null).blockers == ["gate.noDemand"]);
}
