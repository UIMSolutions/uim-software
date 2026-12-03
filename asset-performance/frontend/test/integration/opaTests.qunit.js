sap.ui.define([
    "sap/ui/test/opaQunit",
    "test/uim/apm/integration/pages/Login"
], function (opaTest) {
    "use strict";

    QUnit.module("Logon journey (mock server)");

    opaTest("Should log on and see the overview", function (Given, When, Then) {
        Given.iStartMyUIComponent({
            componentConfig: { name: "uim.apm", async: true },
            hash: "login"
        });
        When.onTheLoginPage.iLogOnAs("admin", "mock");
        Then.onTheLoginPage.iSeeTheOverview();
        Then.iTeardownMyUIComponent();
    });
});
