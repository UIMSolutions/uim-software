sap.ui.define(["uim/cve/controller/BaseController", "uim/cve/model/api"], function (BaseController, api) {
    "use strict";

    return BaseController.extend("uim.cve.controller.Overview", {
        onInit: function () { this.attach("overview", {}); },

        load: async function () {
            const data = await api.get("overview");
            const levels = ["critical", "high", "medium", "low", "none"];
            const most = Math.max(1, ...levels.map((s) => data.openBySeverity[s]));
            data.severities = levels.map((s) => ({
                severity: s, count: data.openBySeverity[s], percent: 100 * data.openBySeverity[s] / most
            }));
            return data;
        },

        onFindings: function () { this.router().navTo("findings", { "?query": { status: "active" } }); },
        onVulnerabilities: function () { this.router().navTo("vulnerabilities"); },
        onMine: function () {
            const user = this.getOwnerComponent().getModel("session").getProperty("/user/username");
            this.router().navTo("findings", { "?query": { status: "active", search: user } });
        },
        onOpen: function (event) {
            this.router().navTo("vulnerability", { id: this.item(event).vulnerabilityId });
        }
    });
});
