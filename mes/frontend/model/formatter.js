sap.ui.define([
    "sap/ui/core/format/DateFormat",
    "sap/ui/core/format/NumberFormat"
], function (DateFormat, NumberFormat) {
    "use strict";

    // Semantic colors per enumeration (Fiori 3 value states: Success / Warning / Error / Information / None).
    // Values are interpreted per enum: "blocked" is an error for work centers and batches, "onHold" needs attention.
    const STATES = {
        WorkCenterStatus: { active: "Success", maintenance: "Warning", blocked: "Error", retired: "None" },
        MaterialStatus: { active: "Success", blocked: "Error", discontinued: "None" },
        OrderStatus: { created: "None", released: "Information", inProcess: "Information", onHold: "Warning", completed: "Success", closed: "Success", cancelled: "None" },
        OperationStatus: { queued: "None", active: "Information", onHold: "Warning", completed: "Success", cancelled: "None" },
        ConfirmationStatus: { posted: "Success", reversed: "None" },
        ConsumptionStatus: { posted: "Success", reversed: "None" },
        BatchStatus: { qualityHold: "Warning", released: "Success", blocked: "Error", consumed: "None" },
        InspectionStatus: { planned: "None", inInspection: "Information", recorded: "Warning", accepted: "Success", rejected: "Error", cancelled: "None" },
        NonconformanceStatus: { open: "Error", underReview: "Warning", dispositioned: "Information", closed: "Success", cancelled: "None" },
        Severity: { minor: "Information", major: "Warning", critical: "Error" },
        Disposition: { useAsIs: "Success", rework: "Warning", scrap: "Error", returnToVendor: "Warning" },
        DowntimeStatus: { open: "Error", closed: "Success" },
        DowntimeReason: { breakdown: "Error", qualityIssue: "Error", materialShortage: "Warning", noOperator: "Warning", setup: "Information", plannedMaintenance: "Information" },
        Priority: { low: "None", medium: "Information", high: "Warning", urgent: "Error" }
    };
    // Units of numeric fields: quantities carry the unit of measure, times minutes, rates a percent sign.
    const AMOUNT_FIELDS = [];
    const QUANTITY_FIELDS = ["quantity", "plannedQuantity", "confirmedQuantity", "scrapQuantity", "yieldQuantity"];
    const MINUTE_FIELDS = ["setupMinutes", "runMinutesPerUnit", "laborMinutes", "machineMinutes", "durationMinutes"];
    const PERCENT_FIELDS = ["scrapAllowancePercent"];
    const ICONS = {
        Success: "sap-icon://sys-enter-2",
        Warning: "sap-icon://alert",
        Error: "sap-icon://error",
        Information: "sap-icon://information"
    };

    const dateFormat = DateFormat.getDateInstance({ style: "medium" });
    const dateTimeFormat = DateFormat.getDateTimeInstance({ style: "medium" });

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

        amount: function (value, currency) {
            if (value === null || value === undefined || value === "") {
                return "";
            }
            return NumberFormat.getCurrencyInstance({ currencyCode: false }).format(Number(value), currency || "");
        },

        /** Unit binding of a numeric field for a model (e.g. "{edit>/unit}"), "%" for rates, "" otherwise. */
        unitBinding: function (name, prefix) {
            if (AMOUNT_FIELDS.indexOf(name) >= 0) return "{" + prefix + "currency}";
            if (QUANTITY_FIELDS.indexOf(name) >= 0) return "{" + prefix + "unit}";
            if (PERCENT_FIELDS.indexOf(name) >= 0) return "%";
            if (MINUTE_FIELDS.indexOf(name) >= 0) return "min";
            return "";
        },

        /** Value state of a fulfilment rate (percent, e.g. confirmed quantity, OEE) against a minimum (default 95). */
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
                case "integer": return formatter.number(value);
                case "number":
                    if (AMOUNT_FIELDS.indexOf(field.name) >= 0 && row) return formatter.amount(value, row.currency);
                    if (PERCENT_FIELDS.indexOf(field.name) >= 0) return formatter.number(value) + " %";
                    if (QUANTITY_FIELDS.indexOf(field.name) >= 0 && row && row.unit) return formatter.number(value) + " " + row.unit;
                    if (MINUTE_FIELDS.indexOf(field.name) >= 0) return formatter.number(value) + " min";
                    return formatter.number(value);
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
