sap.ui.define(function () {
    "use strict";

    return {
        name: "QUnit test suite for uim.apm",
        defaults: {
            page: "ui5://test-resources/uim/apm/Test.qunit.html?testsuite={suite}&test={name}",
            qunit: { version: 2 },
            sinon: { version: 4 },
            ui5: { theme: "sap_horizon", language: "en", "xx-componentPreload": "off" },
            loader: { paths: { "uim/apm": "../", "test/uim/apm": "./" } }
        },
        tests: {
            "unit/unitTests": { title: "Unit tests" },
            "integration/opaTests": { title: "Integration tests (mock server)" }
        }
    };
});
