sap.ui.define(["uim/cve/model/dialogs"], function (dialogs) {
    "use strict";

    const SEVERITIES = ["critical", "high", "medium", "low", "none"];
    const FINDING_STATUS = ["open", "inProgress", "fixed", "accepted", "falsePositive"];
    const DECISIONS = ["accepted", "falsePositive"];

    /** Form fields of the business records. Functions, because the texts depend on the current language. */
    return {
        SEVERITIES: SEVERITIES,
        FINDING_STATUS: FINDING_STATUS,
        DECISIONS: DECISIONS,

        vulnerability: () => [
            { name: "cveId", required: true },
            { name: "title", required: true },
            { name: "description", type: "area" },
            { name: "status", type: "select", options: dialogs.options("vulnerabilityStatus", ["new", "analyzing", "confirmed", "rejected"]) },
            { name: "cvssVector" },
            { name: "cwe" },
            { name: "product" },
            { name: "fixedVersion" },
            { name: "publishedOn", type: "date" },
            { name: "reference", type: "Url" },
            { name: "exploited", type: "check" }
        ],

        asset: () => [
            { name: "name", label: "assetName", required: true },
            { name: "product" },
            { name: "productVersion" },
            { name: "owner" },
            { name: "criticality", type: "select", options: dialogs.options("criticality", ["high", "medium", "low"]) }
        ],

        /** Decisions against fixing are offered to users with the permission Approve only. */
        findingStatus: (canApprove) => ({
            name: "status", type: "select",
            options: dialogs.options("findingStatus", FINDING_STATUS.filter((s) => canApprove || !DECISIONS.includes(s)))
        }),
        findingDetails: () => [
            { name: "assignee" },
            { name: "dueOn", type: "date" },
            { name: "comment", type: "area" }
        ]
    };
});
