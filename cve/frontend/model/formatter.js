sap.ui.define([
    "sap/ui/core/format/DateFormat", "sap/ui/core/format/NumberFormat", "uim/cve/model/texts"
], function (DateFormat, NumberFormat, texts) {
    "use strict";

    const BAR = { critical: "Error", high: "Error", medium: "Warning", low: "Information" };
    // Indication colors: red, orange, green, blue. The value state "Error" would be read out as "Invalid entry".
    const SEVERITY = { critical: "Indication02", high: "Indication02", medium: "Indication03", low: "Indication05" };
    const FINDING = { open: "Indication02", inProgress: "Indication03", fixed: "Indication04", accepted: "Indication05" };

    return {
        severity: (v) => texts.code("severity", v),
        severityState: (v) => SEVERITY[v] || "None",
        barState: (v) => BAR[v] || "None",
        severityIcon: (v) => v === "critical" ? "sap-icon://alert" : "",
        vulnerabilityStatus: (v) => texts.code("vulnerabilityStatus", v),
        findingStatus: (v) => texts.code("findingStatus", v),
        findingState: (v) => FINDING[v] || "None",
        criticality: (v) => texts.code("criticality", v),
        role: (v) => texts.code("role", v),
        score: (v) => typeof v === "number" ? NumberFormat.getFloatInstance({ decimals: 1 }).format(v) : "",

        /** yyyy-mm-dd in the format of the current language. */
        date: function (v) {
            const parts = (v || "").split("-").map(Number);
            return parts.length === 3
                ? DateFormat.getDateInstance({ style: "medium" }).format(new Date(parts[0], parts[1] - 1, parts[2])) : "";
        },
        dateTime: (v) => v ? DateFormat.getDateTimeInstance({ style: "medium" }).format(new Date(v)) : "",
        /** Only web links become clickable. */
        link: (v) => /^https?:\/\//.test(v || "") ? v : ""
    };
});
