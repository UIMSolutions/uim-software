sap.ui.define([
    "uim/asp/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "sap/m/HBox",
    "sap/m/VBox",
    "sap/m/Text",
    "sap/m/Button",
    "uim/asp/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, HBox, VBox, Text, Button, ATTENTION) {
    "use strict";

    const GROUPS = {
        assetTiles: ["locations", "models", "equipment"],
        strategyTiles: ["functions", "failure-modes", "assessments", "instructions"],
        conditionTiles: ["indicators"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = {
        "failure-modes": ["mitigated", "accepted", "closed"],
        assessments: ["approved", "rejected", "archived"]
    };
    // Statuses that need attention on a tile (value color "Error").
    const CRITICAL = { indicators: ["critical"], functions: ["failed"] };
    // Objects with a release lifecycle: the footer counts those in review.
    const IN_REVIEW = ["instructions"];
    const ENUM_OF_SET = {
        equipment: "EquipmentStatus", "failure-modes": "FailureModeStatus", assessments: "AssessmentStatus", instructions: "ReleaseStatus"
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

        enumText: function (enumName, value) {
            return this.formatter.enumText(this.getBundle(), enumName, value);
        },

        enumState: function (enumName, value) {
            return this.formatter.statusState(value, enumName);
        },

        /** Progress bar state of a criticality / condition bar. */
        barState: function (enumName, value) {
            return { Success: "Success", Warning: "Warning", Error: "Error", Information: "Information" }[this.formatter.statusState(value, enumName)] || "None";
        },

        approvalStatusText: function (status, set) {
            return this.formatter.enumText(this.getBundle(), ENUM_OF_SET[set] || "ReleaseStatus", status);
        },

        approvalStatusState: function (status, set) {
            return this.formatter.statusState(status, ENUM_OF_SET[set] || "ReleaseStatus");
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
                const overview = await this.api.get("asset-strategy-performance/overview");
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.filter((a) => a.type !== "Information").reduce((n, a) => n + (alerts[a.key] || 0), 0);
                this.getModel("overview").setData(overview);
                this._renderAttention(alerts);
                this._renderMatrix(overview.riskMatrix || { cells: [] });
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

        /**
         * 5 × 5 risk matrix of the equipment in service (likelihood rows from 5 down to 1, consequence columns 1..5).
         * A cell opens the equipment directly when it holds exactly one, otherwise the equipment list of that criticality.
         */
        _renderMatrix: function (matrix) {
            const box = this.byId("riskMatrix");
            box.destroyItems();
            const byKey = {};
            (matrix.cells || []).forEach((c) => { byKey[c.likelihood + "/" + c.consequence] = c; });
            const label = (text) => new Text({ text: text, textAlign: "Center", width: "2.75rem" }).addStyleClass("aspMuted");
            for (let l = 5; l >= 1; l--) {
                const row = new HBox({ alignItems: "Center", renderType: "Bare" });
                row.addItem(label(String(l)));
                for (let c = 1; c <= 5; c++) {
                    const cell = byKey[l + "/" + c] || { likelihood: l, consequence: c, score: l * c, riskLevel: "low", count: 0, equipmentIds: [] };
                    row.addItem(new Button({
                        text: cell.count ? String(cell.count) : "",
                        tooltip: this.text("matrix.cell", [l, c, cell.score, this.enumText("RiskLevel", cell.riskLevel), cell.count]),
                        enabled: cell.count > 0,
                        press: () => this._openCell(cell)
                    }).addStyleClass("aspCell aspCell-" + cell.riskLevel));
                }
                box.addItem(row);
            }
            const axis = new HBox({ renderType: "Bare" });
            axis.addItem(label(""));
            for (let c = 1; c <= 5; c++) axis.addItem(label(String(c)));
            box.addItem(axis);
        },

        _openCell: function (cell) {
            if (cell.count === 1) {
                this.getRouter().navTo("detail", { set: "equipment", id: encodeURIComponent(cell.equipmentIds[0]) });
            } else {
                const level = { critical: "high", high: "high", medium: "medium", low: "low" }[cell.riskLevel];
                this.openFilteredList("equipment", "", "criticality=" + level);
            }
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
                    const critical = count((s) => (CRITICAL[set] || []).indexOf(s) >= 0);
                    let footer = "";
                    if (critical) footer = this.text("tile.critical", [critical]);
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
            const id = event.getSource().getBindingContext("overview").getProperty("equipmentId");
            this.getRouter().navTo("detail", { set: "equipment", id: encodeURIComponent(id) });
        },

        onCriticalityPress: function (event) {
            this.openFilteredList("equipment", "", "criticality=" + event.getSource().getBindingContext("overview").getProperty("criticality"));
        },

        onConditionPress: function (event) {
            this.openFilteredList("equipment", "", "conditionStatus=" + event.getSource().getBindingContext("overview").getProperty("conditionStatus"));
        },

        onOpenEquipment: function () {
            this.openFilteredList("equipment");
        },

        onOpenInMaintenance: function () {
            this.openFilteredList("equipment", "inMaintenance");
        },

        onOpenCritical: function () {
            this.openFilteredList("equipment", "", "criticality=high");
        },

        onOpenFailureModes: function () {
            this.openFilteredList("failure-modes");
        },

        onOpenIndicators: function () {
            this.openFilteredList("indicators");
        },

        onOpenUnassessed: function () {
            this.openFilteredList("equipment", "", "criticality=unassessed");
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
