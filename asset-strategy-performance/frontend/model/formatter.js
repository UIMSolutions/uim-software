sap.ui.define([
    "sap/ui/core/format/DateFormat",
    "sap/ui/core/format/NumberFormat"
], function (DateFormat, NumberFormat) {
    "use strict";

    // Semantic colors per enumeration (Fiori 3 value states: Success / Warning / Error / Information / None).
    // Values are interpreted per enum: "inReview" is progress for a BOM, "submitted" waits for a decision.
    const STATES = {
        ProductStatus: { inDesign: "None", inReview: "Information", released: "Success", phaseOut: "Warning", blocked: "Error", obsolete: "None" },
        ReleaseStatus: { draft: "None", inReview: "Information", released: "Success", obsolete: "None" },
        ChangeStatus: { draft: "None", submitted: "Warning", inReview: "Information", approved: "Success", rejected: "Error", implemented: "Success", closed: "None", cancelled: "None" },
        CollaborationStatus: { open: "Warning", inProgress: "Information", resolved: "Success", closed: "None", cancelled: "None" },
        Priority: { low: "None", medium: "Information", high: "Warning", critical: "Error" }
    };
    // Units of numeric fields.
    const PERCENT_FIELDS = [];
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

        /** Unit of a numeric field: "%" for percentages, "" otherwise. */
        unitBinding: function (name) {
            return PERCENT_FIELDS.indexOf(name) >= 0 ? "%" : "";
        },

        /** Value state of a rate (percent, e.g. the release rate) against a minimum (default 95). */
        coverageState: function (value, minimum) {
            const v = Number(value);
            const min = Number(minimum) || 95;
            if (v >= min) return "Success";
            if (v >= min - 15) return "Warning";
            return "Error";
        },

        /** NumericContent / GenericTile color (sap.m.ValueColor) of a rate against a minimum. */
        kpiColor: function (value, minimum) {
            return { Success: "Good", Warning: "Critical", Error: "Error" }[formatter.coverageState(value, minimum)];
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
                    if (PERCENT_FIELDS.indexOf(field.name) >= 0) return formatter.number(value) + " %";
                    return formatter.number(value);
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
