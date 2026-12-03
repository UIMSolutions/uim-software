sap.ui.define([], function () {
    "use strict";

    /*
     * Metadata for the generic list report / object page.
     * Labels: i18n "field.<name>", enum texts: "enum.<enum>.<value>", titles: "entity.<key>.singular|plural".
     * Field types: text, textarea, date, datetime, number, bool, enum, ref (reference to another collection), tags.
     */
    var ENUMS = {
        equipmentStatus: ["active", "inactive", "inMaintenance", "decommissioned", "underReview", "reserved"],
        criticality: ["low", "medium", "high", "veryHigh"],
        modelCategory: ["mechanical", "electrical", "electronic", "hydraulic", "pneumatic", "rotating", "structural", "instrumentation", "custom"],
        locationType: ["functional", "spatial", "processRelated", "system"],
        locationStatus: ["active", "inactive", "underConstruction", "decommissioned"],
        failureSeverity: ["critical", "major", "moderate", "minor", "negligible"],
        failureCategory: ["mechanical", "electrical", "instrumentation", "processRelated", "structural", "corrosion", "fatigue", "wear", "external", "other"],
        riskClass: ["low", "medium", "high"],
        assessmentType: ["riskCriticality", "fmea", "rcm", "checklist"],
        assessmentStatus: ["draft", "inProgress", "completed", "approved", "rejected", "archived"],
        instructionType: ["maintenance", "inspection", "repair", "replacement", "calibration", "lubrication", "cleaning", "testing"],
        instructionPriority: ["critical", "high", "medium", "low"],
        functionStatus: ["operational", "degraded", "failed", "unknown"],
        indicatorType: ["temperature", "pressure", "vibration", "humidity", "voltage", "current", "rpm", "flowRate", "oilAnalysis", "corrosionRate", "custom"],
        indicatorStatus: ["normal", "warning", "critical", "unknown"]
    };

    var audit = { title: "section.admin", fields: ["id", "createdBy", "createdAt", "modifiedBy", "modifiedAt"] };

    var ENTITIES = {
        equipment: {
            icon: "sap-icon://machine",
            status: "status", highlight: "criticality",
            columns: ["name", "serialNumber", "modelId", "locationId", "criticality", "status", "nextMaintenanceDate"],
            sections: [
                { title: "section.general", fields: ["name", "description", "serialNumber", "manufacturer", "modelId", "locationId", "operatorId", "status", "criticality"] },
                { title: "section.maintenance", fields: ["maintenanceStrategy", "lastMaintenanceDate", "nextMaintenanceDate", "firmwareVersion"] },
                { title: "section.lifecycle", fields: ["installationDate", "commissioningDate", "warrantyEndDate"] },
                audit
            ]
        },
        models: {
            icon: "sap-icon://product",
            status: "category",
            columns: ["name", "manufacturer", "modelNumber", "category", "version", "isPublished"],
            sections: [
                { title: "section.general", fields: ["name", "description", "manufacturer", "category", "modelNumber", "version", "isPublished"] },
                { title: "section.standards", fields: ["templateId", "isoStandard", "supportedIndicators"] },
                audit
            ]
        },
        locations: {
            icon: "sap-icon://functional-location",
            status: "status",
            columns: ["name", "locationType", "parentLocationId", "building", "status"],
            sections: [
                { title: "section.general", fields: ["name", "description", "locationType", "status", "parentLocationId"] },
                { title: "section.address", fields: ["address", "building", "floor", "room", "latitude", "longitude"] },
                audit
            ]
        },
        "failure-modes": {
            icon: "sap-icon://quality-issue",
            status: "riskClass", highlight: "riskClass",
            columns: ["name", "equipmentId", "severity", "category", "riskPriorityNumber", "riskClass"],
            sections: [
                { title: "section.general", fields: ["name", "description", "modelId", "equipmentId", "category"] },
                { title: "section.fmea", fields: ["severity", "occurrenceProbability", "detectability", "riskPriorityNumber", "riskClass"] },
                { title: "section.analysis", fields: ["cause", "effect", "detection", "mitigation"] },
                audit
            ]
        },
        assessments: {
            icon: "sap-icon://inspection",
            status: "status",
            columns: ["name", "assessmentType", "equipmentId", "score", "riskLevel", "status", "nextReviewDate"],
            sections: [
                { title: "section.general", fields: ["name", "description", "assessmentType", "status", "templateId", "equipmentId", "modelId", "locationId"] },
                { title: "section.result", fields: ["score", "riskLevel", "likelihood", "consequence"] },
                { title: "section.approval", fields: ["assessedBy", "approvedBy", "assessmentDate", "nextReviewDate"] },
                audit
            ]
        },
        instructions: {
            icon: "sap-icon://work-history",
            status: "priority",
            columns: ["name", "instructionType", "equipmentId", "priority", "estimatedDuration", "effectiveDate"],
            sections: [
                { title: "section.general", fields: ["name", "description", "instructionType", "priority", "version", "modelId", "equipmentId"] },
                { title: "section.execution", fields: ["steps", "safetyNotes", "requiredTools", "estimatedDuration"] },
                { title: "section.approval", fields: ["publishedBy", "effectiveDate"] },
                audit
            ]
        },
        functions: {
            icon: "sap-icon://process",
            status: "status",
            columns: ["name", "equipmentId", "performanceStandard", "redundancy", "status"],
            sections: [
                { title: "section.general", fields: ["name", "description", "status", "equipmentId", "modelId", "locationId"] },
                { title: "section.rcm", fields: ["operatingContext", "performanceStandard", "failureDefinition", "redundancy"] },
                audit
            ]
        },
        indicators: {
            icon: "sap-icon://measurement-document",
            status: "status", highlight: "status",
            columns: ["name", "equipmentId", "indicatorType", "value", "unit", "status", "measuredAt"],
            sections: [
                { title: "section.general", fields: ["name", "description", "indicatorType", "equipmentId", "modelId"] },
                { title: "section.measurement", fields: ["value", "unit", "thresholdWarning", "thresholdCritical", "status", "measuredAt"] },
                audit
            ]
        }
    };

    var FIELDS = {
        id: { type: "text", createOnly: true },
        name: { type: "text", required: true },
        description: { type: "textarea" },
        serialNumber: { type: "text", required: true },
        manufacturer: { type: "text" },
        modelId: { type: "ref", target: "models" },
        locationId: { type: "ref", target: "locations" },
        parentLocationId: { type: "ref", target: "locations" },
        equipmentId: { type: "ref", target: "equipment" },
        operatorId: { type: "text" },
        status: { type: "enum" }, // enum resolved per entity below
        criticality: { type: "enum", enumName: "criticality" },
        maintenanceStrategy: { type: "text" },
        lastMaintenanceDate: { type: "date" },
        nextMaintenanceDate: { type: "date" },
        installationDate: { type: "date" },
        commissioningDate: { type: "date" },
        warrantyEndDate: { type: "date" },
        firmwareVersion: { type: "text" },
        category: { type: "enum" },
        modelNumber: { type: "text" },
        version: { type: "text" },
        templateId: { type: "text" },
        isoStandard: { type: "text" },
        isPublished: { type: "bool" },
        supportedIndicators: { type: "tags" },
        locationType: { type: "enum", enumName: "locationType" },
        address: { type: "text" },
        building: { type: "text" },
        floor: { type: "text" },
        room: { type: "text" },
        latitude: { type: "text" },
        longitude: { type: "text" },
        severity: { type: "enum", enumName: "failureSeverity" },
        occurrenceProbability: { type: "number", min: 0, max: 10 },
        detectability: { type: "number", min: 0, max: 10 },
        riskPriorityNumber: { type: "number", min: 0, max: 1000 },
        riskClass: { type: "enum", enumName: "riskClass", readOnly: true },
        cause: { type: "textarea" },
        effect: { type: "textarea" },
        detection: { type: "textarea" },
        mitigation: { type: "textarea" },
        assessmentType: { type: "enum", enumName: "assessmentType" },
        score: { type: "number", min: 0, max: 100 },
        riskLevel: { type: "text" },
        likelihood: { type: "text" },
        consequence: { type: "text" },
        assessedBy: { type: "text" },
        approvedBy: { type: "text" },
        assessmentDate: { type: "date" },
        nextReviewDate: { type: "date" },
        instructionType: { type: "enum", enumName: "instructionType" },
        priority: { type: "enum", enumName: "instructionPriority" },
        steps: { type: "textarea" },
        safetyNotes: { type: "textarea" },
        requiredTools: { type: "text" },
        estimatedDuration: { type: "text" },
        publishedBy: { type: "text" },
        effectiveDate: { type: "date" },
        operatingContext: { type: "text" },
        performanceStandard: { type: "text" },
        failureDefinition: { type: "text" },
        redundancy: { type: "text" },
        indicatorType: { type: "enum", enumName: "indicatorType" },
        value: { type: "text" },
        unit: { type: "text" },
        thresholdWarning: { type: "text" },
        thresholdCritical: { type: "text" },
        measuredAt: { type: "datetime" },
        createdBy: { type: "text", readOnly: true },
        createdAt: { type: "datetime", readOnly: true },
        modifiedBy: { type: "text", readOnly: true },
        modifiedAt: { type: "datetime", readOnly: true }
    };

    // Entity specific enum bindings for shared field names.
    var STATUS_ENUM = {
        equipment: "equipmentStatus", locations: "locationStatus", assessments: "assessmentStatus",
        functions: "functionStatus", indicators: "indicatorStatus"
    };
    var CATEGORY_ENUM = { models: "modelCategory", "failure-modes": "failureCategory" };
    var READ_ONLY = { indicators: ["status"] };

    return {
        ENUMS: ENUMS,
        keys: Object.keys(ENTITIES),

        has: function (key) {
            return Object.prototype.hasOwnProperty.call(ENTITIES, key);
        },

        get: function (key) {
            return ENTITIES[key];
        },

        /** Field metadata resolved for one entity. */
        field: function (entityKey, name) {
            var f = Object.assign({ name: name }, FIELDS[name] || { type: "text" });
            if (name === "status") { f.enumName = STATUS_ENUM[entityKey]; }
            if (name === "category") { f.enumName = CATEGORY_ENUM[entityKey]; }
            if ((READ_ONLY[entityKey] || []).indexOf(name) >= 0) { f.readOnly = true; }
            if (f.type === "enum") { f.values = ENUMS[f.enumName] || []; }
            return f;
        },

        url: function (key, id) {
            return "/api/v1/asset-performance/" + key + (id ? "/" + encodeURIComponent(id) : "");
        }
    };
});
