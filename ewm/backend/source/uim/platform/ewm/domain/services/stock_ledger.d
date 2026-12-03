/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.ewm.domain.services.stock_ledger;

import std.algorithm : canFind, min, sort;
import uim.platform.ewm.domain.entities;
import uim.platform.ewm.domain.enumerations;

@safe:

/// Quantity change of a product in one storage bin.
struct StockMove {
    string binId;
    double delta;
}

/// One bin and quantity proposed by the stock removal strategy.
struct RemovalProposal {
    string binId;
    string batch;
    double quantity;
}

/// Stock ledger (pure domain service): stock movements of warehouse tasks, availability, bin capacity
/// and the putaway / stock removal strategies.
struct StockLedger {
    /// Movements posted by confirming a task: removal from the source bin, receipt in the destination bin.
    /// A putaway without source comes from outside the bin structure (goods receipt from the door).
    static StockMove[] movesOf(const ref WarehouseTask t) pure nothrow {
        immutable qty = t.confirmedQuantity > 0 ? t.confirmedQuantity : t.quantity;
        StockMove[] moves;
        final switch (t.processType) {
        case ProcessType.putaway:
            if (t.sourceBinId.length) moves ~= StockMove(t.sourceBinId, -qty);
            moves ~= StockMove(t.destinationBinId, qty);
            break;
        case ProcessType.picking:
            moves ~= StockMove(t.sourceBinId, -qty);
            if (t.destinationBinId.length) moves ~= StockMove(t.destinationBinId, qty);
            break;
        case ProcessType.replenishment, ProcessType.internalMove:
            moves ~= StockMove(t.sourceBinId, -qty);
            moves ~= StockMove(t.destinationBinId, qty);
            break;
        }
        return moves;
    }

    /// Unrestricted quantity of a product (and batch, if given) in a bin.
    static double available(const(StockItem)[] stock, string binId, string productId, string batch = null) pure nothrow {
        double sum = 0;
        foreach (ref s; stock)
            if (s.storageBinId == binId && s.productId == productId && s.status == StockStatus.unrestricted
                    && (!batch.length || s.batch == batch))
                sum += s.quantity;
        return sum;
    }

    /// Total quantity (all products and stock types) in a bin.
    static double binQuantity(const(StockItem)[] stock, string binId) pure nothrow {
        double sum = 0;
        foreach (ref s; stock)
            if (s.storageBinId == binId) sum += s.quantity;
        return sum;
    }

    /// True if the bin accepts the additional quantity (maxQuantity 0 = unlimited).
    static bool fits(const ref StorageBin bin, double current, double add) pure nothrow {
        return bin.maxQuantity <= 0 || current + add <= bin.maxQuantity;
    }

    /// Putaway is allowed into a bin that is neither blocked for putaway nor inactive.
    static bool putawayAllowed(const ref StorageBin bin) pure nothrow {
        return bin.status == BinStatus.available || bin.status == BinStatus.blockedRemoval;
    }

    /// Stock removal is allowed from a bin that is neither blocked for removal nor inactive.
    static bool removalAllowed(const ref StorageBin bin) pure nothrow {
        return bin.status == BinStatus.available || bin.status == BinStatus.blockedPutaway;
    }

    /// Putaway strategy: a storage bin of the warehouse for the product and quantity, or "" if none fits.
    /// Candidates are rack, bulk and fixed bins that accept putaway, restricted to the product's preferred
    /// storage type if one is maintained. Bins that already hold the product are preferred (consolidation),
    /// then empty bins, each in bin code order.
    static string putawayBin(const(StorageBin)[] bins, const(StockItem)[] stock, const ref Product product,
        string warehouseId, double quantity) pure {
        const(StorageBin)[] candidates;
        foreach (ref b; bins) {
            if (b.warehouseId != warehouseId || !putawayAllowed(b)) continue;
            if (![BinCategory.rack, BinCategory.bulk, BinCategory.fixedBin].canFind(b.category)) continue;
            if (product.putawayStorageType.length && b.storageType != product.putawayStorageType) continue;
            if (!fits(b, binQuantity(stock, b.id), quantity)) continue;
            candidates ~= b;
        }
        auto sorted = candidates.dup;
        sorted.sort!((a, b) => a.binCode < b.binCode);
        foreach (ref b; sorted)
            if (holds(stock, b.id, product.id)) return b.id;
        foreach (ref b; sorted)
            if (binQuantity(stock, b.id) == 0) return b.id;
        return "";
    }

