sap.ui.define([
    "sap/ui/core/format/DateFormat",
    "sap/ui/core/format/NumberFormat"
], function (DateFormat, NumberFormat) {
    "use strict";

    // Semantic colors per enumeration (Fiori 3 value states: Success / Warning / Error / Information / None).
    // Values are interpreted per enum: "open" is a warning for alerts, "enabled" a success for rules.
    const STATES = {
        Severity: { informational: "None", low: "Information", medium: "Warning", high: "Error", critical: "Error" },
        AlertStatus: { open: "Error", acknowledged: "Warning", investigating: "Warning", escalated: "Information", resolved: "Success", falsePositive: "None" },
        IncidentStatus: { open: "Error", investigating: "Warning", contained: "Information", eradicated: "Information", recovered: "Success", closed: "Success" },
        EventStatus: { received: "None", processed: "Information", correlated: "Warning", suppressed: "None", archived: "None" },
        EventOutcome: { unknown: "None", success: "Success", failure: "Error" },
        RuleStatus: { draft: "None", testing: "Warning", enabled: "Success", disabled: "None", retired: "None" },
        IndicatorStatus: { active: "Error", expired: "None", revoked: "None" },
        Confidence: { low: "None", medium: "Information", high: "Warning" },
        TlpLevel: { clear: "None", green: "Success", amber: "Warning", red: "Error" },
        AssetStatus: { active: "Success", maintenance: "Warning", decommissioned: "None" },
        AssetCriticality: { low: "None", medium: "Information", high: "Warning", critical: "Error" }
    };
    // Units of numeric fields.
    const PERCENT_FIELDS = ["riskScore"];
    const SECOND_FIELDS = ["windowSeconds"];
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

        /** Unit binding of a numeric field: "%" for scores, "s" for time windows, "" otherwise. */
        unitBinding: function (name) {
            if (PERCENT_FIELDS.indexOf(name) >= 0) return "%";
            if (SECOND_FIELDS.indexOf(name) >= 0) return "s";
            return "";
        },

        /** Value state of a rate (percent, e.g. SLA compliance) against a minimum (default 95). */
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
                    if (SECOND_FIELDS.indexOf(field.name) >= 0) return formatter.duration(value);
                    return formatter.number(value);
                default: return String(value);
            }
        },

        /** "45 s", "10 min", "2 h", "1 d" of a duration in seconds. */
        duration: function (seconds) {
            const s = Number(seconds) || 0;
            if (s >= 86400 && s % 86400 === 0) return formatter.number(s / 86400) + " d";
            if (s >= 3600 && s % 3600 === 0) return formatter.number(s / 3600) + " h";
            if (s >= 60 && s % 60 === 0) return formatter.number(s / 60) + " min";
            return formatter.number(s) + " s";
        },

        /** Relative time ("5 minutes ago") of an ISO timestamp, for notifications and timelines. */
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

        /** Value state of a risk score 0..100. */
        riskState: function (score) {
            const v = Number(score) || 0;
            if (v >= 80) return "Error";
            if (v >= 50) return "Warning";
            if (v > 0) return "Information";
            return "None";
        },

        /** "ACME Corp SOC (acme)"; just the key if both are equal. */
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
