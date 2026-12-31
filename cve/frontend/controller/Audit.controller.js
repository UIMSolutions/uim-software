sap.ui.define(["uim/cve/controller/BaseController", "uim/cve/model/api"], function (BaseController, api) {
    "use strict";

    return BaseController.extend("uim.cve.controller.Audit", {
        onInit: function () { this.attach("audit", { items: [] }); },
        load: async function () { return { items: await api.list("audit") }; }
    });
});
