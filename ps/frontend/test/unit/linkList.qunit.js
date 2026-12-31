/* global QUnit */
sap.ui.define([
    "uim/ps/control/LinkList",
    "sap/m/Link",
    "sap/m/Label",
    "sap/ui/layout/form/SimpleForm",
    "sap/ui/core/Core",
    "sap/ui/layout/form/ColumnLayout"   // loaded up front: the form requests it asynchronously otherwise
], function (LinkList, Link, Label, SimpleForm, Core) {
    "use strict";

    QUnit.module("LinkList");

    QUnit.test("renders in a ColumnLayout form", function (assert) {
        const form = new SimpleForm({
            layout: "ColumnLayout",
            content: [new Label({ text: "Predecessors" }), new LinkList({ items: [new Link({ text: "0030" }), new Link({ text: "0040" })] })]
        });
        form.placeAt("qunit-fixture");
        Core.applyChanges();
        assert.strictEqual(form.getDomRef().querySelectorAll("a.sapMLnk").length, 2);
        form.destroy();
    });
});
