sap.ui.define([
    "uim/siem/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/siem/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    // Tile groups follow the material flow: master data → procurement → inventory.
    const GROUPS = {
        masterDataTiles: ["plants", "storage-locations", "materials", "vendors", "purchasing-info-records"],
        procurementTiles: ["purchase-requisitions", "purchase-orders"],
        inventoryTiles: ["goods-receipts", "stock-items"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["converted", "received", "closed", "cancelled", "posted", "reversed"];
    // Statuses that turn the tile number red.
    const CRITICAL = {
        "materials": ["blocked"],
        "vendors": ["blocked"],
        "storage-locations": ["blocked"]
    };
    // Master data counts exceptions instead of "open" objects.
    const ISSUES = {
        "plants": ["inactive"],
        "storage-locations": ["blocked"],
        "materials": ["blocked", "discontinued"],
        "vendors": ["blocked", "archived"],
        "purchasing-info-records": ["expired"],
        "goods-receipts": ["reversed"]
    };

    return BaseController.extend("uim.siem.controller.Launchpad", {
        helpTopic: "launchpad",

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatTitle: function (number, name) {
            return [number, name].filter(Boolean).join(" · ");
        },

        formatDue: function (date, overdue) {
            return date ? this.text(overdue ? "launchpad.overdue" : "launchpad.due", [this.formatter.date(date)]) : "";
        },

        formatOrderStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "PurchaseOrderStatus", status);
        },

        formatOrderState: function (status) {
            return this.formatter.statusState(status, "PurchaseOrderStatus");
        },

        formatReceived: function (received, ordered, unit) {
            return this.formatter.number(received || 0) + " / " + this.formatter.number(ordered || 0) + " " + (unit || "");
        },

        formatReorder: function (stock, reorderPoint, onOrder, unit) {
            const n = (v) => this.formatter.number(v || 0) + " " + (unit || "");
            return this.text("launchpad.reorderDetail", [n(stock), n(reorderPoint), n(onOrder)]);
        },

        formatCoverage: function (stock, reorderPoint) {
            return reorderPoint > 0 ? Math.max(0, Math.min(100, Math.round(100 * (stock || 0) / reorderPoint))) : 100;
        },

        /** "12.300,00 EUR · 840,00 USD" from [{currency, value}]. */
        formatAmounts: function (amounts) {
            return (amounts || []).map((a) => this.formatter.amount(a.value, a.currency)).join(" · ") || "0";
        },

        formatOpenOrderValue: function (amounts) {
            return this.text("launchpad.openOrderValue", [this.formatAmounts(amounts)]);
        },

        formatStockValue: function (amounts) {
            const first = (amounts || [])[0];
            return first ? this.formatter.number(Math.round(first.value)) : "0";
        },

        formatStockCurrency: function (amounts) {
            const first = (amounts || [])[0];
            return first ? first.currency : "";
        },

        formatStockDetail: function (items, amounts) {
            const rest = (amounts || []).slice(1).map((a) => this.formatter.amount(a.value, a.currency));
            return [this.text("launchpad.stockDetail", [items || 0])].concat(rest).join(" · ");
        },

        formatReturns: function (count) {
            return this.text("launchpad.receiptsDetail", [count || 0]);
        },

        formatRequisitions: function (count) {
            return this.text("launchpad.requisitionsOpen", [count || 0]);
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const [overview, materials, vendors] = await Promise.all([
                    this.api.get("siem/overview"),
                    this.api.get("siem/materials", { $top: 500 }).catch(() => ({ resources: [] })),
                    this.api.get("siem/vendors", { $top: 500 }).catch(() => ({ resources: [] }))
                ]);
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.filter((a) => a.type !== "Information").reduce((n, a) => n + (alerts[a.key] || 0), 0);
                const names = (list) => {
                    const map = {};
                    (list.resources || []).forEach((x) => { map[x.id] = x.name; });
                    return map;
                };
                const materialNames = names(materials);
                const vendorNames = names(vendors);
                (overview.deliveries || []).forEach((d) => {
                    d.materialName = materialNames[d.materialId] || d.materialId;
                    d.vendorName = vendorNames[d.vendorId] || d.vendorId;
                });
                this.getModel("overview").setData(overview);
                this._renderAttention(alerts);
                this._renderTiles(overview.tiles || []);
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

        /** Opens a list report, optionally filtered by status (#/purchase-orders?status=created). */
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
                    let footer = "";
                    if (ISSUES[set]) {
                        footer = this.text("tile.issues", [count((s) => ISSUES[set].indexOf(s) >= 0)]);
                    } else if (Object.keys(byStatus).some((s) => s)) {
                        footer = this.text("tile.open", [count((s) => DONE.indexOf(s) < 0)]);
                    }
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
            this.getRouter().navTo("detail", { set: "purchase-orders", id: encodeURIComponent(id) });
        },

        onReorderPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "materials", id: encodeURIComponent(id) });
        },

        onOpenOrders: function () {
            this.openList("purchase-orders", "released");
        },

        onOpenAllOrders: function () {
            this.openList("purchase-orders");
        },

        onOpenReceipts: function () {
            this.openList("goods-receipts");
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
