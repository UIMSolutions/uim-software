sap.ui.define([
    "uim/eam/controller/BaseController",
    "sap/m/GenericTile",
    "sap/m/TileContent",
    "sap/m/NumericContent",
    "sap/m/MessageStrip",
    "sap/m/Link",
    "uim/eam/model/attention"
], function (BaseController, GenericTile, TileContent, NumericContent, MessageStrip, Link, ATTENTION) {
    "use strict";

    // Tile groups follow the maintenance process: technical objects → execution → preventive maintenance.
    const GROUPS = {
        technicalObjectTiles: ["functional-locations", "equipment", "work-centers", "material-boms"],
        executionTiles: ["maintenance-notifications", "maintenance-orders"],
        preventiveTiles: ["maintenance-plans", "maintenance-items"]
    };
    // Statuses that no longer count as "open" on a tile footer.
    const DONE = ["completed", "closed", "cancelled"];
    // Statuses that turn the tile number red.
    const CRITICAL = {
        "equipment": ["inMaintenance"]
    };
    // Technical objects count exceptions instead of "open" objects.
    const ISSUES = {
        "functional-locations": ["inactive", "decommissioned"],
        "equipment": ["inMaintenance", "inactive"],
        "work-centers": ["inactive"],
        "material-boms": ["obsolete"],
        "maintenance-plans": ["suspended"],
        "maintenance-items": ["inactive"]
    };

    return BaseController.extend("uim.eam.controller.Launchpad", {
        helpTopic: "launchpad",

        onInit: function () {
            this.getRouter().getRoute("launchpad").attachPatternMatched(this.onRefresh, this);
        },

        formatWelcome: function (pattern, name) {
            return pattern ? pattern.replace("{0}", name || "") : "";
        },

        formatTitle: function (number, name) {
            return [number, name].filter(Boolean).join(" · ");
        },

        formatDue: function (date, overdue) {
            return date ? this.text(overdue ? "launchpad.overdue" : "launchpad.due", [this.formatter.date(date)]) : "";
        },

        formatOrderStatus: function (status) {
            return this.formatter.enumText(this.getBundle(), "OrderStatus", status);
        },

        formatOrderState: function (status) {
            return this.formatter.statusState(status, "OrderStatus");
        },

        formatOrderType: function (type) {
            return this.formatter.enumText(this.getBundle(), "OrderType", type);
        },

        formatPriority: function (priority) {
            return this.formatter.enumText(this.getBundle(), "Priority", priority);
        },

        formatPriorityState: function (priority) {
            return this.formatter.statusState(priority, "Priority");
        },

        formatCycle: function (length, unit) {
            return length ? this.text("launchpad.cycle", [length, this.formatter.enumText(this.getBundle(), "CycleUnit", unit)]) : "";
        },

        /** "12.300,00 € · 840,00 $" from [{currency, value}]. */
        formatAmounts: function (amounts) {
            return (amounts || []).map((a) => this.formatter.amount(a.value, a.currency)).join(" · ") || "0";
        },

        formatCostValue: function (amounts) {
            const first = (amounts || [])[0];
            return first ? this.formatter.number(Math.round(first.value)) : "0";
        },

        formatCostCurrency: function (amounts) {
            const first = (amounts || [])[0];
            return first ? first.currency : "";
        },

        formatCostDetail: function (completed, amounts) {
            const rest = (amounts || []).slice(1).map((a) => this.formatter.amount(a.value, a.currency));
            return [this.text("launchpad.completedThisMonth", [completed || 0])].concat(rest).join(" · ");
        },

        formatBacklog: function (hours, days) {
            return this.text("launchpad.backlogDetail", [this.formatter.number(hours || 0), this.formatter.number(days || 0)]);
        },

        formatMttr: function (hours) {
            return this.text("launchpad.mttrDetail", [this.formatter.number(hours || 0)]);
        },

        formatPlannedShare: function (share) {
            return this.text("launchpad.plannedShareDetail", [Math.round(share || 0)]);
        },

        onRefresh: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const [overview, equipment] = await Promise.all([
                    this.api.get("eam/overview"),
                    this.api.get("eam/equipment", { $top: 1000 }).catch(() => ({ resources: [] }))
                ]);
                const alerts = overview.alerts || {};
                overview.alertCount = ATTENTION.filter((a) => a.type !== "Information").reduce((n, a) => n + (alerts[a.key] || 0), 0);
                const names = {};
                (equipment.resources || []).forEach((e) => { names[e.id] = e.name; });
                (overview.orders || []).forEach((o) => { o.equipmentName = names[o.equipmentId] || o.equipmentId || ""; });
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
                    link: new Link({ text: this.text("common.show"), press: () => this.openList(a.set, a.status) })
                }).addStyleClass("sapUiTinyMarginBottom"));
            });
        },

        /** Opens a list report, optionally filtered by status (#/maintenance-orders?status=created). */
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
                    let footer = "";
                    if (ISSUES[set]) {
                        footer = this.text("tile.issues", [count((s) => ISSUES[set].indexOf(s) >= 0)]);
                    } else if (Object.keys(byStatus).some((s) => s)) {
                        footer = this.text("tile.open", [count((s) => DONE.indexOf(s) < 0)]);
                    }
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

        onOrderPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "maintenance-orders", id: encodeURIComponent(id) });
        },

        onPlanPress: function (event) {
            const id = event.getSource().getBindingContext("overview").getProperty("id");
            this.getRouter().navTo("detail", { set: "maintenance-plans", id: encodeURIComponent(id) });
        },

        onOpenOrders: function () {
            this.openList("maintenance-orders");
        },

        onOpenNotifications: function () {
            this.openList("maintenance-notifications", "outstanding");
        },

        onOpenEquipment: function () {
            this.openList("equipment");
        },

        onOpenPlans: function () {
            this.openList("maintenance-plans", "active");
        },

        /** Scheduling run: every active plan due within its call horizon gets its orders. */
        onScheduleDue: async function () {
            const page = this.byId("launchpadPage");
            page.setBusy(true);
            try {
                const result = await this.api.post("eam/maintenance-plans/schedule", {});
                this.toast("schedule.runDone", [result.plans, (result.orders || []).length]);
                await this.onRefresh();
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        onOpenUsers: function () {
            this.getRouter().navTo("users");
        },

        onOpenTenants: function () {
            this.getRouter().navTo("tenants");
        },

        onOpenApi: function () {
            window.open("/api/v1/openapi.json", "_blank", "noopener");
        }
    });
});
