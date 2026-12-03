sap.ui.define([
    "sap/ui/core/library",
    "sap/ui/core/format/DateFormat"
], function (coreLibrary, DateFormat) {
    "use strict";

    var ValueState = coreLibrary.ValueState;
    var ERROR = ["critical", "failed", "high", "veryHigh", "rejected", "decommissioned"];
    var WARNING = ["warning", "degraded", "medium", "inMaintenance", "inProgress", "underReview", "major", "underConstruction"];
    var SUCCESS = ["normal", "operational", "active", "completed", "approved", "low", "minor", "negligible"];
    var INFO = ["draft", "reserved", "moderate"];

    function parse(value) {
        if (!value) { return null; }
        var d = new Date(value.length === 10 ? value + "T00:00:00" : value);
        return isNaN(d.getTime()) ? null : d;
    }

    return {
        /** Semantic Fiori state for status-like enum values. */
        state: function (value) {
            if (ERROR.indexOf(value) >= 0) { return ValueState.Error; }
            if (WARNING.indexOf(value) >= 0) { return ValueState.Warning; }
            if (SUCCESS.indexOf(value) >= 0) { return ValueState.Success; }
            if (INFO.indexOf(value) >= 0) { return ValueState.Information; }
            return ValueState.None;
        },

        /** RPN thresholds used by the backend RiskCalculator (>=200 high, >=100 medium). */
        rpnState: function (rpn) {
            var n = Number(rpn) || 0;
            if (n >= 200) { return ValueState.Error; }
            if (n >= 100) { return ValueState.Warning; }
            return n > 0 ? ValueState.Success : ValueState.None;
        },

        date: function (value) {
            var d = parse(value);
            return d ? DateFormat.getDateInstance({ style: "medium" }).format(d) : (value || "");
        },

        dateTime: function (value) {
            var d = parse(value);
            return d ? DateFormat.getDateTimeInstance({ style: "medium" }).format(d) : (value || "");
        },

        /** True when an ISO date lies in the past. */
        isOverdue: function (value) {
            var d = parse(value);
            return !!d && d.getTime() < new Date().setHours(0, 0, 0, 0);
        },

        initials: function (name) {
            if (!name) { return ""; }
            var parts = String(name).replace(/[._-]/g, " ").trim().split(/\s+/);
            return (parts[0].charAt(0) + (parts.length > 1 ? parts[parts.length - 1].charAt(0) : "")).toUpperCase();
        },

        /** Translated enum text with fallback to the raw value. */
        enumText: function (bundle, enumName, value) {
            if (value === undefined || value === null || value === "") { return ""; }
            var key = "enum." + enumName + "." + value;
            return bundle && bundle.hasText && bundle.hasText(key) ? bundle.getText(key) : String(value);
        },

        roleText: function (bundle, role) {
            var key = "role." + String(role).replace(/\./g, "_");
            return bundle && bundle.hasText && bundle.hasText(key) ? bundle.getText(key) : role;
        }
    };
});
