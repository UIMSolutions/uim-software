sap.ui.define([
    "uim/mes/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/mes/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    // Tile groups follow the shop floor: master data → execution → quality and traceability.
    const GROUPS = {
        masterDataTiles: ["work-centers", "materials"],
        executionTiles: ["production-orders", "operations", "production-confirmations", "downtime-events"],
        qualityTiles: ["quality-inspections", "nonconformances", "batches", "material-consumptions"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["completed", "closed", "cancelled", "posted", "reversed", "accepted", "rejected", "consumed", "released"];
    // Statuses that turn the tile number red.
    const CRITICAL = {
        "work-centers": ["blocked"],
        "production-orders": ["onHold"],
        "nonconformances": ["open"],
        "batches": ["blocked"],
        "downtime-events": ["open"]
    };
    // Master data and postings count exceptions instead of "open" objects.
    const ISSUES = {
        "work-centers": ["maintenance", "blocked"],
        "materials": ["blocked"],
        "production-confirmations": ["reversed"],
        "material-consumptions": ["reversed"],
        "batches": ["qualityHold", "blocked"]
    };

    return BaseController.extend("uim.mes.controller.Launchpad", {
        helpTopic: "launchpad",
        ATTENTION: ATTENTION,

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatOrderTitle: function (number, material) {
            return [number, material].filter(Boolean).join(" · ");
        },

        formatDue: function (date) {
            return date ? this.text("launchpad.due", [this.formatter.date(date)]) : "";
        },

        formatOrderStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "OrderStatus", status);
        },

        formatGateText: function (ready) {
            return this.text(ready ? "gate.ready" : "gate.blocked");
        },

        formatQuantity: function (confirmed, planned, unit) {
            return this.formatter.number(confirmed || 0) + " / " + this.formatter.number(planned || 0) + " " + (unit || "");
        },

        formatOutput: function (yieldToday, scrap) {
            return this.text("launchpad.outputDetail", [this.formatter.number(yieldToday || 0), this.formatter.number(scrap || 0)]);
        },

        formatOeeDetail: function (availability, performance, quality) {
            return this.text("launchpad.oeeDetail", [Math.round(availability || 0), Math.round(performance || 0), Math.round(quality || 0)]);
        },

        formatOrderState: function (status) {
            return this.formatter.statusState(status, "OrderStatus");
        },

        formatCompleted: function (count) {
            return this.text("launchpad.completedToday", [count || 0]);
        },

        formatDowntime: function (minutes) {
            return this.text("launchpad.downtimeDetail", [this.formatter.number(Math.round(minutes || 0))]);
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("mes/overview");
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.reduce((n, a) => n + (alerts[a.key] || 0), 0);
                const materials = await this.api.get("mes/materials?$top=500").catch(() => ({ resources: [] }));
                const names = {};
                (materials.resources || []).forEach((m) => { names[m.id] = m.name; });
                (overview.orders || []).forEach((o) => { o.materialName = names[o.materialId] || o.materialId; });
                this.getModel("overview").setData(overview);
                this._renderAttention(alerts);
                this._renderTiles(overview.tiles);
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        _renderAttention: function (alerts) {
            const box = this.byId("attention");
            box.destroyItems();
            ATTENTION.filter((a) => alerts[a.key] > 0).forEach((a) => {
                box.addItem(new MessageStrip({
                    text: this.text("alerts." + a.key, [alerts[a.key]]),
                    type: a.type,
                    showIcon: true,
                    link: new Link({ text: this.text("common.show"), press: () => this.openList(a.set, a.status) })
                }).addStyleClass("sapUiTinyMarginBottom"));
            });
        },

        /** Opens a list report, optionally filtered by status (#/tasks?status=blocked). */
        openList: function (set, status) {
            this.getRouter().navTo("list", status ? { set: set, "?query": { status: status } } : { set: set });
        },

        _renderTiles: function (tiles) {
            const bySet = {};
            tiles.forEach((t) => { bySet[t.entitySet] = t; });
            Object.keys(GROUPS).forEach((boxId) => {
                const box = this.byId(boxId);
                box.destroyItems();
                GROUPS[boxId].forEach((set) => {
                    const tile = bySet[set];
                    if (!tile) {
                        return;
                    }
                    const byStatus = tile.byStatus || {};
                    const count = (statuses) => Object.keys(byStatus).filter((s) => statuses(s)).reduce((n, s) => n + byStatus[s], 0);
                    const footer = ISSUES[set]
                        ? this.text("tile.issues", [count((s) => ISSUES[set].indexOf(s) >= 0)])
                        : this.text("tile.open", [count((s) => DONE.indexOf(s) < 0)]);
                    const critical = count((s) => (CRITICAL[set] || []).indexOf(s) >= 0);
                    box.addItem(new GenericTile({
                        header: this.setTitle(set),
                        subheader: this.text("entity." + set + ".description"),
                        tooltip: this.setTitle(set),
                        press: () => this.openList(set),
                        tileContent: new TileContent({
                            footer: footer,
                            unit: this.text("tile.total"),
                            content: new NumericContent({
                                value: String(tile.total),
                                icon: tile.icon,
                                valueColor: critical > 0 ? "Error" : "Neutral",
                                withMargin: false
                            })
                        })
                    }).addStyleClass("sapUiTinyMarginEnd sapUiTinyMarginBottom"));
                });
            });
        },

        onOrderPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "production-orders", id: encodeURIComponent(id) });
        },

        onOpenOrders: function () {
            this.openList("production-orders", "inProcess");
        },

        onOpenConfirmations: function () {
            this.openList("production-confirmations");
        },

        onOpenDowntimes: function () {
            this.openList("downtime-events");
        },

        onOpenWorkCenters: function () {
            this.openList("work-centers");
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
