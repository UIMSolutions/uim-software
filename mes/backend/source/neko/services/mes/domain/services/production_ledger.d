/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.services.production_ledger;

import std.algorithm : min, max;
import neko.services.mes.domain.entities;
import neko.services.mes.domain.enumerations;

@safe:

/// Yield and scrap of an operation or order.
struct Quantities {
    double yield_ = 0;
    double scrap = 0;
}

/// Overall equipment effectiveness of a period: availability × performance × quality (each 0..1).
struct Oee {
    double plannedMinutes = 0;
    double downtimeMinutes = 0;
    double availability = 0;
    double performance = 0;
    double quality = 0;
    double oee = 0;
}

/// Production ledger (pure domain service): roll-up of production confirmations to operations and orders,
/// tolerance checks and OEE.
struct ProductionLedger {
    /// Yield and scrap of an operation from its posted (not reversed) confirmations.
    static Quantities operationTotals(const(ProductionConfirmation)[] confirmations, string operationId) pure nothrow {
        Quantities q;
        foreach (ref c; confirmations)
            if (c.operationId == operationId && c.status == ConfirmationStatus.posted) {
                q.yield_ += c.yieldQuantity;
                q.scrap += c.scrapQuantity;
            }
        return q;
    }

    /// Order quantities: the yield of the order is the yield of its last operation (by operation number);
    /// the scrap is the scrap of all operations. Cancelled operations are ignored.
    static Quantities orderTotals(const(Operation)[] operations) pure nothrow {
        Quantities q;
        string last;
        foreach (ref o; operations) {
            if (o.status == OperationStatus.cancelled) continue;
            q.scrap += o.scrapQuantity;
            if (o.operationNumber >= last) {
                last = o.operationNumber;
                q.yield_ = o.confirmedQuantity;
            }
        }
        return q;
    }

    /// True if confirming `add` more on top of `confirmed` exceeds the planned quantity by more than the
    /// over-delivery tolerance (percent). A planned quantity of 0 is not limited.
    static bool exceedsPlan(double planned, double confirmed, double add, double tolerancePercent) pure nothrow {
        return planned > 0 && confirmed + add > planned * (1 + tolerancePercent / 100) + 1e-9;
    }

    /// OEE of a work center for a period.
    /// plannedMinutes: planned production time; downtimeMinutes: losses; idealRatePerHour: units per hour at full
    /// speed (0 = performance not measured, taken as 1); total: yield + scrap; good: yield.
    static Oee oee(double plannedMinutes, double downtimeMinutes, double idealRatePerHour, double total, double good) pure nothrow {
        Oee r;
        r.plannedMinutes = plannedMinutes;
        r.downtimeMinutes = min(downtimeMinutes, plannedMinutes);
        immutable runMinutes = plannedMinutes - r.downtimeMinutes;
        r.availability = plannedMinutes > 0 ? runMinutes / plannedMinutes : 0;
        if (idealRatePerHour > 0 && runMinutes > 0)
            r.performance = min(1.0, total / (idealRatePerHour * runMinutes / 60));
        else
            r.performance = total > 0 || runMinutes > 0 ? 1 : 0;
        r.quality = total > 0 ? good / total : 1;
        r.oee = r.availability * r.performance * r.quality;
        return r;
    }
}

/// One node of a batch genealogy: a batch, how it is related and on which level.
struct GenealogyNode {
    string batchId;
    string batchNumber;
    string materialId;
    string productionOrderId;   /// order that produced (where-from) or consumed (where-used) the batch
    double quantity = 0;        /// consumed quantity on this edge
    int level;                  /// 1 = direct component / direct use
}

/// Batch genealogy (pure domain service) over the output batches of orders and the posted consumptions.
struct Genealogy {
    const(Batch)[] batches;
    const(MaterialConsumption)[] consumptions;
    int maxDepth = 10;

    /// Where-from (backward tracing): the component batches consumed by the order that produced the batch,
    /// recursively.
    GenealogyNode[] whereFrom(string batchId) const {
        GenealogyNode[] result;
        bool[string] visited;
        void walk(string id, int level) @safe {
            if (level > maxDepth || id in visited) return;
            visited[id] = true;
            immutable bi = find(id);
            if (bi < 0 || !batches[bi].productionOrderId.length) return;
            immutable order = batches[bi].productionOrderId;
            foreach (ref c; consumptions) {
                if (c.productionOrderId != order || c.status != ConsumptionStatus.posted) continue;
                immutable ci = find(c.batchId);
                result ~= GenealogyNode(c.batchId, ci >= 0 ? batches[ci].batchNumber : "", c.materialId,
                    order, c.quantity, level);
                walk(c.batchId, level + 1);
            }
        }
        walk(batchId, 1);
        return result;
    }

