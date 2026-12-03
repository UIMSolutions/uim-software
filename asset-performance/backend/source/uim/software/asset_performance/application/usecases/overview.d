/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.usecases.overview;

import std.algorithm : filter, sort, min;
import std.array : array;
import std.conv : to;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.application.services;

@safe:

/// Aggregated KPIs for the Fiori overview page.
class OverviewUseCase : IOverview {
    enum horizonDays = 30;
    enum listLimit = 5;

    private IRepository!Equipment equipment;
    private IRepository!Model models;
    private IRepository!Location locations;
    private IRepository!FailureMode failureModes;
    private IRepository!Assessment assessments;
    private IRepository!Instruction instructions;
    private IRepository!Function functions;
    private IRepository!Indicator indicators;
    private IClock clock;

    this(IRepository!Equipment equipment, IRepository!Model models, IRepository!Location locations,
            IRepository!FailureMode failureModes, IRepository!Assessment assessments,
            IRepository!Instruction instructions, IRepository!Function functions,
            IRepository!Indicator indicators, IClock clock) {
        this.equipment = equipment;
        this.models = models;
        this.locations = locations;
        this.failureModes = failureModes;
        this.assessments = assessments;
        this.instructions = instructions;
        this.functions = functions;
        this.indicators = indicators;
        this.clock = clock;
    }

    OverviewDto overview(in Principal p) {
        demand(p, Permission.read);
        immutable t = p.tenant;
        immutable today = clock.today();
        immutable horizon = addDays(today, horizonDays);
        OverviewDto o;

        auto eq = equipment.findAll(t);
        auto fms = failureModes.findAll(t);
        auto assessmentList = assessments.findAll(t);
        auto inds = indicators.findAll(t);

        o.counts = [
            Equipment.collection: eq.length, Model.collection: models.count(t), Location.collection: locations.count(t),
            FailureMode.collection: fms.length, Assessment.collection: assessmentList.length,
            Instruction.collection: instructions.count(t), Function.collection: functions.count(t),
            Indicator.collection: inds.length
        ];

        foreach (ref e; eq) {
            o.equipmentByCriticality[e.criticality.to!string]++;
            o.equipmentByStatus[e.status.to!string]++;
            if (e.status == EquipmentStatus.decommissioned || e.nextMaintenanceDate.length < 10) continue;
            immutable next = e.nextMaintenanceDate[0 .. 10];
            if (next < today) o.overdueMaintenance ~= e;
            else if (next <= horizon) o.upcomingMaintenance ~= e;
        }
        o.overdueMaintenance.sort!((a, b) => a.nextMaintenanceDate < b.nextMaintenanceDate);
        o.upcomingMaintenance.sort!((a, b) => a.nextMaintenanceDate < b.nextMaintenanceDate);
        o.upcomingMaintenance = o.upcomingMaintenance[0 .. min(listLimit, $)];

        foreach (ref i; inds) o.indicatorsByStatus[i.status.to!string]++;
        o.criticalIndicators = inds.filter!(i => i.status == IndicatorStatus.critical || i.status == IndicatorStatus.warning).array;
        o.criticalIndicators.sort!((a, b) => a.status > b.status); // critical (2) before warning (1)
        o.criticalIndicators = o.criticalIndicators[0 .. min(listLimit, $)];

        foreach (ref f; fms) o.failureModesByRisk[f.riskClass.to!string]++;
        o.topRisks = fms.dup;
        o.topRisks.sort!((a, b) => a.riskPriorityNumber > b.riskPriorityNumber);
        o.topRisks = o.topRisks[0 .. min(listLimit, $)];

        foreach (ref a; assessmentList) {
            if (a.status == AssessmentStatus.draft || a.status == AssessmentStatus.inProgress) o.openAssessments++;
            if (a.status != AssessmentStatus.archived && a.nextReviewDate.length >= 10 && a.nextReviewDate[0 .. 10] <= horizon)
                o.reviewsDue ~= a;
        }
        o.reviewsDue.sort!((a, b) => a.nextReviewDate < b.nextReviewDate);
        o.reviewsDue = o.reviewsDue[0 .. min(listLimit, $)];
        return o;
    }

    private static string addDays(string isoDate, int days) {
        import std.datetime.date : Date;
        import core.time : dur;
        try {
            return (Date.fromISOExtString(isoDate) + dur!"days"(days)).toISOExtString();
        } catch (Exception) {
            return isoDate;
        }
    }
}
