/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.services.completion_gate;

import neko.services.mes.domain.entities;
import neko.services.mes.domain.enumerations;

@safe:

/// Completion situation of a production order, the input of the order completion.
struct CompletionReadiness {
    long operations;              /// operations of the order (cancelled ones excluded)
    long openOperations;          /// not yet completed
    double planned = 0;
    double confirmed = 0;         /// confirmed yield of the order
    double confirmedPercent = 0;
    double scrap = 0;
    double scrapPercent = 0;      /// scrap / (max(yield, planned) + scrap)
    double scrapAllowance = 0;    /// expected scrap of the material (percent)
    long inspections;             /// inspections of the order (cancelled ones excluded)
    long openInspections;         /// without usage decision
    long rejectedInspections;
    long openNonconformances;     /// major / critical, not yet dispositioned
    long minorNonconformances;    /// minor, not yet closed
    bool finalInspection;         /// an accepted final inspection exists
    bool ready;
    string[] blockers;            /// i18n keys of the unmet criteria (gate.*)
    string[] warnings;            /// i18n keys of risks that do not block the completion (gate.*)

    /// Placeholder values of the gate messages: {0} open operations, {1} confirmed, {2} planned,
    /// {3} open inspections, {4} open nonconformances, {5} scrap %, {6} scrap allowance %, {7} rejected inspections.
    string[] messageArgs() const {
        import std.conv : to;
        return [openOperations.to!string, fmt(confirmed), fmt(planned), openInspections.to!string,
            openNonconformances.to!string, fmt(scrapPercent), fmt(scrapAllowance), rejectedInspections.to!string];
    }

    private static string fmt(double v) {
        import std.conv : to;
        import std.format : format;
        return v == cast(long) v ? (cast(long) v).to!string : format("%.1f", v);
    }
}

/// Completion gate (pure domain service).
/// An order may be completed when all its operations are completed, the planned quantity is confirmed (or, with
/// an under-delivery tolerance, nearly), every inspection has a usage decision and no major or critical
/// nonconformance is open. Partial delivery, high scrap, rejected inspections, open minor nonconformances and a
/// missing final inspection are reported as warnings.
struct CompletionGate {
    double underdeliveryTolerance = 0;   /// percent below the planned quantity that still completes without a block

    CompletionReadiness evaluate(const ref ProductionOrder order, const(Operation)[] operations,
        const(QualityInspection)[] inspections, const(Nonconformance)[] nonconformances, double scrapAllowance) const pure {
        CompletionReadiness r;
        r.planned = order.plannedQuantity;
        r.confirmed = order.confirmedQuantity;
        r.scrap = order.scrapQuantity;
        r.confirmedPercent = r.planned > 0 ? 100.0 * r.confirmed / r.planned : 0;
        // Against the larger of yield and plan: while the order runs, the last operation has confirmed little yet.
        immutable output = (r.confirmed > r.planned ? r.confirmed : r.planned) + r.scrap;
        r.scrapPercent = output > 0 ? 100.0 * r.scrap / output : 0;
        r.scrapAllowance = scrapAllowance;

        foreach (ref o; operations) {
            if (o.status == OperationStatus.cancelled) continue;
            r.operations++;
            if (o.status != OperationStatus.completed) r.openOperations++;
        }
        foreach (ref q; inspections) {
            if (q.status == InspectionStatus.cancelled) continue;
            r.inspections++;
            if (q.status == InspectionStatus.rejected) r.rejectedInspections++;
            else if (q.status != InspectionStatus.accepted) r.openInspections++;
            else if (q.inspectionType == InspectionType.finalInspection) r.finalInspection = true;
        }
        foreach (ref n; nonconformances) {
            if (n.status == NonconformanceStatus.closed || n.status == NonconformanceStatus.cancelled) continue;
            if (n.severity == Severity.minor) r.minorNonconformances++;
            else if (n.status != NonconformanceStatus.dispositioned) r.openNonconformances++;
        }

        if (r.operations == 0) r.blockers ~= "gate.noOperations";
        if (r.openOperations > 0) r.blockers ~= "gate.openOperations";
        if (r.confirmed <= 0) r.blockers ~= "gate.notConfirmed";
        else if (r.confirmed < r.planned) {
            if (r.confirmed >= r.planned * (1 - underdeliveryTolerance / 100)) r.warnings ~= "gate.partialDelivery";
            else r.blockers ~= "gate.underDelivered";
        }
        if (r.openInspections > 0) r.blockers ~= "gate.openInspections";
        if (r.openNonconformances > 0) r.blockers ~= "gate.openNonconformances";
        if (r.rejectedInspections > 0) r.warnings ~= "gate.rejectedInspections";
        if (r.scrap > 0 && r.scrapPercent > scrapAllowance) r.warnings ~= "gate.highScrap";
        if (r.minorNonconformances > 0) r.warnings ~= "gate.minorNonconformances";
        if (!r.finalInspection) r.warnings ~= "gate.noFinalInspection";
        r.ready = r.blockers.length == 0;
        return r;
    }
}

unittest {
    CompletionGate gate;
    ProductionOrder o;
    o.plannedQuantity = 100;
    o.confirmedQuantity = 100;
    Operation op1, op2;
    op1.status = OperationStatus.completed;
    op2.status = OperationStatus.cancelled;
    QualityInspection fin;
    fin.inspectionType = InspectionType.finalInspection;
    fin.status = InspectionStatus.accepted;
    auto r = gate.evaluate(o, [op1, op2], [fin], null, 0);
    assert(r.ready && r.operations == 1 && r.confirmedPercent == 100 && r.warnings.length == 0);

    // Open work, under-delivery, missing decisions and an open major nonconformance block.
    op2.status = OperationStatus.active;
    o.confirmedQuantity = 60;
    o.scrapQuantity = 10;
    QualityInspection open;
    Nonconformance major;
    major.severity = Severity.major;
    r = gate.evaluate(o, [op1, op2], [open], [major], 5);
    assert(!r.ready && r.blockers == ["gate.openOperations", "gate.underDelivered", "gate.openInspections",
        "gate.openNonconformances"]);
    assert(r.warnings == ["gate.highScrap", "gate.noFinalInspection"]);
    assert(r.messageArgs[5] == "9.1");

    // Within the under-delivery tolerance the shortfall is a warning; a dispositioned major NC does not block.
    gate.underdeliveryTolerance = 5;
    o.confirmedQuantity = 96;
    o.scrapQuantity = 0;
    major.status = NonconformanceStatus.dispositioned;
    r = gate.evaluate(o, [op1], [fin], [major], 0);
    assert(r.ready && r.warnings == ["gate.partialDelivery"]);

    o.confirmedQuantity = 0;
    assert(gate.evaluate(o, null, null, null, 0).blockers == ["gate.noOperations", "gate.notConfirmed"]);
}
