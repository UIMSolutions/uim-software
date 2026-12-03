sap.ui.define([
    "sap/ui/core/format/DateFormat",
    "sap/ui/core/format/NumberFormat"
], function (DateFormat, NumberFormat) {
    "use strict";

    // Semantic colors of status values (Fiori 3: Success / Warning / Error / Information / None).
    const STATES = {
        Success: ["completed", "ready", "inOperation", "available", "approved", "executed", "synced", "high"],
        Warning: ["preparing", "scheduled", "redeploying", "syncing", "requested", "pending", "inProgress", "maintenance", "medium"],
        Error: ["disconnected", "critical", "failed", "conflict", "cancelled"],
        Information: ["planned", "deploying", "running", "executing", "deployed"]
    };
    const ICONS = {
        Success: "sap-icon://sys-enter-2",
        Warning: "sap-icon://alert",
        Error: "sap-icon://error",
        Information: "sap-icon://information"
    };

    const dateFormat = DateFormat.getDateInstance({ style: "medium" });
    const dateTimeFormat = DateFormat.getDateTimeInstance({ style: "medium" });

    const formatter = {
        /** Value state of a status value; for readiness "low" is a warning, for priority "urgent" an error. */
        statusState: function (value, enumName) {
            if (!value) {
                return "None";
            }
            if (enumName === "Priority") {
                return { urgent: "Error", high: "Warning", medium: "Information" }[value] || "None";
            }
            if (enumName === "ReadinessStatus" && value === "low") {
                return "Warning";
            }
            for (const state in STATES) {
                if (STATES[state].indexOf(value) >= 0) {
                    return state;
                }
            }
            return "None";
        },

        statusIcon: function (value, enumName) {
            return ICONS[formatter.statusState(value, enumName)] || "";
        },

        /** Localized label of an enum value (i18n key enum.<Enum>.<value>). */
        enumText: function (bundle, enumName, value) {
            if (!value) {
                return "";
            }
            const key = "enum." + enumName + "." + value;
            return bundle && bundle.hasText(key) ? bundle.getText(key) : value;
        },

        /** Localized label of a field (i18n key field.<name>). */
        fieldLabel: function (bundle, name) {
            const key = "field." + name;
            return bundle && bundle.hasText(key) ? bundle.getText(key) : name;
        },

        date: function (value) {
            if (!value) {
                return "";
            }
            const d = new Date(value.length === 10 ? value + "T00:00:00" : value);
            return isNaN(d) ? value : dateFormat.format(d);
        },

        dateTime: function (value) {
            if (!value) {
                return "";
            }
            const d = new Date(value);
            return isNaN(d) ? value : dateTimeFormat.format(d);
        },

        number: function (value) {
            if (value === null || value === undefined || value === "") {
                return "";
            }
            return NumberFormat.getFloatInstance({ maxFractionDigits: 2, groupingEnabled: true }).format(Number(value));
        },

        amount: function (value, currency) {
            if (value === null || value === undefined || value === "") {
                return "";
            }
            return NumberFormat.getCurrencyInstance({ currencyCode: false }).format(Number(value), currency || "");
        },

        percentState: function (value) {
            const v = Number(value);
            if (v >= 85) return "Success";
            if (v >= 60) return "Neutral";
            if (v >= 40) return "Critical";
            return "Error";
        },

        /** Display text of any typed field value. */
        display: function (bundle, field, value, row) {
            if (value === null || value === undefined || value === "") {
                return "–";
            }
            switch (field.type) {
                case "enum": return formatter.enumText(bundle, field.enum, value);
                case "boolean": return bundle.getText(value ? "common.yes" : "common.no");
                case "date": return formatter.date(value);
                case "datetime": return formatter.dateTime(value);
                case "integer": return formatter.number(value);
                case "number": return field.name === "amount" && row ? formatter.amount(value, row.currency) : formatter.number(value);
                default: return String(value);
            }
        },

        initials: function (name) {
            return (name || "").split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join("");
        },

        rolesText: function (roles) {
            return (roles || []).join(", ");
        }
    };

    return formatter;
});
