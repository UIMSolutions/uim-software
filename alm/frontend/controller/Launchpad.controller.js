sap.ui.define([
    "uim/alm/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link) {
    "use strict";

    // Tile groups follow the lifecycle: plan & build → test & quality → release & operate.
    const GROUPS = {
        planTiles: ["solutions", "projects", "tasks"],
        testTiles: ["test-plans", "test-cases", "defects"],
        runTiles: ["releases", "deployments", "environments", "alerts"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["run", "retire", "completed", "cancelled", "done", "archived", "passed", "obsolete", "fixed", "closed",
        "deferred", "deployed", "succeeded", "reverted", "resolved", "decommissioned"];
    // Statuses that turn the tile number red.
    const CRITICAL = { projects: ["blocked"], tasks: ["blocked"], "test-cases": ["failed"], defects: ["new_"],
        releases: ["rolledBack"], deployments: ["failed"], environments: ["down"], alerts: ["open"] };
    // Environments: footer counts the ones with issues instead of "open" ones.
    const ISSUES = { environments: ["degraded", "maintenance", "down"] };

    /** Attention items of the overview (alerts.<key>), most severe first, with the list they open. */
    const ATTENTION = [
        { key: "criticalAlerts", set: "alerts", status: "open", type: "Error" },
        { key: "blockingDefects", set: "defects", type: "Error" },
        { key: "failedDeployments", set: "deployments", status: "failed", type: "Error" },
        { key: "environmentsDown", set: "environments", type: "Warning" },
        { key: "blockedTasks", set: "tasks", status: "blocked", type: "Warning" },
        { key: "overdueTasks", set: "tasks", type: "Warning" }
    ];

    return BaseController.extend("uim.alm.controller.Launchpad", {
        helpTopic: "launchpad",
        ATTENTION: ATTENTION,

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatQualityDetail: function (passed, total, failed) {
            return this.text("launchpad.qualityDetail", [passed || 0, total || 0, failed || 0]);
        },

        formatGoLive: function (version, date) {
            return [version, this.formatter.date(date)].filter(Boolean).join(" · ");
        },

        formatReleaseStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "ReleaseStatus", status);
        },

        formatGateText: function (ready) {
            return this.text(ready ? "gate.ready" : "gate.blocked");
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("alm/overview");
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

        onReleasePress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "releases", id: encodeURIComponent(id) });
        },

        onOpenTestCases: function () {
            this.openList("test-cases");
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
