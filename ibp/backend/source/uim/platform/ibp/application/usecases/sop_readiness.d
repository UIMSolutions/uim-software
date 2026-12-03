/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ibp.application.usecases.sop_readiness;

import std.algorithm.searching : canFind;
import std.conv : to;
import vibe.data.json : Json;
import uim.platform.ibp.application.services;
import uim.platform.ibp.domain;
import uim.platform.ibp.ports;

@safe:

/// Repositories the S&OP gates read from.
struct PlanningSources {
    IRepository!SopCycle cycles;
    IRepository!DemandPlan demand;
    IRepository!SupplyPlan supply;
    IRepository!InventoryPlan inventory;
    IRepository!Workspace workspaces;
}

/// S&OP consensus gate and supply sign-off gate (cross-aggregate rules of the planning process).
///
/// Relevant for a cycle are the demand plans assigned to it, the supply plans that cover these demand
/// plans, the inventory plans of the cycle's planning area and the collaboration workspaces of the cycle.
class SopReadinessUseCase {
    private PlanningSources src;
    private ConsensusGate gate;

    this(PlanningSources src, ConsensusGate gate) {
        this.src = src;
        this.gate = gate;
    }

    double minCoverage() const {
        return gate.minCoverage;
    }

    /// Readiness of a cycle (GET /api/v1/ibp/sop-cycles/:id/readiness).
    CycleReadiness readiness(const ref Principal actor, string cycleId) {
        requireScope(actor, Scope.Display);
        SopCycle cycle;
        if (!src.cycles.tryFind(actor.tenantId, cycleId, cycle))
            throw new NotFoundException(SopCycle.entitySet, cycleId);
        return evaluate(cycle);
    }

    CycleReadiness evaluate(const ref SopCycle cycle) {
        DemandPlan[] demand;
        string[] demandIds;
        foreach (d; src.demand.findAll(cycle.tenantId))
            if (d.sopCycleId == cycle.id) {
                demand ~= d;
                demandIds ~= d.id;
            }

        SupplyPlan[] supply;
        foreach (s; src.supply.findAll(cycle.tenantId))
            if (demandIds.canFind(s.demandPlanId)) supply ~= s;

        InventoryPlan[] inventory;
        foreach (i; src.inventory.findAll(cycle.tenantId))
            if (i.planningAreaId == cycle.planningAreaId) inventory ~= i;

        Workspace[] workspaces;
        foreach (w; src.workspaces.findAll(cycle.tenantId))
            if (w.sopCycleId == cycle.id) workspaces ~= w;
        return gate.evaluate(demand, supply, inventory, workspaces);
    }

    /// Rule for S&OP cycles: the executive sign-off (closed) requires a passed consensus gate.
    void cycleRule(const ref Principal actor, const ref SopCycle before, const ref SopCycle after) {
        if (after.status != SopStep.closed || before.status == SopStep.closed)
            return;
        auto r = evaluate(after);
        if (r.ready)
            return;
        FieldError[] details;
        foreach (b; r.blockers)
            details ~= FieldError("status", b, [(r.demandPlans - r.approvedDemandPlans).to!string,
                (cast(long) r.supplyCoverage).to!string, (cast(long) gate.minCoverage).to!string, r.openWorkspaces.to!string]);
        throw new IbpException(ErrorKind.conflict, "error.consensusGate", [after.name], details);
    }

    /// Rule for supply plans: a supply plan is signed off or released only for a signed-off demand plan.
    void supplyRule(const ref Principal actor, const ref SupplyPlan before, const ref SupplyPlan after) {
        immutable signingOff = (after.status == PlanStatus.approved || after.status == PlanStatus.released)
            && after.status != before.status;
        if (!signingOff)
            return;
        DemandPlan demand;
        if (!src.demand.tryFind(after.tenantId, after.demandPlanId, demand))
            throw new NotFoundException(DemandPlan.entitySet, after.demandPlanId);
        if (demand.status != PlanStatus.approved && demand.status != PlanStatus.released)
            throw new ConflictException("error.supplyGate.demand", [demand.name, demand.status.to!string]);
    }

    /// Rule for plans of a planning area: a retired or locked area accepts no new or changed plans.
    void areaRule(T)(const ref Principal actor, const ref T before, const ref T after, IRepository!PlanningArea areas) {
        PlanningArea area;
        if (!areas.tryFind(after.tenantId, after.planningAreaId, area))
            return; // reference check reports it
        if (area.status == PlanningAreaStatus.retired || area.status == PlanningAreaStatus.locked)
            throw new ConflictException("error.areaLocked", [area.name, area.status.to!string]);
    }
}

/// JSON view of a readiness evaluation.
Json readinessView(const CycleReadiness r, double minCoverage) {
    auto j = Json.emptyObject;
    j["demandPlans"] = r.demandPlans;
    j["approvedDemandPlans"] = r.approvedDemandPlans;
    j["totalDemand"] = r.totalDemand;
    j["totalSupply"] = r.totalSupply;
    j["supplyCoverage"] = r.supplyCoverage;
    j["minCoverage"] = minCoverage;
    j["capacityOverloads"] = r.capacityOverloads;
    j["stockRisks"] = r.stockRisks;
    j["openWorkspaces"] = r.openWorkspaces;
    j["ready"] = r.ready;
    auto blockers = Json.emptyArray;
    foreach (b; r.blockers) blockers ~= Json(b);
    j["blockers"] = blockers;
    auto warnings = Json.emptyArray;
    foreach (w; r.warnings) warnings ~= Json(w);
    j["warnings"] = warnings;
    return j;
}
