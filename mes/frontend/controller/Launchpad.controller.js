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

    // Tile groups follow the warehouse: structure & master data → inbound / outbound processes → execution & inventory.
    const GROUPS = {
        structureTiles: ["warehouses", "storage-bins", "products", "stock-items"],
        processTiles: ["inbound-deliveries", "outbound-deliveries", "handling-units"],
        executionTiles: ["warehouse-tasks", "resources", "physical-inventories"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["closed", "discontinued", "shipped", "putawayCompleted", "goodsIssued", "cancelled", "confirmed", "posted"];
    // Statuses that turn the tile number red.
    const CRITICAL = {
        "warehouses": ["blocked"],
        "storage-bins": ["blocked"],
        "stock-items": ["blocked"],
        "resources": ["offline", "maintenance"]
    };
    // Master data tiles count exceptions (blocked / restricted) instead of "open" objects.
    const ISSUES = {
        "storage-bins": ["blockedPutaway", "blockedRemoval", "blocked", "inactive"],
        "stock-items": ["qualityInspection", "blocked"],
        "products": ["blocked"],
        "resources": ["offline", "maintenance"]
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

        formatDeliveryTitle: function (number, customer) {
            return [number, customer].filter(Boolean).join(" · ");
        },

        formatDue: function (date) {
            return date ? this.text("launchpad.due", [this.formatter.date(date)]) : "";
        },

        formatDeliveryStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "OutboundStatus", status);
        },

        formatGateText: function (ready) {
            return this.text(ready ? "gate.ready" : "gate.blocked");
        },

        formatOccupancyDetail: function (occupied, total) {
            return this.text("launchpad.occupancyDetail", [occupied || 0, total || 0]);
        },

        formatOpenTasks: function (open) {
            return this.text("launchpad.openTasks", [open || 0]);
        },

        formatQuants: function (quants) {
            return this.text("launchpad.quants", [quants || 0]);
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("mes/overview");
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.reduce((n, a) => n + (alerts[a.key] || 0), 0);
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

        onDeliveryPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "outbound-deliveries", id: encodeURIComponent(id) });
        },

        onOpenBins: function () {
            this.openList("storage-bins");
        },

        onOpenTasks: function () {
            this.openList("warehouse-tasks");
        },

        onOpenStock: function () {
            this.openList("stock-items");
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
