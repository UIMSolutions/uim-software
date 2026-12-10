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

    // Tile groups follow the SOC workflow: detection & response, then detection content and inventory.
    const GROUPS = {
        responseTiles: ["incidents", "alerts", "security-events"],
        detectionTiles: ["correlation-rules", "threat-indicators", "assets"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["resolved", "falsePositive", "closed", "archived", "suppressed", "retired", "disabled", "revoked", "expired", "decommissioned"];
    // Statuses that turn the tile number red.
    const CRITICAL = {
        alerts: ["open"],
        incidents: ["open"]
    };
    // Master data counts exceptions instead of "open" objects.
    const ISSUES = {
        "correlation-rules": ["draft", "testing"],
        "assets": ["maintenance"]
    };

    return BaseController.extend("uim.siem.controller.Launchpad", {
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

        severityText: function (v) {
            return this.formatter.enumText(this.getBundle(), "Severity", v);
        },

        severityState: function (v) {
            return this.formatter.statusState(v, "Severity");
        },

        formatShare: function (count, total) {
            return total > 0 ? Math.round(100 * (count || 0) / total) : 0;
        },

        formatAlerts24h: function (n) {
            return this.text("kpi.alerts24h", [n || 0]);
        },

        formatSla: function (rate) {
            return this.text("kpi.slaFooter", [Math.round(rate === undefined ? 100 : rate)]);
        },

        formatMttr: function (hours) {
            return this.text("kpi.mttr", [this.formatter.number(hours || 0)]);
        },

        formatFalsePositives: function (rate) {
            return this.text("kpi.falsePositives", [Math.round(rate || 0)]);
        },

        formatCoverage: function (indicators, assets) {
            return this.text("kpi.coverageFooter", [indicators || 0, assets || 0]);
        },

        // --- data ----------------------------------------------------------------------------------
        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("siem/overview");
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
                    const footer = ISSUES[set]
                        ? this.text("tile.issues", [count((s) => ISSUES[set].indexOf(s) >= 0)])
                        : this.text("tile.open", [count((s) => DONE.indexOf(s) < 0)]);
                    const critical = count((s) => (CRITICAL[set] || []).indexOf(s) >= 0);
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
        onSeverityPress: function (event) {
            const severity = event.getSource().getBindingContext("overview").getProperty("severity");
            this.openFilteredList("alerts", "", "severity=" + severity);
        },

        onAlertPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "alerts", id: encodeURIComponent(id) });
        },

        onSourcePress: function (event) {
            const ip = event.getSource().getBindingContext("overview").getProperty("sourceIp");
            this.openFilteredList("alerts", "", "sourceIp=" + ip);
        },

        onTacticPress: function (event) {
            const tactic = event.getSource().getBindingContext("overview").getProperty("tactic");
            this.getRouter().navTo("list", { set: "alerts", "?query": { search: tactic } });
        },

        onOpenAlerts: function () {
            this.openFilteredList("alerts", "open");
        },

        onOpenIncidents: function () {
            this.openFilteredList("incidents");
        },

        onOpenEvents: function () {
            this.openFilteredList("security-events");
        },

        onOpenRules: function () {
            this.openFilteredList("correlation-rules", "enabled");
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