    /// Where-used (forward tracing): the orders that consumed the batch and the batches they produced,
    /// recursively.
    GenealogyNode[] whereUsed(string batchId) const {
        GenealogyNode[] result;
        bool[string] visited;
        void walk(string id, int level) @safe {
            if (level > maxDepth || id in visited) return;
            visited[id] = true;
            foreach (ref c; consumptions) {
                if (c.batchId != id || c.status != ConsumptionStatus.posted) continue;
                foreach (ref b; batches) {
                    if (b.productionOrderId != c.productionOrderId) continue;
                    result ~= GenealogyNode(b.id, b.batchNumber, b.materialId, c.productionOrderId, c.quantity, level);
                    walk(b.id, level + 1);
                }
            }
        }
        walk(batchId, 1);
        return result;
    }

    private ptrdiff_t find(string id) const {
        foreach (i, ref b; batches)
            if (b.id == id) return i;
        return -1;
    }
}

unittest {
    ProductionConfirmation c1, c2, c3;
    c1.operationId = "OP-10"; c1.yieldQuantity = 40; c1.scrapQuantity = 2;
    c2.operationId = "OP-10"; c2.yieldQuantity = 50;
    c3.operationId = "OP-10"; c3.yieldQuantity = 99; c3.status = ConfirmationStatus.reversed;
    auto t = ProductionLedger.operationTotals([c1, c2, c3], "OP-10");
    assert(t.yield_ == 90 && t.scrap == 2);

    Operation o10, o20, o30;
    o10.operationNumber = "0010"; o10.confirmedQuantity = 90; o10.scrapQuantity = 2;
    o20.operationNumber = "0020"; o20.confirmedQuantity = 85; o20.scrapQuantity = 5;
    o30.operationNumber = "0030"; o30.status = OperationStatus.cancelled; o30.confirmedQuantity = 1;
    auto q = ProductionLedger.orderTotals([o20, o10, o30]);
    assert(q.yield_ == 85 && q.scrap == 7);

    assert(!ProductionLedger.exceedsPlan(100, 90, 15, 10));
    assert(ProductionLedger.exceedsPlan(100, 90, 21, 10));
    assert(!ProductionLedger.exceedsPlan(0, 90, 1000, 0));

    // 480 min shift, 48 min down, 60 units/h ideal → 432 min run, 432 ideal units; 400 made, 380 good.
    auto e = ProductionLedger.oee(480, 48, 60, 400, 380);
    assert(e.availability == 0.9);
    assert(e.performance > 0.925 && e.performance < 0.926);
    assert(e.quality == 0.95);
    assert(e.oee > 0.79 && e.oee < 0.792);

    // Genealogy: flour (B-F) and sugar (B-S) → dough order PO-1 → dough batch B-D → cake order PO-2 → B-C.
    Batch flour, sugar, dough, cake;
    flour.id = "B-F"; flour.batchNumber = "F1"; flour.materialId = "FLOUR";
    sugar.id = "B-S"; sugar.batchNumber = "S1"; sugar.materialId = "SUGAR";
    dough.id = "B-D"; dough.batchNumber = "D1"; dough.materialId = "DOUGH"; dough.productionOrderId = "PO-1";
    cake.id = "B-C"; cake.batchNumber = "C1"; cake.materialId = "CAKE"; cake.productionOrderId = "PO-2";
    MaterialConsumption k1, k2, k3, k4;
    k1.productionOrderId = "PO-1"; k1.batchId = "B-F"; k1.materialId = "FLOUR"; k1.quantity = 10;
    k2.productionOrderId = "PO-1"; k2.batchId = "B-S"; k2.materialId = "SUGAR"; k2.quantity = 2;
    k3.productionOrderId = "PO-2"; k3.batchId = "B-D"; k3.materialId = "DOUGH"; k3.quantity = 12;
    k4.productionOrderId = "PO-2"; k4.batchId = "B-S"; k4.status = ConsumptionStatus.reversed;
    auto g = Genealogy([flour, sugar, dough, cake], [k1, k2, k3, k4]);
    auto from = g.whereFrom("B-C");
    assert(from.length == 3 && from[0].batchId == "B-D" && from[0].level == 1
        && from[1].batchId == "B-F" && from[1].level == 2 && from[2].batchId == "B-S");
    auto used = g.whereUsed("B-F");
    assert(used.length == 2 && used[0].batchId == "B-D" && used[1].batchId == "B-C" && used[1].level == 2);
    assert(g.whereUsed("B-C").length == 0);
}
