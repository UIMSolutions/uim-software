sap.ui.define([
    "uim/bw/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/bw/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    // Tile groups follow the warehouse: modeling, data integration and monitoring, consumption and governance.
    const GROUPS = {
        modelingTiles: ["info-areas", "info-objects", "hierarchies", "adsos", "composite-providers", "open-hub-destinations"],
        integrationTiles: ["data-sources", "transformations", "data-transfer-processes", "process-chains", "data-flows", "run-logs"],
        consumptionTiles: ["queries", "planning-objects", "api-definitions", "analysis-authorizations"]
    };
    // Run logs count failures, all other sets objects that are not active yet (draft or revised).
    const ISSUES = { "run-logs": ["failed"] };
    const PENDING = ["draft", "revised"];

    return BaseController.extend("uim.bw.controller.Launchpad", {
        helpTopic: "launchpad",

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        // --- formatters ----------------------------------------------------------------------------
        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatTenant: function (pattern, name, id) {
            return (pattern || "").replace("{0}", this.formatter.nameAndKey(name, id));
        },

        formatUpdated: function (value) {
            return value ? this.text("launchpad.updated", [this.formatter.relativeTime(value)]) : "";
        },

        statusText: function (v) {
            return this.formatter.enumText(this.getBundle(), "ObjectStatus", v);
        },

        statusState: function (v) {
            return this.formatter.statusState(v, "ObjectStatus");
        },

        runText: function (v) {
            return this.formatter.enumText(this.getBundle(), "RunStatus", v);
        },

        runState: function (v) {
            return this.formatter.statusState(v, "RunStatus");
        },

        scheduleText: function (v) {
            return this.formatter.enumText(this.getBundle(), "ScheduleType", v);
        },

        formatShare: function (count, total) {
            return total > 0 ? Math.round(100 * (count || 0) / total) : 0;
        },

        formatRunsFooter: function (failed) {
            return this.text("kpi.failedRuns", [failed || 0]);
        },

        formatSuccess: function (rate) {
            return this.text("kpi.successFooter", [Math.round(rate === undefined ? 100 : rate)]);
        },

        formatScheduled: function (count) {
            return this.text("kpi.chainsScheduled", [count || 0]);
        },

        formatAvgRun: function (seconds) {
            return this.text("kpi.avgRun", [this.formatter.number(seconds || 0)]);
        },

        formatActiveShare: function (share) {
            return this.text("kpi.activeShare", [Math.round(share || 0)]);
        },

        formatSources: function (systems, apis) {
            return this.text("kpi.sourcesFooter", [systems || 0, apis || 0]);
        },

        formatRunLine: function (records, ms) {
            return this.text("launchpad.runLine", [this.formatter.integer(records || 0), this.formatter.milliseconds(ms || 0)]);
        },

        // --- data ----------------------------------------------------------------------------------
        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("bw/overview");
                const attention = overview.attention || {};
                overview.attentionCount = ATTENTION.filter((a) => a.type !== "Information").reduce((n, a) => n + (attention[a.key] || 0), 0);
                overview.versionTotal = (overview.versions || []).reduce((n, v) => n + v.count, 0);
                this.getModel("overview").setData(overview);
                this._renderAttention(attention);
                this._renderTiles(overview.tiles || []);
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        _renderAttention: function (attention) {
            const box = this.byId("attention");
            box.destroyItems();
            ATTENTION.filter((a) => attention[a.key] > 0).forEach((a) => {
                box.addItem(new MessageStrip({
                    text: this.text("attention." + a.key, [attention[a.key]]),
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
                    const count = (statuses) => statuses.reduce((n, s) => n + (byStatus[s] || 0), 0);
                    const issues = ISSUES[set] ? count(ISSUES[set]) : 0;
                    const footer = ISSUES[set]
                        ? this.text("tile.failed", [issues])
                        : this.text("tile.pending", [count(PENDING)]);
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
                                valueColor: issues > 0 ? "Error" : "Neutral",
                                withMargin: false
                            })
                        })
                    }).addStyleClass("sapUiTinyMarginEnd sapUiTinyMarginBottom"));
                });
            });
        },

        // --- navigation ----------------------------------------------------------------------------
        onRunPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "run-logs", id: encodeURIComponent(id) });
        },

        onNextRunPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "process-chains", id: encodeURIComponent(id) });
        },

        onSourceSystemPress: function (event) {
            const system = event.getSource().getBindingContext("overview").getProperty("sourceSystem");
            this.openFilteredList("data-sources", "", "sourceSystem=" + system);
        },

        onQueryPress: function (event) {
            const name = event.getSource().getBindingContext("overview").getProperty("query");
            this.openFilteredList("queries", "", "technicalName=" + name);
        },

        onOpenChains: function () {
            this.openFilteredList("process-chains", "active");
        },

        onOpenRuns: function () {
            this.openFilteredList("run-logs", "", "runType=processChain");
        },

        onOpenLoads: function () {
            this.openFilteredList("run-logs", "", "runType=dataTransfer");
        },

        onOpenQueries: function () {
            this.openFilteredList("queries", "active");
        },

        onOpenSources: function () {
            this.openFilteredList("data-sources");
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
