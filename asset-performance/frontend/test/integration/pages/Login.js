sap.ui.define([
    "sap/ui/test/Opa5",
    "sap/ui/test/actions/EnterText",
    "sap/ui/test/actions/Press",
    "uim/apm/model/api",
    "uim/apm/localService/mockServer"
], function (Opa5, EnterText, Press, Api, mockServer) {
    "use strict";

    // OPA runs against the in-browser mock server, no backend required.
    Opa5.extendConfig({ autoWait: true, timeout: 20 });

    Opa5.createPageObjects({
        onTheLoginPage: {
            actions: {
                iLogOnAs: function (user, password) {
                    this.waitFor({
                        success: function () {
                            return mockServer.init().then(function () { Api.useMock(mockServer); });
                        }
                    });
                    this.waitFor({ id: "username", viewName: "Login", viewNamespace: "uim.apm.view", actions: new EnterText({ text: user }) });
                    this.waitFor({ id: "password", viewName: "Login", viewNamespace: "uim.apm.view", actions: new EnterText({ text: password }) });
                    return this.waitFor({ id: "loginButton", viewName: "Login", viewNamespace: "uim.apm.view", actions: new Press() });
                }
            },
            assertions: {
                iSeeTheOverview: function () {
                    return this.waitFor({
                        id: "overviewPage", viewName: "Overview", viewNamespace: "uim.apm.view",
                        success: function () { Opa5.assert.ok(true, "Overview is displayed"); }
                    });
                }
            }
        }
    });
});
