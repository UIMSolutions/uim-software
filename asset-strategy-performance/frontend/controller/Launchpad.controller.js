sap.ui.define([
    "uim/asp/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/asp/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    const GROUPS = {
        engineeringTiles: ["products", "product-structures", "boms", "specifications", "recipes", "documents"],
        changeTiles: ["change-requests", "collaborations"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = {
        "change-requests": ["implemented", "closed", "rejected", "cancelled"],
        collaborations: ["resolved", "closed", "cancelled"]
    };
    // Statuses that need attention on a tile (value color "Error").
    const CRITICAL = ["blocked"];
    // Objects with a release lifecycle: the footer counts those in review.
    const IN_REVIEW = ["products", "product-structures", "boms", "specifications", "recipes", "documents"];
    const ENUM_OF_SET = {
        products: "ProductStatus", "change-requests": "ChangeStatus", collaborations: "CollaborationStatus"
    };

    return BaseController.extend("uim.asp.controller.Launchpad", {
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

        typeText: function (v) {
            return this.formatter.enumText(this.getBundle(), "ProductType", v);
        },

        approvalStatusText: function (status, set) {
            return this.formatter.enumText(this.getBundle(), ENUM_OF_SET[set] || "ReleaseStatus", status);
        },

        approvalStatusState: function (status, set) {
            return this.formatter.statusState(status, ENUM_OF_SET[set] || "ReleaseStatus");
        },

        productStatusText: function (v) {
            return this.formatter.enumText(this.getBundle(), "ProductStatus", v);
        },

        productStatusState: function (v) {
            return this.formatter.statusState(v, "ProductStatus");
        },

        formatWaiting: function (pattern, days, set) {
            return this.setTitle(set, false) + " \u00b7 " + this.formatPattern(pattern, days || 0);
        },

        waitingState: function (days) {
            return days > 7 ? "Error" : (days > 3 ? "Warning" : "None");
        },

        formatRounded: function (pattern, value) {
            return this.formatPattern(pattern, Math.round(value || 0));
        },

        // --- data ----------------------------------------------------------------------------------
        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("asp/overview");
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
                    const critical = count((s) => CRITICAL.indexOf(s) >= 0);
                    let footer = "";
                    if (critical) footer = this.text("tile.blocked", [critical]);
                    else if (DONE[set]) footer = this.text("tile.open", [count((s) => DONE[set].indexOf(s) < 0)]);
                    else if (IN_REVIEW.indexOf(set) >= 0) footer = this.text("tile.inReview", [byStatus.inReview || 0]);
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
                                valueColor: critical > 0 ? "Error" : "Neutral",
                                withMargin: false
                            })
                        })
                    }).addStyleClass("sapUiTinyMarginEnd sapUiTinyMarginBottom"));
                });
            });
        },

        // --- navigation ----------------------------------------------------------------------------
        onApprovalPress: function (event) {
            const row = event.getSource().getBindingContext("overview").getObject();
            this.getRouter().navTo("detail", { set: row.entitySet, id: encodeURIComponent(row.id) });
        },

        onHotspotPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("productId");
            this.getRouter().navTo("detail", { set: "products", id: encodeURIComponent(id) });
        },

        onTypePress: function (event) {
            this.openFilteredList("products", "", "productType=" + event.getSource().getBindingContext("overview").getProperty("productType"));
        },

        onOpenProducts: function () {
            this.openFilteredList("products");
        },

        onOpenReleased: function () {
            this.openFilteredList("products", "released");
        },

        onOpenChanges: function () {
            this.openFilteredList("change-requests");
        },

        onOpenCollaborations: function () {
            this.openFilteredList("collaborations");
        },

        onOpenDocuments: function () {
            this.openFilteredList("documents");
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
