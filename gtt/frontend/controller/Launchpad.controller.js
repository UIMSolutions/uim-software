sap.ui.define([
    "uim/gtt/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/gtt/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    const GROUPS = {
        trackingTiles: ["shipments", "deliveries", "tracked-processes", "tracking-events"],
        orderTiles: ["purchase-orders", "sales-orders", "locations", "tracking-models"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = {
        shipments: ["delivered", "completed", "cancelled"],
        deliveries: ["received", "confirmed", "cancelled"],
        "tracked-processes": ["completed", "cancelled"],
        "purchase-orders": ["received", "invoiced", "cancelled"],
        "sales-orders": ["delivered", "cancelled"]
    };
    // Tiles that count something else than open objects: status → footer text.
    const ISSUES = {
        "tracking-events": ["error", "tile.unmatched"],
        "tracking-models": ["draft", "tile.drafts"]
    };

    return BaseController.extend("uim.gtt.controller.Launchpad", {
        helpTopic: "launchpad",

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        // --- formatters ----------------------------------------------------------------------------
        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatPattern: function (pattern, value) {
            return (pattern || "").replace("{0}", value === undefined ? "" : value);
        },

        formatTenant: function (pattern, name, id) {
            return (pattern || "").replace("{0}", this.formatter.nameAndKey(name, id));
        },

        formatUpdated: function (value) {
            return value ? this.text("launchpad.updated", [this.formatter.relativeTime(value)]) : "";
        },

        formatShare: function (count, total) {
            return total > 0 ? Math.round(100 * (count || 0) / total) : 0;
        },

        modeText: function (v) {
            return this.formatter.enumText(this.getBundle(), "TransportMode", v);
        },

        shipmentStatusText: function (v) {
            return this.formatter.enumText(this.getBundle(), "ShipmentStatus", v);
        },

        shipmentStatusState: function (v) {
            return this.formatter.statusState(v, "ShipmentStatus");
        },

        formatPlanned: function (pattern, value) {
            return value ? this.formatPattern(pattern, this.formatter.dateTime(value)) : "";
        },

        formatRounded: function (pattern, value) {
            return this.formatPattern(pattern, Math.round(value || 0));
        },

        // --- data ----------------------------------------------------------------------------------
        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("gtt/overview");
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.filter((a) => a.type !== "Information").reduce((n, a) => n + (alerts[a.key] || 0), 0);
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
                    customIcon: a.icon,
                    link: new Link({ text: this.text("common.show"), press: () => this.openFilteredList(a.set, a.status, a.filter) })
                }).addStyleClass("sapUiTinyMarginBottom"));
            });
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
                    const exceptions = count((s) => s === "exception" || s === "error");
                    let footer = "";
                    if (ISSUES[set]) footer = this.text(ISSUES[set][1], [byStatus[ISSUES[set][0]] || 0]);
                    else if (DONE[set] && exceptions) footer = this.text("tile.exceptions", [exceptions]);
                    else if (DONE[set]) footer = this.text("tile.open", [count((s) => DONE[set].indexOf(s) < 0)]);
                    box.addItem(new GenericTile({
                        header: this.setTitle(set),
                        subheader: this.text("entity." + set + ".description"),
                        tooltip: this.setTitle(set),
                        press: () => this.openFilteredList(set),
                        tileContent: new TileContent({
                            footer: footer,
                            unit: this.text("tile.total"),
                            content: new NumericContent({
                                value: String(tile.total),
                                icon: tile.icon,
                                valueColor: exceptions > 0 ? "Error" : "Neutral",
                                withMargin: false
                            })
                        })
                    }).addStyleClass("sapUiTinyMarginEnd sapUiTinyMarginBottom"));
                });
            });
        },

        // --- navigation ----------------------------------------------------------------------------
        onArrivalPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "shipments", id: encodeURIComponent(id) });
        },

        onModePress: function (event) {
            this.openFilteredList("shipments", "", "transportMode=" + event.getSource().getBindingContext("overview").getProperty("transportMode"));
        },

        onCarrierPress: function (event) {
            const carrier = event.getSource().getBindingContext("overview").getProperty("carrierName");
            this.getRouter().navTo("list", { set: "shipments", "?query": { search: carrier } });
        },

        onOpenShipments: function () {
            this.openFilteredList("shipments");
        },

        onOpenDeliveries: function () {
            this.openFilteredList("deliveries");
        },

        onOpenProcesses: function () {
            this.openFilteredList("tracked-processes");
        },

        onOpenEvents: function () {
            this.openFilteredList("tracking-events");
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenRoles: function () {
            this.getRouter().navTo("users", { tab: "roles" });
        },

        onOpenTenants: function () {
            this.getRouter().navTo("tenants");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
