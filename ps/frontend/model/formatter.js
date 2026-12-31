sap.ui.define([
    "sap/ui/core/format/DateFormat",
    "sap/ui/core/format/NumberFormat"
], function (DateFormat, NumberFormat) {
    "use strict";

    // Semantic colors per enumeration (Fiori 3 value states: Success / Warning / Error / Information / None).
    const STATES = {
        ProjectStatus: { created: "None", released: "Success", technically_completed: "Information", closed: "None", locked: "Warning" },
        WBSElementStatus: { created: "None", released: "Success", technically_completed: "Information", closed: "None" },
        ActivityStatus: { created: "None", released: "Success", confirmed: "Information", technically_completed: "Information", closed: "None" },
        BudgetStatus: { planned: "None", approved: "Information", released: "Success", locked: "Warning" },
        BudgetHealth: { none: "None", ok: "Success", warning: "Warning", exceeded: "Error" }
    };
    // Units of numeric fields.
    const PERCENT_FIELDS = ["progress", "budgetUsage", "averageProgress"];
    const HOUR_FIELDS = ["plannedWork", "actualWork", "remainingWork"];
    // Amounts are shown with the currency of the object.
    const AMOUNT = /(Cost|Budget|Amount)$/;
    const ICONS = {
        Success: "sap-icon://sys-enter-2",
        Warning: "sap-icon://alert",
        Error: "sap-icon://error",
        Information: "sap-icon://information"
    };

    const dateFormat = DateFormat.getDateInstance({ style: "medium" });
    const dateTimeFormat = DateFormat.getDateTimeInstance({ style: "medium" });
    const relativeFormat = DateFormat.getDateTimeInstance({ relative: true, relativeScale: "auto", relativeStyle: "wide" });

    const formatter = {
        /** Value state of an enum value (see STATES); unknown values are neutral. */
        statusState: function (value, enumName) {
            if (!value) {
                return "None";
            }
            const map = STATES[enumName];
            return (map && map[value]) || "None";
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

        /** Localized label of a field: field.<set>.<name> (entity specific) before field.<name>. */
        fieldLabel: function (bundle, name, set) {
            const keys = (set ? ["field." + set + "." + name] : []).concat("field." + name);
            const key = keys.find((k) => bundle && bundle.hasText(k));
            return key ? bundle.getText(key) : name;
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

        /** Amount with two decimals and its currency ("1,250.00 EUR"). */
        amount: function (value, currency) {
            if (value === null || value === undefined || value === "") {
                return "";
            }
            const text = NumberFormat.getFloatInstance({ minFractionDigits: 2, maxFractionDigits: 2, groupingEnabled: true }).format(Number(value));
            return currency ? text + " " + currency : text;
        },

        isAmount: function (name) {
            return AMOUNT.test(name || "");
        },

        /** Unit of a numeric field: "%" for percentages, "h" for work, "" otherwise. */
        unitBinding: function (name) {
            return PERCENT_FIELDS.indexOf(name) >= 0 ? "%" : (HOUR_FIELDS.indexOf(name) >= 0 ? "h" : "");
        },

        /** Progress bar state of a budget consumption in percent (backend PsEngine.health). */
        usageState: function (value) {
            const v = Number(value) || 0;
            return v > 100 ? "Error" : (v >= 90 ? "Warning" : "Success");
        },

        /** Bar length: percent limited to 0..100. */
        barValue: function (value) {
            return Math.max(0, Math.min(100, Number(value) || 0));
        },

        /** "87 %" without fraction digits. */
        percent: function (value) {
            return NumberFormat.getPercentInstance({ maxFractionDigits: 0 }).format(Number(value || 0) / 100);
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
                case "number":
                case "integer":
                    if (formatter.isAmount(field.name)) return formatter.amount(value, row && row.currency);
                    return [formatter.number(value), formatter.unitBinding(field.name)].filter(Boolean).join(" ");
                default: return String(value);
            }
        },

        /** Relative time ("5 minutes ago") of an ISO timestamp, for notifications and approvals. */
        relativeTime: function (value) {
            if (!value) {
                return "";
            }
            const d = new Date(value);
            return isNaN(d) ? value : relativeFormat.format(d);
        },

        /** Priority of a notification (sap.ui.core.Priority) from its Fiori value state. */
        notificationPriority: function (severity) {
            return { Error: "High", Warning: "Medium", Success: "Low", Information: "Low" }[severity] || "None";
        },

        /** "ACME Appliances (acme)"; just the key if both are equal. */
        nameAndKey: function (name, key) {
            return name && name !== key ? name + " (" + key + ")" : (key || name || "");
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
