sap.ui.define([
    "uim/defense/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent"
], function (BaseController, GenericTile, TileContent, NumericContent) {
    "use strict";

    const GROUPS = {
        operationsTiles: ["missions", "exercises", "contingents", "readiness"],
        logisticsTiles: ["redeployment-orders", "maintenance-tasks", "budget-triggers", "offline-sync-records"]
    };
    // status values that count as "open" on a tile footer
    const OPEN = ["planned", "preparing", "ready", "deploying", "inOperation", "redeploying", "disconnected", "syncing",
        "scheduled", "running", "requested", "approved", "executing", "inProgress", "pending", "conflict", "critical"];

    return BaseController.extend("uim.defense.controller.Launchpad", {
        helpTopic: "launchpad",

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        alertCritical: function (n) { return this.text("alerts.criticalReadiness", [n]); },
        alertOverdue: function (n) { return this.text("alerts.overdueMaintenance", [n]); },
        alertSync: function (n) { return this.text("alerts.syncConflicts", [n]); },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("defense/overview");
                const alerts = overview.alerts || {};
                overview.alertCount = (alerts.criticalReadiness || 0) + (alerts.overdueMaintenance || 0) + (alerts.syncConflicts || 0);
                this.getModel("overview").setData(overview);
                this._renderTiles(overview.tiles);
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        _renderTiles: function (tiles) {
            const byset = {};
            tiles.forEach((t) => { byset[t.entitySet] = t; });
            Object.keys(GROUPS).forEach((boxId) => {
                const box = this.byId(boxId);
                box.destroyItems();
                GROUPS[boxId].forEach((set) => {
                    const tile = byset[set];
                    if (!tile) {
                        return;
                    }
                    let open = 0;
                    Object.keys(tile.byStatus || {}).forEach((s) => { if (OPEN.indexOf(s) >= 0) open += tile.byStatus[s]; });
                    const critical = (tile.byStatus.critical || 0) + (tile.byStatus.conflict || 0) + (tile.byStatus.disconnected || 0);
                    box.addItem(new GenericTile({
                        header: this.setTitle(set),
                        subheader: this.text("entity." + set + ".description"),
                        tooltip: this.setTitle(set),
                        press: () => this.getRouter().navTo("list", { set: set }),
                        tileContent: new TileContent({
                            footer: this.text("tile.open", [open]),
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

        onOpenSet: function (event) {
            this.getRouter().navTo("list", { set: event.getSource().data("set") });
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
