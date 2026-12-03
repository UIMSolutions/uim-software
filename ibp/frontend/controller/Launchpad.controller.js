sap.ui.define([
    "uim/ibp/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link) {
    "use strict";

    // Tile groups follow the IBP process: model & S&OP → plan → respond & collaborate.
    const GROUPS = {
        planTiles: ["planning-areas", "sop-cycles", "scenarios"],
        testTiles: ["demand-plans", "supply-plans", "inventory-plans"],
        runTiles: ["response-plans", "workspaces"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["retired", "closed", "approved", "released", "archived", "confirmed", "rejected", "adopted", "discarded", "agreed"];
    // Statuses that turn the tile number red.
    const CRITICAL = { "response-plans": ["open"], "planning-areas": ["locked"] };
    // Planning areas: footer counts the active ones instead of "open" ones.
    const ISSUES = {};

    /** Attention items of the overview (alerts.<key>), most severe first, with the list they open. */
    const ATTENTION = [
        { key: "capacityOverloads", set: "supply-plans", type: "Error" },
        { key: "stockRisks", set: "inventory-plans", type: "Error" },
        { key: "overdueOrders", set: "response-plans", status: "open", type: "Error" },
        { key: "demandAwaitingApproval", set: "demand-plans", status: "inReview", type: "Warning" },
        { key: "scenariosUnderReview", set: "scenarios", status: "underReview", type: "Warning" },
        { key: "overdueWorkspaces", set: "workspaces", type: "Warning" }
    ];

    return BaseController.extend("uim.ibp.controller.Launchpad", {
        helpTopic: "launchpad",
        ATTENTION: ATTENTION,

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatAccuracyDetail: function (plans, volume) {
            return this.text("launchpad.accuracyDetail", [plans || 0, this.formatter.number(volume || 0)]);
        },

        formatMeeting: function (period, date) {
            return [period, date ? this.text("launchpad.meeting", [this.formatter.date(date)]) : ""].filter(Boolean).join(" · ");
        },

        formatCycleStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "SopStep", status);
        },

        formatGateText: function (ready) {
            return this.text(ready ? "gate.ready" : "gate.blocked");
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const overview = await this.api.get("ibp/overview");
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

        onCyclePress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "sop-cycles", id: encodeURIComponent(id) });
        },

        onOpenDemandPlans: function () {
            this.openList("demand-plans");
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
