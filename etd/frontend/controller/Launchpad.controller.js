sap.ui.define([
    "uim/etd/controller/BaseController",
    "uim/etd/model/attention",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link"
], function (BaseController, ATTENTION, GenericTile, TileContent, NumericContent, MessageStrip, Link) {
    "use strict";

    // Tile groups follow the security operations flow: respond → detect → collect.
    const GROUPS = {
        respondTiles: ["incidents", "alerts"],
        detectTiles: ["detection-rules", "threat-indicators"],
        collectTiles: ["security-events", "log-sources"]
    };
    // Tile footer per entity set: which statuses are counted and how the count is labelled.
    const FOOTER = {
        incidents: { key: "tile.open", statuses: ["open", "triaged", "investigating", "contained", "eradicated", "recovered"] },
        alerts: { key: "tile.open", statuses: ["open", "investigating"] },
        "detection-rules": { key: "tile.active", statuses: ["active"] },
        "threat-indicators": { key: "tile.active", statuses: ["active"] },
        "security-events": { key: "tile.uncorrelated", statuses: ["received"] },
        "log-sources": { key: "tile.issues", statuses: ["silent", "error"] }
    };
    // Statuses that turn the tile number red.
    const CRITICAL = { incidents: ["open"], alerts: ["open"], "log-sources": ["silent", "error"] };
    const SEVERITY_STATE = { low: "None", medium: "Information", high: "Warning", critical: "Error" };

    return BaseController.extend("uim.etd.controller.Launchpad", {
        helpTopic: "launchpad",
        ATTENTION: ATTENTION,

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatSeverity: function (severity) {
            return this.formatter.enumText(this.getBundle(), "Severity", severity);
        },

        formatSeverityState: function (severity) {
            return SEVERITY_STATE[severity] || "None";
        },

        formatIncidentStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "IncidentStatus", status);
        },

        formatIncidentInfo: function (id, assignedTo, detectedAt) {
            return [id, assignedTo, this.formatter.dateTime(detectedAt)].filter(Boolean).join(" · ");
        },

        formatGateText: function (ready) {
            return this.text(ready ? "gate.ready" : "gate.blocked");
        },

        formatCorrelated: function (n) {
            return this.text("launchpad.correlated", [n || 0]);
        },

        formatHours: function (h) {
            return h ? (Math.round(h * 10) / 10).toString() : "0";
        },

        formatMttr: function (h) {
            return this.text("launchpad.mttr", [this.formatHours(h)]);
        },

        formatDetectionBase: function (rules, indicators) {
            return this.text("launchpad.detectionBase", [rules || 0, indicators || 0]);
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("etd/overview");
                const attention = overview.attention || {};
                overview.alertCount = ATTENTION.reduce((n, a) => n + (attention[a.key] || 0), 0);
                const coverage = overview.mitreCoverage || {};
                overview.mitre = Object.keys(coverage).sort().map((t) => ({ tactic: t, rules: coverage[t] }));
                this.getModel("overview").setData(overview);
                this._renderAttention(attention);
                this._renderTiles(overview.tiles);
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
                    text: this.text("alerts." + a.key, [attention[a.key]]),
                    type: a.type,
                    showIcon: true,
                    link: new Link({ text: this.text("common.show"), press: () => this.openList(a.set, a.status, a.search) })
                }).addStyleClass("sapUiTinyMarginBottom"));
            });
        },

        /** Opens a list report, optionally filtered by status / search (#/alerts?status=open). */
        openList: function (set, status, search) {
            const query = {};
            if (status) query.status = status;
            if (search) query.search = search;
            this.getRouter().navTo("list", Object.keys(query).length ? { set: set, "?query": query } : { set: set });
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
                    const footer = FOOTER[set];
                    const critical = count(CRITICAL[set] || []);
                    box.addItem(new GenericTile({
                        header: this.setTitle(set),
                        subheader: this.text("entity." + set + ".description"),
                        tooltip: this.setTitle(set),
                        press: () => this.openList(set),
                        tileContent: new TileContent({
                            footer: this.text(footer.key, [count(footer.statuses)]),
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

        onIncidentPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "incidents", id: encodeURIComponent(id) });
        },

        onOpenEvents: function () {
            this.openList("security-events");
        },

        onOpenIncidents: function () {
            this.openList("incidents");
        },

        onOpenAlerts: function () {
            this.openList("alerts");
        },

        onOpenRules: function (event) {
            const tactic = event.getSource().getBindingContext("overview").getProperty("tactic");
            this.openList("detection-rules", "active", tactic);
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
