sap.ui.define(["sap/m/HBox", "sap/m/FlexBoxRenderer"], function (HBox, FlexBoxRenderer) {
    "use strict";

    /**
     * Row of links for the display mode of a form field with several references. The ColumnLayout of a form accepts
     * only controls that implement IFormContent and fails to render with a plain HBox.
     */
    return HBox.extend("uim.ps.control.LinkList", {
        metadata: { interfaces: ["sap.ui.core.IFormContent"] },
        renderer: FlexBoxRenderer,

        /** The form must not stretch the box; the links wrap by themselves. */
        getFormDoNotAdjustWidth: function () {
            return true;
        }
    });
});
