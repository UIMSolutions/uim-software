sap.ui.define(["uim/apm/controller/BaseController"], function (BaseController) {
    "use strict";

    return BaseController.extend("uim.apm.controller.NotFound", {
        onHome: function () {
            this.getRouter().navTo("overview", {}, true);
        }
    });
});
