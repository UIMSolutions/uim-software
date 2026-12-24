sap.ui.define([
    "uim/ps/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/ps/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    const GROUPS = {
        structureTiles: ["projects", "wbs-elements", "network-activities", "milestones"],
        controllingTiles: ["costs", "budgets"]
    };
    // Statuses that count as "open" on a tile footer.
    const OPEN = {
        projects: ["created", "released"], "wbs-elements": ["created", "released"], "network-activities": ["created", "released"],
        budgets: ["planned", "approved"]
    };
    const ENUM_OF_SET = { projects: "ProjectStatus", budgets: "BudgetStatus" };

    return BaseController.extend("uim.ps.controller.Launchpad", {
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

        enumText: function (enumName, value) {
            return this.formatter.enumText(this.getBundle(), enumName, value);
        },

        enumState: function (enumName, value) {
            return this.formatter.statusState(value, enumName);
        },

        approvalStatusText: function (status, set) {
            return this.formatter.enumText(this.getBundle(), ENUM_OF_SET[set], status);
        },

        approvalStatusState: function (status, set) {
            return this.formatter.statusState(status, ENUM_OF_SET[set]);
        },

        formatFinance: function (key, value, currency) {
            return this.text(key, [this.formatter.amount(value, currency)]);
        },

        formatUsage: function (value) {
            return this.formatter.number(value) + " %";
        },

        /** "P-1000 · 45,000.00 EUR" */
        formatMilestone: function (project, billingAmount, currency) {
            return [project, billingAmount > 0 ? this.formatter.amount(billingAmount, currency) : ""].filter(Boolean).join(" \u00b7 ");
        },

        formatWaiting: function (pattern, days, set) {
            return this.setTitle(set, false) + " \u00b7 " + this.formatPattern(pattern, days || 0);
        },

        waitingState: function (days) {
            return days > 7 ? "Error" : (days > 3 ? "Warning" : "None");
        },

        // --- data ----------------------------------------------------------------------------------
        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("ps/overview");
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.filter((a) => a.type !== "Information").reduce((n, a) => n + (alerts[a.key] || 0), 0);
                overview.averageProgressText = this.formatter.percent((overview.metrics || {}).averageProgress);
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
                    const footer = OPEN[set] ? this.text(set === "budgets" ? "tile.pending" : "tile.open", [count((s) => OPEN[set].indexOf(s) >= 0)]) : "";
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
                                valueColor: "Neutral",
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
            const id = event.getSource().getBindingContext("overview").getProperty("projectId");
            this.getRouter().navTo("detail", { set: "projects", id: encodeURIComponent(id) });
        },

        onStatusPress: function (event) {
            this.openFilteredList("projects", event.getSource().getBindingContext("overview").getProperty("status"));
        },

        onOpenProjects: function () {
            this.openFilteredList("projects");
        },

        onOpenOverdueProjects: function () {
            this.openFilteredList("projects", "", "overdue=true");
        },

        onOpenActivities: function () {
            this.openFilteredList("network-activities");
        },

        onOpenMilestones: function () {
            this.openFilteredList("milestones", "", "isReached=false");
        },

        onOpenExceeded: function () {
            this.openFilteredList("projects", "", "budgetHealth=exceeded");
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
