sap.ui.define([
    "sap/ui/core/format/DateFormat",
    "sap/ui/core/format/NumberFormat"
], function (DateFormat, NumberFormat) {
    "use strict";

    // Semantic colors per enumeration (Fiori 3 value states: Success / Warning / Error / Information / None).
    // Values are interpreted per enum: "failed" is an error for tests and deployments, "low" is neutral for
    // severity but good for risk.
    const STATES = {
        SolutionStage: { explore: "Information", design: "Information", build: "Information", test: "Warning", deploy: "Warning", run: "Success", retire: "None" },
        ProjectStatus: { planned: "None", active: "Information", blocked: "Error", completed: "Success", cancelled: "None" },
        TaskStatus: { backlog: "None", ready: "Information", inProgress: "Information", blocked: "Error", done: "Success", cancelled: "None" },
        TestPlanStatus: { draft: "None", scheduled: "Information", executing: "Warning", completed: "Success", archived: "None" },
        TestCaseStatus: { draft: "None", ready: "Information", executing: "Warning", passed: "Success", failed: "Error", obsolete: "None" },
        DefectStatus: { new_: "Error", triaged: "Warning", inProgress: "Warning", fixed: "Success", closed: "Success", deferred: "None" },
        ReleaseStatus: { draft: "None", planned: "Information", inTest: "Warning", approved: "Success", deployed: "Success", rolledBack: "Error", archived: "None" },
        DeploymentStatus: { scheduled: "Information", running: "Warning", succeeded: "Success", failed: "Error", reverted: "Warning" },
        EnvironmentStatus: { available: "Success", degraded: "Warning", maintenance: "Information", down: "Error", decommissioned: "None" },
        AlertStatus: { open: "Error", acknowledged: "Warning", resolved: "Success", closed: "None" },
        Severity: { low: "None", medium: "Information", high: "Warning", critical: "Error" },
        Priority: { low: "None", medium: "Information", high: "Warning", urgent: "Error" },
        RiskLevel: { low: "Success", moderate: "Information", high: "Warning", severe: "Error" },
        EnvironmentType: { prod: "Information" }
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

        /** ProgressIndicator state of a pass rate (percent) against the quality gate minimum. */
        passRateState: function (value, minimum) {
            const v = Number(value);
            const min = minimum || 95;
            if (v >= min) return "Success";
            if (v >= min - 15) return "Warning";
            return "Error";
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
                case "number": return field.name === "budget" && row ? formatter.amount(value, row.currency) : formatter.number(value);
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