    /// Stock removal strategy (FIFO): unrestricted quants of the product in bins that allow removal,
    /// oldest goods receipt first, until the quantity is covered. Staging and door bins are skipped.
    static RemovalProposal[] removalProposals(const(StorageBin)[] bins, const(StockItem)[] stock, string productId,
        string warehouseId, double quantity) pure {
        bool usable(string binId) {
            foreach (ref b; bins)
                if (b.id == binId)
                    return b.warehouseId == warehouseId && removalAllowed(b)
                        && b.category != BinCategory.staging && b.category != BinCategory.door;
            return false;
        }

        const(StockItem)[] quants;
        foreach (ref s; stock)
            if (s.productId == productId && s.status == StockStatus.unrestricted && s.quantity > 0 && usable(s.storageBinId))
                quants ~= s;
        auto sorted = quants.dup;
        sorted.sort!((a, b) => a.goodsReceiptDate != b.goodsReceiptDate
            ? a.goodsReceiptDate < b.goodsReceiptDate : a.storageBinId < b.storageBinId);

        RemovalProposal[] result;
        double open = quantity;
        foreach (ref q; sorted) {
            if (open <= 0) break;
            immutable take = min(open, q.quantity);
            result ~= RemovalProposal(q.storageBinId, q.batch, take);
            open -= take;
        }
        return result;
    }

    private static bool holds(const(StockItem)[] stock, string binId, string productId) pure nothrow {
        foreach (ref s; stock)
            if (s.storageBinId == binId && s.productId == productId && s.quantity > 0) return true;
        return false;
    }
}

unittest {
    WarehouseTask t;
    t.processType = ProcessType.internalMove;
    t.sourceBinId = "A";
    t.destinationBinId = "B";
    t.quantity = 5;
    assert(StockLedger.movesOf(t) == [StockMove("A", -5), StockMove("B", 5)]);
    t.processType = ProcessType.putaway;
    t.sourceBinId = "";
    t.confirmedQuantity = 4;
    assert(StockLedger.movesOf(t) == [StockMove("B", 4)]);

    StorageBin a, b, c, door;
    a.id = "A"; a.binCode = "01"; a.warehouseId = "W"; a.maxQuantity = 10;
    b.id = "B"; b.binCode = "02"; b.warehouseId = "W";
    c.id = "C"; c.binCode = "00"; c.warehouseId = "W"; c.status = BinStatus.blockedPutaway;
    door.id = "D"; door.binCode = "GR"; door.warehouseId = "W"; door.category = BinCategory.door;

    StockItem s1, s2, s3;
    s1.storageBinId = "A"; s1.productId = "P"; s1.quantity = 8; s1.goodsReceiptDate = "2026-11-01";
    s2.storageBinId = "C"; s2.productId = "P"; s2.quantity = 3; s2.goodsReceiptDate = "2026-10-01";
    s3.storageBinId = "D"; s3.productId = "P"; s3.quantity = 50; s3.goodsReceiptDate = "2026-09-01";
    auto stock = [s1, s2, s3];
    assert(StockLedger.available(stock, "A", "P") == 8);

    Product p;
    p.id = "P";
    // A holds P but has room for 2 only; C is blocked for putaway → empty bin B.
    assert(StockLedger.putawayBin([a, b, c, door], stock, p, "W", 5) == "B");
    assert(StockLedger.putawayBin([a, b, c, door], stock, p, "W", 2) == "A");
    p.putawayStorageType = "0020";
    assert(StockLedger.putawayBin([a, b, c, door], stock, p, "W", 1) == "");

    // FIFO: C (October) before A (November); the door bin is not a removal source.
    auto proposals = StockLedger.removalProposals([a, b, c, door], stock, "P", "W", 6);
    assert(proposals.length == 2 && proposals[0].binId == "C" && proposals[0].quantity == 3
        && proposals[1].binId == "A" && proposals[1].quantity == 3);
}
