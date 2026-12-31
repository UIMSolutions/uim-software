sap.ui.define([
    "uim/asp/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/layout/form/SimpleForm",
    "sap/ui/core/Title",
    "sap/ui/core/Item",
    "sap/ui/core/ListItem",
    "sap/m/Label",
    "sap/m/Text",
    "sap/m/Input",
    "sap/m/TextArea",
    "sap/m/StepInput",
    "sap/m/Switch",
    "sap/m/DatePicker",
    "sap/m/Select",
    "sap/m/ComboBox",
    "sap/m/ObjectStatus",
    "sap/m/Link",
    "sap/m/MessagePopover",
    "sap/m/MessageItem",
    "sap/m/Button",
    "sap/m/Panel",
    "sap/m/Table",
    "sap/m/Column",
    "sap/m/ColumnListItem",
    "sap/m/ObjectIdentifier",
    "sap/m/DateTimePicker",
    "sap/m/HBox",
    "sap/m/MultiComboBox",
    "sap/ui/model/type/DateTime"
], function (BaseController, JSONModel, SimpleForm, Title, Item, ListItem, Label, Text, Input, TextArea, StepInput,
    Switch, DatePicker, Select, ComboBox, ObjectStatus, Link, MessagePopover, MessageItem, Button, Panel, Table,
    Column, ColumnListItem, ObjectIdentifier, DateTimePicker, HBox, MultiComboBox, DateTime) {
    "use strict";

    const TITLE_FIELDS = ["equipmentNumber", "locationNumber", "modelNumber", "instructionNumber", "name", "id"];
    const DISPLAY_FIELDS = ["name", "revision"];
    // Value help texts of references: number and name of the referenced object.
    const LABEL_FIELDS = ["equipmentNumber", "locationNumber", "modelNumber", "instructionNumber", "name"];
    const PLANNED_FIELDS = ["dueDate", "nextReviewDate", "nextMaintenanceDate"];
    // Input hints of long text fields with a format.
    const HINTS = { steps: "detail.stepsHint", supportedIndicators: "detail.indicatorsHint" };
    // Fields holding several keys (comma-separated) → entity set.
    const LIST_REFS = {};
    // Objects with a release lifecycle (ReleaseStatus): released versions are locked, only status changes remain.
    const RELEASABLE = ["instructions"];
    // Final states: the object can no longer be changed (backend StatusPolicy.isTerminal).
    const FINAL = {
        locations: ["decommissioned"], equipment: ["decommissioned"], models: ["obsolete"], instructions: ["obsolete"],
        "failure-modes": ["closed"], assessments: ["archived"]
    };
    const isFinal = (set, status) => (FINAL[set] || []).indexOf(status) >= 0;
    // Approved assessments are the basis of the equipment criticality and sealed as well (backend isLockedWhenApproved).
    const isLocked = (set, status) => (RELEASABLE.indexOf(set) >= 0 && status === "released") || (set === "assessments" && status === "approved");

    // New failure mode / assessment for the equipment shown.
    const reportFailure = { key: "reportFailure", scope: "collaborate", icon: "sap-icon://quality-issue", handler: "_reportFailure" };
    const assess = { key: "assess", scope: "collaborate", icon: "sap-icon://inspection", handler: "_assess" };

    /**
     * Lifecycle quick actions per entity set: shown in the header when the object is in one of the `from`
     * states and the user holds the scope. The backend enforces the same rules (StatusPolicy, approvals), so
     * the buttons are a convenience, not the security boundary. `confirm` asks before a final status;
     * `handler` runs a controller function instead of a status change.
     */
    const ACTIONS = {
        locations: [
            { key: "activate", to: "active", from: ["underConstruction", "inactive"], scope: "edit", type: "Accept", icon: "sap-icon://begin" },
            { key: "deactivate", to: "inactive", from: ["active"], scope: "edit", icon: "sap-icon://pause" },
            { key: "decommission", to: "decommissioned", from: ["underConstruction", "active", "inactive"], scope: "approve", type: "Reject", icon: "sap-icon://past", confirm: true }
        ],
        models: [
            { key: "publish", to: "published", from: ["draft"], scope: "approve", type: "Accept", icon: "sap-icon://approvals", confirm: true },
            { key: "backToDraft", to: "draft", from: ["published"], scope: "edit", icon: "sap-icon://undo" },
            { key: "obsolete", to: "obsolete", from: ["draft", "published"], scope: "approve", type: "Reject", icon: "sap-icon://past", confirm: true }
        ],
        equipment: [
            { key: "commission", to: "active", from: ["planned"], scope: "edit", type: "Accept", icon: "sap-icon://begin" },
            { key: "startMaintenance", to: "inMaintenance", from: ["active", "standby"], scope: "edit", icon: "sap-icon://wrench" },
            { key: "backInService", to: "active", from: ["inMaintenance", "standby"], scope: "edit", type: "Accept", icon: "sap-icon://accept" },
            { key: "standby", to: "standby", from: ["active", "inMaintenance"], scope: "edit", icon: "sap-icon://pause" },
            { key: "decommission", to: "decommissioned", from: ["planned", "active", "inMaintenance", "standby"], scope: "approve", type: "Reject", icon: "sap-icon://past", confirm: true },
            reportFailure,
            assess
        ],
        "failure-modes": [
            { key: "analyze", to: "analyzed", from: ["identified"], scope: "collaborate", icon: "sap-icon://inspection" },
            { key: "planMitigation", to: "mitigationPlanned", from: ["identified", "analyzed"], scope: "collaborate", icon: "sap-icon://task" },
            { key: "mitigate", to: "mitigated", from: ["mitigationPlanned"], scope: "collaborate", type: "Accept", icon: "sap-icon://accept" },
            { key: "acceptRisk", to: "accepted", from: ["identified", "analyzed", "mitigationPlanned"], scope: "approve", icon: "sap-icon://approvals", confirm: true },
            { key: "reopen", to: "analyzed", from: ["accepted"], scope: "approve", icon: "sap-icon://restart" },
            { key: "close", to: "closed", from: ["identified", "analyzed", "mitigationPlanned", "mitigated", "accepted"], scope: "edit", icon: "sap-icon://locked", confirm: true }
        ],
        assessments: [
            { key: "start", to: "inProgress", from: ["draft", "rejected"], scope: "collaborate", icon: "sap-icon://begin" },
            { key: "complete", to: "completed", from: ["draft", "inProgress"], scope: "collaborate", type: "Emphasized", icon: "sap-icon://paper-plane" },
            { key: "approve", to: "approved", from: ["completed"], scope: "approve", type: "Accept", icon: "sap-icon://accept", confirm: true },
            { key: "reject", to: "rejected", from: ["completed"], scope: "approve", type: "Reject", icon: "sap-icon://decline", confirm: true },
            { key: "archive", to: "archived", from: ["approved", "rejected"], scope: "approve", icon: "sap-icon://attachment-zip-file", confirm: true }
        ],
        instructions: [
            { key: "submitReview", to: "inReview", from: ["draft"], scope: "edit", icon: "sap-icon://paper-plane" },
            { key: "release", to: "released", from: ["inReview"], scope: "approve", type: "Accept", icon: "sap-icon://approvals", confirm: true },
            { key: "backToDraft", to: "draft", from: ["inReview"], scope: "edit", icon: "sap-icon://undo" },
            { key: "revise", to: "inReview", from: ["released"], scope: "approve", icon: "sap-icon://edit" },
            { key: "obsolete", to: "obsolete", from: ["draft", "inReview", "released"], scope: "approve", type: "Reject", icon: "sap-icon://past", confirm: true }
        ]
    };

    // Status enumeration of the rows of the insight tables.
    const STATUS_ENUM = {
        equipment: "EquipmentStatus", "failure-modes": "FailureModeStatus", assessments: "AssessmentStatus",
        instructions: "ReleaseStatus", indicators: "IndicatorStatus"
    };

    return BaseController.extend("uim.asp.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, canEdit: false, errors: [], riskProfile: null, installed: null }), "detail");
            this._refCache = {};
            this.getRouter().getRoute("detail").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: async function (event) {
            const args = event.getParameter("arguments");
            this._set = args.set;
            this._id = decodeURIComponent(args.id);
            this._meta = this.meta(this._set);
            if (!this._meta) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            this.helpTopic = "entity_" + this._set;
            const isNew = this._id === "new";
            const detail = this.getModel("detail");
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, canEdit: this.session.canEdit(this._set), canDelete: this.session.canDelete(this._set), errors: [], riskProfile: null, installed: null });

            if (isNew) {
                this.getModel("edit").setData(Object.assign(this._defaults(), this.getOwnerComponent().takePrefill(this._set)));
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("asset-strategy-performance/" + this._set + "/" + encodeURIComponent(this._id));
                this._original = item;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(item)));
                this._updateHeader();
                this._buildForms(false);
                this._loadInsights();
            } catch (e) {
                this.showError(e);
                if (e.status === 404) this.navBack();
            } finally {
                page.setBusy(false);
            }
        },

        _defaults: function () {
            const data = {};
            this._meta.fields.filter((f) => !f.system).forEach((f) => {
                if (f.default !== undefined) data[f.name] = f.default;
                else if (f.type === "boolean") data[f.name] = false;
                else if (f.type === "integer" || f.type === "number") data[f.name] = 0;
                else data[f.name] = "";
            });
            return data;
        },

        _updateHeader: function () {
            const bundle = this.getBundle();
            const data = this.getModel("edit").getData();
            const detail = this.getModel("detail");
            const singular = this.setTitle(this._set, false);
            if (detail.getProperty("/isNew")) {
                detail.setProperty("/title", this.text("detail.newTitle", [singular]));
                detail.setProperty("/subtitle", this.text("entity." + this._set + ".description"));
            } else {
                const titleField = TITLE_FIELDS.find((n) => data[n]);
                detail.setProperty("/title", [data[titleField], titleField !== "name" ? data.name : ""].filter(Boolean).join(" \u2013 ") || singular);
                detail.setProperty("/subtitle", singular + (data.revision ? " · " + this.text("detail.revision", [data.revision]) : "") + " · " + data.id);
            }
            const status = this._meta.fields.find((f) => f.name === "status");
            if (status && data.status) {
                detail.setProperty("/statusText", this.formatter.enumText(bundle, status.enum, data.status));
                detail.setProperty("/statusState", this.formatter.statusState(data.status, status.enum));
                detail.setProperty("/statusIcon", this.formatter.statusIcon(data.status, status.enum));
            } else {
                detail.setProperty("/statusText", "");
            }
            const planned = this._meta.fields.find((f) => PLANNED_FIELDS.indexOf(f.name) >= 0);
            detail.setProperty("/planned", planned && data[planned.name] ? this.formatter.display(bundle, planned, data[planned.name]) : "");
            const isNew = detail.getProperty("/isNew");
            detail.setProperty("/locked", !isNew && isLocked(this._set, data.status));
            detail.setProperty("/canEdit", this.session.canEdit(this._set) && (isNew || (!isFinal(this._set, data.status) && !isLocked(this._set, data.status))));
            detail.setProperty("/canDelete", this.session.canDelete(this._set) && (isNew || data.status !== "released"));
            this._renderActions(data);
        },

        /** Lifecycle quick actions (see ACTIONS) inserted before Edit / Delete in the title bar. */
        _renderActions: function (data) {
            const title = this.byId("detailTitle");
            (this._actionButtons || []).forEach((b) => { title.removeAction(b); b.destroy(); });
            this._actionButtons = [];
            if (this.getModel("detail").getProperty("/isNew") || this.getModel("detail").getProperty("/editMode")) {
                return;
            }
            const can = this.getModel("session").getProperty("/can");
            const status = this._meta.fields.find((f) => f.name === "status");
            const actions = ACTIONS[this._set] || [];
            actions.filter((a) => can[a.scope] && (a.from ? a.from.indexOf(data.status) >= 0 : !isFinal(this._set, data.status))).forEach((a, index) => {
                const target = a.to;
                const button = new Button({
                    text: this.text("action." + a.key),
                    type: a.type || "Default",
                    icon: a.icon,
                    tooltip: target ? this.formatter.enumText(this.getBundle(), status.enum, target) : this.text("action." + a.key),
                    press: async () => {
                        if (a.handler) {
                            this[a.handler](data);
                        } else if (!a.confirm || await this.confirm("action.confirmFinal", [this.getModel("detail").getProperty("/title"),
                            this.formatter.enumText(this.getBundle(), status.enum, target)])) {
                            this._setStatus(target);
                        }
                    }
                });
                title.insertAction(button, index);
                this._actionButtons.push(button);
            });
        },

        /**
         * Asset insights: risk profile of a piece of equipment (failure modes by RPN, indicators, assessments,
         * instructions) and the equipment installed at a location and below it.
         */
        _loadInsights: async function () {
            const detail = this.getModel("detail");
            const set = this._set;
            const id = this._id;
            const still = () => set === this._set && id === this._id;
            const get = (path) => this.api.get("asset-strategy-performance/" + path).catch(() => null);
            if (set === "equipment") {
                const profile = await get("equipment/" + encodeURIComponent(id) + "/risk-profile");
                if (profile && still()) detail.setProperty("/riskProfile", profile);
            }
            if (set === "locations") {
                const installed = await get("locations/" + encodeURIComponent(id) + "/equipment");
                if (installed && still()) {
                    installed.entries.forEach((e) => { e.indent = "\u2003".repeat(Math.max(0, e.depth)); });
                    detail.setProperty("/installed", installed);
                }
            }
        },

        formatCount: function (pattern, count) {
            return (pattern || "").replace("{0}", count || 0);
        },

        enumText: function (enumName, value) {
            return this.formatter.enumText(this.getBundle(), enumName, value);
        },

        enumState: function (enumName, value) {
            return this.formatter.statusState(value, enumName);
        },

        /** Status text / state of an insight row: the enum follows from the entity set of the row. */
        rowStatusText: function (set, status) {
            return this.formatter.enumText(this.getBundle(), STATUS_ENUM[set] || "ReleaseStatus", status);
        },

        rowStatusState: function (set, status) {
            return this.formatter.statusState(status, STATUS_ENUM[set] || "ReleaseStatus");
        },

        formatReading: function (value, unit) {
            return value === undefined || value === null ? "" : this.formatter.number(value) + (unit ? " " + unit : "");
        },

        onInsightPress: function (event) {
            const row = event.getSource().getBindingContext("detail").getObject();
            this._open(row.entitySet || "equipment", row.id);
        },

        _open: function (set, id) {
            this.getRouter().navTo("detail", { set: set, id: encodeURIComponent(id) });
        },

        /** New failure mode for the equipment shown (FMEA). */
        _reportFailure: function (data) {
            this.getOwnerComponent().setPrefill("failure-modes", {
                name: this.text("detail.failureOf", [data.equipmentNumber || data.id]), equipmentId: data.id, modelId: data.modelId || ""
            });
            this.getRouter().navTo("detail", { set: "failure-modes", id: "new" });
        },

        /** New risk & criticality assessment for the equipment shown. */
        _assess: function (data) {
            this.getOwnerComponent().setPrefill("assessments", {
                name: this.text("detail.assessmentOf", [data.equipmentNumber || data.id]), equipmentId: data.id, assessmentType: "riskCriticality"
            });
            this.getRouter().navTo("detail", { set: "assessments", id: "new" });
        },

        /** Runs a page action with busy indicator and central error display. */
        _run: async function (fn) {
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                await fn();
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        /** Shows a saved object in display mode. */
        _show: function (saved) {
            this._original = saved;
            this.getModel("edit").setData(JSON.parse(JSON.stringify(saved)));
            this._updateHeader();
            this._buildForms(false);
            this._loadInsights();
        },

        /** Builds the object page sections from the entity metadata (business data / administrative data). */
        _buildForms: function (editable) {
            const container = this.byId("formContainer");
            container.destroyItems();
            this._controls = {};
            const business = this._meta.fields.filter((f) => !f.system);
            const system = this._meta.fields.filter((f) => f.system && f.name !== "tenantId");

            container.addItem(this._form("detail.section.general", business, editable));
            if (!this.getModel("detail").getProperty("/isNew")) {
                if (!editable) {
                    this._relatedSections().forEach((panel) => container.addItem(panel));
                }
                container.addItem(this._form("detail.section.admin", system, false));
            }
        },

        /**
         * "Related Objects": one collapsible table per entity set that references this set (from the metadata),
         * e.g. equipment shows its functions, failure modes, assessments, instructions and indicators. Loaded lazily with a field
         * filter; tables without entries stay hidden.
         */
        _relatedSections: function () {
            const bundle = this.getBundle();
            const sets = this.getModel("meta").getProperty("/entitySets") || [];
            const panels = [];
            sets.forEach((meta) => {
                const refFields = meta.fields.filter((f) => f.ref === this._set);
                refFields.forEach((refField) => {
                    const cols = meta.fields.filter((f) => f.column && f.name !== refField.name).slice(0, 4);
                    const title = this.setTitle(meta.entitySet)
                        + (refFields.length > 1 ? " \u2013 " + this.formatter.fieldLabel(bundle, refField.name, meta.entitySet) : "");
                    const table = new Table({
                        noDataText: this.text("related.none"),
                        growing: true,
                        growingThreshold: 10,
                        popinLayout: "GridSmall",
                        columns: cols.map((f, i) => new Column({
                            header: new Text({ text: this.formatter.fieldLabel(bundle, f.name, meta.entitySet) }),
                            minScreenWidth: i < 2 ? "" : "Tablet",
                            demandPopin: i >= 2
                        }))
                    });
                    const model = new JSONModel({ items: [] });
                    table.setModel(model, "rel");
                    table.bindItems({
                        path: "rel>/items",
                        template: new ColumnListItem({
                            type: "Navigation",
                            highlight: meta.statusEnum ? { path: "rel>status", formatter: (v) => this.formatter.statusState(v, meta.statusEnum) } : "None",
                            press: (e) => this.getRouter().navTo("detail", { set: meta.entitySet, id: encodeURIComponent(e.getSource().getBindingContext("rel").getProperty("id")) }),
                            cells: cols.map((f, i) => i === 0
                                ? new ObjectIdentifier({ title: "{rel>" + f.name + "}", text: "{rel>id}" })
                                : (f.type === "enum"
                                    ? new ObjectStatus({
                                        text: { path: "rel>" + f.name, formatter: (v) => this.formatter.enumText(bundle, f.enum, v) },
                                        state: { path: "rel>" + f.name, formatter: (v) => this.formatter.statusState(v, f.enum) }
                                    })
                                    : new Text({ text: { path: "rel>" + f.name, formatter: (v) => this.formatter.display(bundle, f, v) } })))
                        }),
                        templateShareable: false
                    });
                    const panel = new Panel({
                        headerText: title,
                        expandable: true,
                        expanded: true,
                        visible: false,
                        content: [table]
                    }).addStyleClass("sapUiResponsiveMargin");
                    const filter = {};
                    filter[refField.name] = this._id;
                    filter.$top = 100;
                    this.api.get("asset-strategy-performance/" + meta.entitySet, filter).then((r) => {
                        model.setProperty("/items", r.resources);
                        panel.setHeaderText(this.text("related.count", [title, r.total]));
                        panel.setVisible(r.total > 0);
                    }).catch(() => null);
                    panels.push(panel);
                });
            });
            return panels;
        },

        _form: function (titleKey, fields, editable) {
            const form = new SimpleForm({
                editable: editable,
                layout: "ColumnLayout",
                columnsM: 2,
                columnsL: 2,
                columnsXL: 3,
                labelSpanL: 12,
                labelSpanM: 12,
                title: this.text(titleKey)
            });
            const bundle = this.getBundle();
            fields.forEach((f) => {
                form.addContent(new Label({ text: this.formatter.fieldLabel(bundle, f.name, this._set), required: editable && f.required }));
                const control = editable ? this._editor(f) : this._display(f);
                this._controls[f.name] = control;
                form.addContent(control);
            });
            return form;
        },

        _display: function (f) {
            const bundle = this.getBundle();
            const path = "edit>/" + f.name;
            if (f.type === "enum") {
                return new ObjectStatus({
                    text: { path: path, formatter: (v) => this.formatter.enumText(bundle, f.enum, v) || "–" },
                    state: { path: path, formatter: (v) => this.formatter.statusState(v, f.enum) }
                });
            }
            if (LIST_REFS[f.name]) {
                const box = new HBox({ wrap: "Wrap" });
                this._keys(this.getModel("edit").getProperty("/" + f.name)).forEach((key) =>
                    box.addItem(new Link({ text: key, press: () => this._open(LIST_REFS[f.name], key) }).addStyleClass("sapUiTinyMarginEnd")));
                return box.getItems().length ? box : new Text({ text: "–" });
            }
            if (f.ref) {
                const link = new Link({
                    text: { path: path, formatter: (v) => v || "–" },
                    enabled: { path: path, formatter: (v) => !!v },
                    press: () => this._open(f.ref, this.getModel("edit").getProperty("/" + f.name))
                });
                const key = this.getModel("edit").getProperty("/" + f.name);
                if (key) {
                    this._loadRef(f.ref).then((items) => {
                        const target = items.find((it) => it.id === key);
                        if (target && target.label && !link.isDestroyed()) link.setText(target.label);
                    });
                }
                return link;
            }
            return new Text({
                text: { path: path, formatter: (v) => this.formatter.display(bundle, f, v, this.getModel("edit").getData()) },
                wrapping: true
            });
        },

        _editor: function (f) {
            const bundle = this.getBundle();
            const path = "edit>/" + f.name;
            switch (f.type) {
                case "enum":
                    return new Select({
                        selectedKey: "{" + path + "}",
                        forceSelection: !!f.default,
                        width: "100%",
                        items: (f.default ? [] : [new Item({ key: "", text: "" })]).concat(
                            f.values.map((v) => new Item({ key: v, text: this.formatter.enumText(bundle, f.enum, v) })))
                    });
                case "boolean":
                    return new Switch({ state: "{" + path + "}", customTextOn: this.text("common.yes"), customTextOff: this.text("common.no") });
                case "integer":
                    return new StepInput({
                        value: { path: path, type: "sap.ui.model.type.Integer" },
                        min: f.min !== undefined ? f.min : 0,
                        max: f.max !== undefined ? f.max : undefined,
                        description: this.formatter.unitBinding(f.name),
                        width: "100%"
                    });
                case "number":
                    return new Input({
                        value: { path: path, type: "sap.ui.model.type.Float", formatOptions: { maxFractionDigits: 2 } },
                        type: "Number",
                        description: this.formatter.unitBinding(f.name)
                    });
                case "date":
                    return new DatePicker({ value: "{" + path + "}", valueFormat: "yyyy-MM-dd", displayFormat: "medium", width: "100%" });
                case "datetime":
                    // stored in UTC, edited in the time zone of the browser (like every displayed time)
                    return new DateTimePicker({
                        value: { path: path, type: new DateTime({ style: "medium", source: { pattern: "yyyy-MM-dd'T'HH:mm:ssX" } }) },
                        width: "100%", showCurrentDateButton: true
                    });
                case "text":
                case "json":
                    return new TextArea({
                        value: "{" + path + "}", rows: 4, width: "100%", growing: true, growingMaxLines: 12,
                        placeholder: HINTS[f.name] ? this.text(HINTS[f.name]) : ""
                    });
                default:
                    if (f.ref) {
                        return this._refEditor(f, path);
                    }
                    if (LIST_REFS[f.name]) {
                        return this._listEditor(f);
                    }
                    return new Input({
                        value: "{" + path + "}",
                        placeholder: HINTS[f.name] ? this.text(HINTS[f.name]) : "",
                        maxLength: f.length || 0
                    });
            }
        },

        /** Value help for references to other entity sets (same tenant). */
        _refEditor: function (f, path) {
            const combo = new ComboBox({ selectedKey: "{" + path + "}", width: "100%", showSecondaryValues: true, filterSecondaryValues: true });
            this._loadRef(f.ref).then((items) => {
                combo.addItem(new ListItem({ key: "", text: "" }));
                items.forEach((it) => combo.addItem(new ListItem({ key: it.id, text: it.id, additionalText: it.label })));
                combo.setSelectedKey(this.getModel("edit").getProperty("/" + f.name));
            });
            return combo;
        },

        _keys: function (text) {
            return (text || "").split(",").map((k) => k.trim()).filter(Boolean);
        },

        /** Several objects of another entity set, stored as comma-separated keys. */
        _listEditor: function (f) {
            const edit = this.getModel("edit");
            const box = new MultiComboBox({ width: "100%", showSecondaryValues: true, filterSecondaryValues: true,
                selectionChange: (e) => edit.setProperty("/" + f.name, e.getSource().getSelectedKeys().join(",")) });
            this._loadRef(LIST_REFS[f.name]).then((items) => {
                items.forEach((it) => box.addItem(new ListItem({ key: it.id, text: it.id, additionalText: it.label })));
                box.setSelectedKeys(this._keys(edit.getProperty("/" + f.name)));
            });
            return box;
        },

        _loadRef: function (set) {
            if (!this._refCache[set]) {
                this._refCache[set] = this.api.get("asset-strategy-performance/" + set, { $top: 1000, orderby: "id" })
                    .then((r) => r.resources.map((x) => ({ id: x.id, status: x.status,
                        label: LABEL_FIELDS.map((n) => x[n]).filter(Boolean).slice(0, 2).join(" \u2013 ") })))
                    .catch(() => []);
            }
            return this._refCache[set];
        },

        // --- actions -----------------------------------------------------------------------
        onEdit: function () {
            this.getModel("detail").setProperty("/editMode", true);
            this._renderActions(this.getModel("edit").getData());
            this._buildForms(true);
        },

        onCancel: function () {
            if (this.getModel("detail").getProperty("/isNew")) {
                this.navBack();
                return;
            }
            this.getModel("edit").setData(JSON.parse(JSON.stringify(this._original)));
            this.getModel("detail").setProperty("/editMode", false);
            this.getModel("detail").setProperty("/errors", []);
            this._updateHeader();
            this._buildForms(false);
        },

        onSave: async function () {
            const detail = this.getModel("detail");
            const isNew = detail.getProperty("/isNew");
            const payload = this._payload();
            const page = this.byId("detailPage");
            this._clearStates();
            page.setBusy(true);
            try {
                const saved = isNew
                    ? await this.api.post("asset-strategy-performance/" + this._set, payload)
                    : await this.api.put("asset-strategy-performance/" + this._set + "/" + encodeURIComponent(this._id), payload);
                this._refCache = {};
                this.toast(isNew ? "msg.created" : "msg.saved", [this.setTitle(this._set, false)]);
                if (isNew) {
                    this.getRouter().navTo("detail", { set: this._set, id: encodeURIComponent(saved.id) }, true);
                    return;
                }
                this._original = saved;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(saved)));
                detail.setProperty("/editMode", false);
                detail.setProperty("/errors", []);
                this._updateHeader();
                this._buildForms(false);
                this._loadInsights();
            } catch (e) {
                this._applyErrors(e);
            } finally {
                page.setBusy(false);
            }
        },

        _payload: function () {
            const data = this.getModel("edit").getData();
            const payload = {};
            this._meta.fields.filter((f) => !f.system).forEach((f) => {
                if (data[f.name] !== undefined) payload[f.name] = data[f.name] === null ? "" : data[f.name];
            });
            return payload;
        },

        _clearStates: function () {
            Object.values(this._controls || {}).forEach((c) => c.setValueState && c.setValueState("None"));
        },

        /** Maps backend field errors onto the form controls and the footer message popover. */
        _applyErrors: function (error) {
            const bundle = this.getBundle();
            const messages = [];
            (error.details || []).forEach((d) => {
                const control = this._controls[d.field];
                if (control && control.setValueState) {
                    control.setValueState("Error");
                    control.setValueStateText(d.message);
                }
                messages.push({ title: d.field ? this.formatter.fieldLabel(bundle, d.field, this._set) : error.message, subtitle: d.message, type: "Error" });
            });
            if (!messages.length) {
                this.showError(error);
            }
            this.getModel("detail").setProperty("/errors", messages);
            if (messages.length) {
                setTimeout(() => this.onShowMessages(), 100);
            }
        },

        onShowMessages: function () {
            if (!this._messagePopover) {
                this._messagePopover = new MessagePopover({
                    items: { path: "detail>/errors", template: new MessageItem({ title: "{detail>title}", subtitle: "{detail>subtitle}", type: "{detail>type}" }) }
                });
                this.getView().addDependent(this._messagePopover);
            }
            this._messagePopover.openBy(this.byId("messagesButton"));
        },

        onDelete: async function () {
            const name = this.getModel("detail").getProperty("/title");
            if (!(await this.confirm("msg.confirmDelete", [name]))) {
                return;
            }
            try {
                await this.api.del("asset-strategy-performance/" + this._set + "/" + encodeURIComponent(this._id));
                this.toast("msg.deleted", [name]);
                this.getRouter().navTo("list", { set: this._set }, true);
            } catch (e) {
                this.showError(e);
            }
        },

        /** Quick status change; backend errors (e.g. a status that is not allowed) are shown with their details. */
        _setStatus: async function (status, extra) {
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const saved = await this.api.put("asset-strategy-performance/" + this._set + "/" + encodeURIComponent(this._id), Object.assign({ status: status }, extra || {}));
                this._show(saved);
                const statusField = this._meta.fields.find((f) => f.name === "status");
                this.toast("msg.statusChanged", [this.formatter.enumText(this.getBundle(), statusField.enum, saved.status)]);
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        }
    });
});
