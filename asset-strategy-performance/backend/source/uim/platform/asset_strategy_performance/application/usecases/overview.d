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
import uim.platform.asset_strategy_performance.application.usecases.asp_operations : AspSources, numberOf;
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
    Attention("blockedProducts", "products", "blocked", "", "Error", "sap-icon://locked"),
    Attention("criticalChanges", "change-requests", "submitted", "priority=critical", "Error", "sap-icon://alert"),
    Attention("qualityIssues", "collaborations", "open", "collaborationType=qualityIssue", "Error", "sap-icon://quality-issue"),
    Attention("overdueChanges", "change-requests", "", "overdue=true", "Warning", "sap-icon://lateness"),
    Attention("overdueCollaborations", "collaborations", "", "overdue=true", "Warning", "sap-icon://pending"),
    Attention("submittedChanges", "change-requests", "submitted", "", "Warning", "sap-icon://request"),
    Attention("approvedChanges", "change-requests", "approved", "", "Information", "sap-icon://accept"),
    Attention("bomsInReview", "boms", "inReview", "", "Information", "sap-icon://tree"),
    Attention("documentsInReview", "documents", "inReview", "", "Information", "sap-icon://document"),
    Attention("productsInReview", "products", "inReview", "", "Information", "sap-icon://product"),
];

/// Product lifecycle cockpit: tile KPIs, situations that need attention, release rate, open changes and their cycle
/// time, decisions pending at the change board, products by type and change hotspots.
class OverviewUseCase {
    private KpiSource[] tiles;
    private AspSources src;
    private IClock clock;

    this(KpiSource[] tiles, AspSources src, IClock clock) {
        this.tiles = tiles;
        this.src = src;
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

        auto products = src.products.findAll(tenant);
        auto changes = src.changes.findAll(tenant);
        auto collaborations = src.collaborations.findAll(tenant);
        auto alive = products.filter!((ref p) => p.status != ProductStatus.obsolete).array;
        auto open = changes.filter!((ref c) => AspEngine.isOpen(c.status)).array;

        // Cycle time of implemented changes: created → implemented.
        double cycleSum = 0;
        long cycleCount;
        foreach (ref c; changes) {
            immutable days = AspEngine.daysBetween(c.createdAt, c.implementedAt);
            if (days.isNaN || days < 0) continue;
            cycleSum += days;
            cycleCount++;
        }

        long objectsInReview;
        static foreach (T; ReleasableObjects)
            objectsInReview += src.of!T.findAll(tenant).count!((ref x) => x.status == ReleaseStatus.inReview);

        auto metrics = Json.emptyObject;
        metrics["products"] = cast(long) alive.length;
        metrics["releasedProducts"] = cast(long) alive.count!((ref p) => AspEngine.usable(p.status));
        metrics["releaseRate"] = alive.length ? 100.0 * alive.count!((ref p) => AspEngine.usable(p.status)) / alive.length : 0.0;
        metrics["inDesign"] = cast(long) alive.count!((ref p) => p.status == ProductStatus.inDesign);
        metrics["openChanges"] = cast(long) open.length;
        metrics["criticalChanges"] = cast(long) open.count!((ref c) => c.priority >= Priority.high);
        metrics["implementedChanges"] = cycleCount;
        metrics["averageCycleDays"] = cycleCount ? cycleSum / cycleCount : 0.0;
        metrics["openCollaborations"] = cast(long) collaborations.count!((ref k) => AspEngine.isOpen(k.status));
        metrics["objectsInReview"] = objectsInReview;
        metrics["documents"] = cast(long) src.documents.findAll(tenant).length;

        auto types = Json.emptyArray;
        foreach (t; EnumMembers!ProductType)
            types ~= Json(["productType": Json(t.to!string), "count": Json(cast(long) alive.count!((ref p) => p.productType == t))]);

        // Decisions pending at the change board, oldest first.
        auto pending = Json[].init;
        void addPending(string set, string id, string number, string name, string status, string since, string priority) @safe {
            auto j = Json.emptyObject;
            j["entitySet"] = set;
            j["id"] = id;
            j["number"] = number;
            j["name"] = name;
            j["status"] = status;
            j["since"] = since;
            j["priority"] = priority;
            immutable t = isoToUnix(since);
            j["waitingDays"] = t == long.min ? 0L : (now - t) / 86_400;
            pending ~= j;
        }
        foreach (ref c; open)
            if (c.status == ChangeStatus.submitted || c.status == ChangeStatus.inReview)
                addPending(ChangeRequest.entitySet, c.id, c.changeNumber, c.name, c.status.to!string, c.modifiedAt, c.priority.to!string);
        foreach (ref p; alive)
            if (p.status == ProductStatus.inReview)
                addPending(Product.entitySet, p.id, p.productNumber, p.name, p.status.to!string, p.modifiedAt, "");
        static foreach (T; ReleasableObjects)
            foreach (x; src.of!T.findAll(tenant))
                if (x.status == ReleaseStatus.inReview)
                    addPending(T.entitySet, x.id, numberOf(x), x.name, x.status.to!string, x.modifiedAt, "");
        pending.sort!((a, b) @trusted => a["since"].get!string < b["since"].get!string);
        auto approvals = Json.emptyArray;
        foreach (j; pending.length > 8 ? pending[0 .. 8] : pending) approvals ~= j;

        // Products with the most open changes.
        auto hot = alive.filter!((ref p) => p.openChanges > 0).array;
        hot.sort!((a, b) => a.openChanges != b.openChanges ? a.openChanges > b.openChanges : a.productNumber < b.productNumber);
        auto hotspots = Json.emptyArray;
        foreach (ref p; hot.length > 5 ? hot[0 .. 5] : hot)
            hotspots ~= Json(["productId": Json(p.id), "productNumber": Json(p.productNumber), "name": Json(p.name),
                "openChanges": Json(p.openChanges), "status": Json(p.status.to!string)]);

        auto attention = Json.emptyObject;
        attention["blockedProducts"] = cast(long) alive.count!((ref p) => p.status == ProductStatus.blocked);
        attention["criticalChanges"] = cast(long) changes.count!((ref c) => c.status == ChangeStatus.submitted && c.priority == Priority.critical);
        attention["qualityIssues"] = cast(long) collaborations.count!((ref k) => k.status == CollaborationStatus.open
            && k.collaborationType == CollaborationType.qualityIssue);
        attention["overdueChanges"] = cast(long) changes.count!((ref c) => c.overdue);
        attention["overdueCollaborations"] = cast(long) collaborations.count!((ref k) => k.overdue);
        attention["submittedChanges"] = cast(long) changes.count!((ref c) => c.status == ChangeStatus.submitted);
        attention["approvedChanges"] = cast(long) changes.count!((ref c) => c.status == ChangeStatus.approved);
        attention["bomsInReview"] = cast(long) src.boms.findAll(tenant).count!((ref b) => b.status == ReleaseStatus.inReview);
        attention["documentsInReview"] = cast(long) src.documents.findAll(tenant).count!((ref d) => d.status == ReleaseStatus.inReview);
        attention["productsInReview"] = cast(long) alive.count!((ref p) => p.status == ProductStatus.inReview);

        auto j = Json.emptyObject;
        j["tiles"] = tileArr;
        j["alerts"] = attention;
        j["metrics"] = metrics;
        j["types"] = types;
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
