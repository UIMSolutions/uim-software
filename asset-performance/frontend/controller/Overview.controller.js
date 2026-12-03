sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/m/MessageBox"
], function (BaseController, JSONModel, MessageBox) {
    "use strict";

    return BaseController.extend("uim.apm.controller.Overview", {
        onInit: function () {
            this.setModel(new JSONModel({ busy: false, data: { counts: {} }, maintenance: [], criticalCount: 0 }), "view");
            this.getRouter().getRoute("overview").attachPatternMatched(this._load, this);
        },

        onRefresh: function () {
            this._load();
        },

        _load: function () {
            if (!this.isAuthenticated()) { return; }
            var view = this.getModel("view");
            view.setProperty("/busy", true);
            this.api.get("/api/v1/asset-performance/overview").then(function (data) {
                var maintenance = (data.overdueMaintenance || []).map(function (e) { return Object.assign({ overdue: true }, e); })
                    .concat(data.upcomingMaintenance || []);
                view.setProperty("/data", data);
                view.setProperty("/maintenance", maintenance);
                view.setProperty("/criticalCount", (data.criticalIndicators || []).filter(function (i) {
                    return i.status === "critical";
                }).length);
            }).catch(this.showError.bind(this)).finally(function () {
                view.setProperty("/busy", false);
            });
        },

        statusText: function (value) {
            return this.enumText("indicatorStatus", value);
        },

        assessmentStatusText: function (value) {
            return this.enumText("assessmentStatus", value);
        },

        onTile: function (event) {
            this.getRouter().navTo("list", { entity: event.getSource().data("target") });
        },

        onItem: function (event) {
            var item = event.getSource();
            var ctx = item.getBindingContext("view");
            this.getRouter().navTo("detail", { entity: item.data("entity"), id: ctx.getProperty("id") });
        },

        onSeed: function () {
            MessageBox.confirm(this.text("overview.seedConfirm"), {
                onClose: function (action) {
                    if (action !== MessageBox.Action.OK) { return; }
                    this.api.post("/api/v1/asset-performance/demo/seed").then(function (r) {
                        this.toast("overview.seeded", [r.inserted, r.skipped]);
                        this._load();
                    }.bind(this)).catch(this.showError.bind(this));
                }.bind(this)
            });
        }
    });
});
