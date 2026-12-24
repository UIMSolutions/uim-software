sap.ui.define([
    "uim/ps/controller/BaseController",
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
    "uim/ps/control/LinkList",
    "sap/m/MultiComboBox",
    "sap/ui/model/type/DateTime"
], function (BaseController, JSONModel, SimpleForm, Title, Item, ListItem, Label, Text, Input, TextArea, StepInput,
    Switch, DatePicker, Select, ComboBox, ObjectStatus, Link, MessagePopover, MessageItem, Button, Panel, Table,
    Column, ColumnListItem, ObjectIdentifier, DateTimePicker, LinkList, MultiComboBox, DateTime) {
    "use strict";

    const TITLE_FIELDS = ["projectDefinition", "wbsCode", "activityNumber", "milestoneNumber", "documentNumber", "name", "id"];
    // Value help texts of references: number and name of the referenced object.
    const LABEL_FIELDS = ["projectDefinition", "wbsCode", "activityNumber", "milestoneNumber", "name"];
    const PLANNED_FIELDS = ["plannedFinishDate", "plannedDate"];
    // Fields holding several keys (comma-separated) → entity set.
    const LIST_REFS = { predecessors: "network-activities" };
    // Final states: the object can no longer be changed (backend StatusPolicy.isTerminal).
    const FINAL = { projects: ["closed"], "wbs-elements": ["closed"], "network-activities": ["closed"] };
    const isFinal = (set, status) => (FINAL[set] || []).indexOf(status) >= 0;
    // Projects that keep everything belonging to them as it is (backend PsEngine.isFrozen).
    const FROZEN = ["locked", "closed"];
    // From approval on a budget is changed only with the Approve authorization; released ones are never deleted.
    const DECIDED = ["approved", "released", "locked"];

    // New object below the one shown, with the project and the WBS element filled in.
    const add = (key, icon) => ({ key: key, scope: "edit", icon: icon, handler: "_add" });

    /**
     * Lifecycle quick actions per entity set: shown in the header when the object is in one of the `from`
     * states and the user holds the scope. The backend enforces the same rules (StatusPolicy, approvals), so
     * the buttons are a convenience, not the security boundary. `confirm` asks before a final status;
     * `handler` runs a controller function instead of a status change.
     */
    const ACTIONS = {
        projects: [
            { key: "release", to: "released", from: ["created"], scope: "approve", type: "Accept", icon: "sap-icon://accept", confirm: true },
            { key: "complete", to: "technically_completed", from: ["released"], scope: "edit", type: "Emphasized", icon: "sap-icon://complete", confirm: true },
            { key: "reopen", to: "released", from: ["technically_completed"], scope: "approve", icon: "sap-icon://restart" },
            { key: "close", to: "closed", from: ["technically_completed"], scope: "approve", icon: "sap-icon://past", confirm: true },
            { key: "lock", to: "locked", from: ["created", "released"], scope: "approve", type: "Reject", icon: "sap-icon://locked", confirm: true },
            { key: "unlock", to: (data) => data.releasedAt ? "released" : "created", from: ["locked"], scope: "approve", icon: "sap-icon://unlocked" },
            add("addElement", "sap-icon://org-chart")
        ],
        "wbs-elements": [
            { key: "release", to: "released", from: ["created"], scope: "edit", type: "Accept", icon: "sap-icon://accept" },
            { key: "complete", to: "technically_completed", from: ["released"], scope: "edit", type: "Emphasized", icon: "sap-icon://complete" },
            { key: "reopen", to: "released", from: ["technically_completed"], scope: "edit", icon: "sap-icon://restart" },
            { key: "close", to: "closed", from: ["technically_completed"], scope: "edit", icon: "sap-icon://past", confirm: true },
            add("addElement", "sap-icon://org-chart"),
            add("addActivity", "sap-icon://activity-2")
        ],
        "network-activities": [
            { key: "release", to: "released", from: ["created"], scope: "edit", type: "Accept", icon: "sap-icon://accept" },
            { key: "confirmWork", to: "confirmed", from: ["released"], scope: "collaborate", type: "Emphasized", icon: "sap-icon://complete" },
            { key: "reopen", to: "released", from: ["confirmed"], scope: "edit", icon: "sap-icon://restart" },
            { key: "complete", to: "technically_completed", from: ["confirmed"], scope: "edit", icon: "sap-icon://accept" },
            { key: "close", to: "closed", from: ["confirmed", "technically_completed"], scope: "edit", icon: "sap-icon://past", confirm: true }
        ],
        milestones: [
            { key: "reach", patch: { isReached: true }, when: (data) => !data.isReached, scope: "collaborate", type: "Accept", icon: "sap-icon://flag" },
            { key: "resetMilestone", patch: { isReached: false }, when: (data) => !!data.isReached, scope: "collaborate", icon: "sap-icon://undo" }
        ],
        budgets: [
            { key: "approve", to: "approved", from: ["planned"], scope: "approve", type: "Accept", icon: "sap-icon://accept" },
            { key: "releaseBudget", to: "released", from: ["approved"], scope: "approve", type: "Accept", icon: "sap-icon://accept", confirm: true },
            { key: "backToPlanned", to: "planned", from: ["approved"], scope: "approve", icon: "sap-icon://undo" },
            { key: "lock", to: "locked", from: ["released"], scope: "approve", type: "Reject", icon: "sap-icon://locked", confirm: true },
            { key: "unlock", to: "released", from: ["locked"], scope: "approve", icon: "sap-icon://unlocked" }
        ]
    };

    // Status enumeration of the rows of the project structure and the cost report.
    const STATUS_ENUM = {
        projects: "ProjectStatus", "wbs-elements": "WBSElementStatus", "network-activities": "ActivityStatus", budgets: "BudgetStatus"
    };
    const TYPE_ENUM = { "wbs-elements": "WBSElementType", "network-activities": "ActivityType", milestones: "MilestoneCategory" };
    const ROW_ICON = { "wbs-elements": "sap-icon://org-chart", "network-activities": "sap-icon://activity-2", milestones: "sap-icon://flag" };

    return BaseController.extend("uim.ps.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, canEdit: false, errors: [], project: null, structure: null, costReport: null }), "detail");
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
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, canEdit: this.session.canEdit(this._set), canDelete: this.session.canDelete(this._set), errors: [], project: null, structure: null, costReport: null });

            if (isNew) {
                this._load = null;
                this.byId("detailPage").setBusy(false);
                this.getModel("edit").setData(Object.assign(this._defaults(), this.getOwnerComponent().takePrefill(this._set)));
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            // a slow response must not replace an object opened in the meantime
            const load = this._load = {};
            page.setBusy(true);
            try {
                const item = await this.api.get("ps/" + this._set + "/" + encodeURIComponent(this._id));
                // a locked or closed project freezes its objects
                const project = item.projectId
                    ? await this.api.get("ps/projects/" + encodeURIComponent(item.projectId)).catch(() => null) : null;
                if (load !== this._load) return;
                detail.setProperty("/project", project);
                this._show(item);
            } catch (e) {
                if (load !== this._load) return;
                this.showError(e);
                if (e.status === 404) this.navBack();
            } finally {
                if (load === this._load) page.setBusy(false);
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
                detail.setProperty("/subtitle", singular + " · " + data.id);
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
            const project = this._set === "projects" ? data : detail.getProperty("/project");
            const frozen = !isNew && !!project && FROZEN.indexOf(project.status) >= 0;
            const decided = !isNew && this._set === "budgets" && DECIDED.indexOf(data.status) >= 0;
            detail.setProperty("/frozen", frozen);
            detail.setProperty("/notice", frozen
                ? this.text("detail.frozen", [project.projectDefinition, this.formatter.enumText(bundle, "ProjectStatus", project.status)])
                : (decided && !this.session.can("approve") ? this.text("detail.budgetDecided") : ""));
            detail.setProperty("/canEdit", isNew ? this.session.canCreate()
                : this.session.canEdit(this._set) && !frozen && !isFinal(this._set, data.status) && (!decided || this.session.can("approve")));
            detail.setProperty("/canDelete", this.session.canDelete() && !frozen && !isFinal(this._set, data.status)
                && !(this._set === "budgets" && ["released", "locked"].indexOf(data.status) >= 0));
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
            // The objects of a frozen project have no actions; the project itself can still be unlocked.
            const actions = this._set !== "projects" && this.getModel("detail").getProperty("/frozen") ? [] : (ACTIONS[this._set] || []);
            const applies = (a) => a.from ? a.from.indexOf(data.status) >= 0
                : (a.when ? a.when(data) : !this.getModel("detail").getProperty("/frozen") && !isFinal(this._set, data.status));
            actions.filter((a) => can[a.scope] && applies(a)).forEach((a, index) => {
                const target = typeof a.to === "function" ? a.to(data) : a.to;
                const button = new Button({
                    text: this.text("action." + a.key),
                    type: a.type || "Default",
                    icon: a.icon,
                    tooltip: target ? this.formatter.enumText(this.getBundle(), status.enum, target) : this.text("action." + a.key),
                    press: async () => {
                        if (a.handler) {
                            this[a.handler](data, a.key);
                        } else if (a.patch) {
                            this._change(a.patch, "msg.saved", () => [this.setTitle(this._set, false)]);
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

        /** Structure and cost report of a project. */
        _loadInsights: async function () {
            if (this._set !== "projects") {
                return;
            }
            const detail = this.getModel("detail");
            const id = this._id;
            const get = (analysis) => this.api.get("ps/projects/" + encodeURIComponent(id) + "/" + analysis).catch(() => null);
            const [structure, costReport] = await Promise.all([get("structure"), get("cost-report")]);
            if (this._set !== "projects" || id !== this._id) {
                return;
            }
            if (structure) structure.entries.forEach((e) => { e.indent = "\u2003".repeat(Math.max(0, e.depth)); });
            detail.setProperty("/structure", structure);
            detail.setProperty("/costReport", costReport);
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
            if (set === "milestones") {
                return status === "reached" ? this.text("field.isReached") : "";
            }
            return this.formatter.enumText(this.getBundle(), STATUS_ENUM[set], status);
        },

        rowStatusState: function (set, status) {
            return set === "milestones" ? (status === "reached" ? "Success" : "None") : this.formatter.statusState(status, STATUS_ENUM[set]);
        },

        rowTypeText: function (set, type) {
            return this.formatter.enumText(this.getBundle(), TYPE_ENUM[set], type);
        },

        rowIcon: function (set) {
            return ROW_ICON[set] || "";
        },

        formatUsage: function (value) {
            return this.formatter.number(value) + " %";
        },

        /** WBS code and fiscal year a budget is limited to. */
        formatBudgetArea: function (wbsCode, fiscalYear) {
            return [wbsCode || this.text("insight.wholeProject"), fiscalYear].filter(Boolean).join(" \u00b7 ");
        },

        onInsightPress: function (event) {
            const row = event.getSource().getBindingContext("detail").getObject();
            this._open(row.entitySet, row.id);
        },

        _open: function (set, id) {
            this.getRouter().navTo("detail", { set: set, id: encodeURIComponent(id) });
        },

        /** New WBS element or activity below the project / WBS element shown. */
        _add: function (data, key) {
            const set = key === "addActivity" ? "network-activities" : "wbs-elements";
            const prefill = { projectId: this._set === "projects" ? data.id : data.projectId };
            if (this._set === "wbs-elements") {
                prefill[set === "wbs-elements" ? "parentId" : "wbsElementId"] = data.id;
            }
            this.getOwnerComponent().setPrefill(set, prefill);
            this.getRouter().navTo("detail", { set: set, id: "new" });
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
            this._refillers = [];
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
         * e.g. a project shows its WBS elements, activities, milestones, costs and budgets. Loaded lazily with a field
         * filter; tables without entries stay hidden.
         */
        _relatedSections: function () {
            const bundle = this.getBundle();
            const sets = this.getModel("meta").getProperty("/entitySets") || [];
            const panels = [];
            sets.forEach((meta) => {
                const refFields = meta.fields.filter((f) => f.ref === this._set);
                refFields.forEach((refField) => {
                    const cols = meta.fields.filter((f) => f.column && f.name !== refField.name && !f.ref).slice(0, 5);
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
                                    : new Text({ text: { parts: ["rel>" + f.name, "rel>currency"], formatter: (v, c) => this.formatter.display(bundle, f, v, { currency: c }) } })))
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
                    this.api.get("ps/" + meta.entitySet, filter).then((r) => {
                        model.setProperty("/items", r.resources);
                        panel.setHeaderText(this.text("related.count", [title, r.total]));
                        panel.setVisible(r.total > 0);
                    }).catch(() => null);
                    panels.push(panel);
                });
            });
            return panels;
        },

        /**
         * Without the Edit authorization the project team changes only the fields named in the metadata (teamFields).
         * An object stays in its project, and the status is changed with the lifecycle actions.
         */
        _mayChange: function (f) {
            const isNew = this.getModel("detail").getProperty("/isNew");
            if (!isNew && (f.name === "projectId" || f.name === "status")) {
                return false;
            }
            return this.session.can("edit") || (this._meta.teamFields || []).indexOf(f.name) >= 0;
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
                form.addContent(new Label({ text: this.formatter.fieldLabel(bundle, f.name, this._set), required: editable && this._mayChange(f) && f.required }));
                const control = editable && this._mayChange(f) ? this._editor(f) : this._display(f);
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
                const keys = this._keys(this.getModel("edit").getProperty("/" + f.name));
                if (!keys.length) {
                    return new Text({ text: "–" });
                }
                const links = keys.map((key) => new Link({ text: key, press: () => this._open(LIST_REFS[f.name], key) }).addStyleClass("sapUiSmallMarginEnd"));
                this._loadRef(LIST_REFS[f.name]).then((items) => keys.forEach((key, i) => {
                    const target = items.find((it) => it.id === key);
                    if (target && target.label && !links[i].isDestroyed()) links[i].setText(target.label);
                }));
                return new LinkList({ wrap: "Wrap", items: links });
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
                        textAlign: "End",
                        description: this.formatter.isAmount(f.name) ? "{edit>/currency}" : this.formatter.unitBinding(f.name)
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
                        value: "{" + path + "}", rows: 4, width: "100%", growing: true, growingMaxLines: 12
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
                        maxLength: f.length || 0
                    });
            }
        },

        /** Value help for references to other entity sets (same tenant). */
        _refEditor: function (f, path) {
            const combo = new ComboBox({ selectedKey: "{" + path + "}", width: "100%", showSecondaryValues: true, filterSecondaryValues: true });
            this._loadRef(f.ref).then((items) => {
                const fill = () => {
                    combo.destroyItems();
                    combo.addItem(new ListItem({ key: "", text: "" }));
                    this._ofProject(f.ref, items).forEach((it) => combo.addItem(new ListItem({ key: it.id, text: it.label || it.id, additionalText: it.id })));
                    combo.setSelectedKey(this.getModel("edit").getProperty("/" + f.name));
                };
                fill();
                this._refillers.push(fill);
            });
            if (f.name === "projectId") {
                // WBS elements and activities are offered for the chosen project only
                combo.attachSelectionChange(() => setTimeout(() => this._refillers.forEach((refill) => refill()), 0));
            }
            return combo;
        },

        /** Objects of the same project as the one edited (projects themselves are not limited), without the object itself. */
        _ofProject: function (set, items) {
            const data = this.getModel("edit").getData();
            return items.filter((it) => (set === "projects" || !data.projectId || it.projectId === data.projectId)
                && !(set === this._set && it.id === data.id));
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
                this._ofProject(LIST_REFS[f.name], items).forEach((it) => box.addItem(new ListItem({ key: it.id, text: it.label || it.id, additionalText: it.id })));
                box.setSelectedKeys(this._keys(edit.getProperty("/" + f.name)));
            });
            return box;
        },

        _loadRef: function (set) {
            if (!this._refCache[set]) {
                this._refCache[set] = this.api.get("ps/" + set, { $top: 1000, orderby: "id" })
                    .then((r) => r.resources.map((x) => ({ id: x.id, status: x.status, projectId: x.projectId,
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
                    ? await this.api.post("ps/" + this._set, payload)
                    : await this.api.put("ps/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
            this._meta.fields.filter((f) => !f.system && this._mayChange(f)).forEach((f) => {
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
                await this.api.del("ps/" + this._set + "/" + encodeURIComponent(this._id));
                this.toast("msg.deleted", [name]);
                this.getRouter().navTo("list", { set: this._set }, true);
            } catch (e) {
                this.showError(e);
            }
        },

        /** Quick status change; backend errors (e.g. a status that is not allowed) are shown with their details. */
        _setStatus: function (status) {
            const statusField = this._meta.fields.find((f) => f.name === "status");
            return this._change({ status: status }, "msg.statusChanged",
                (saved) => [this.formatter.enumText(this.getBundle(), statusField.enum, saved.status)]);
        },

        /** Saves single fields and shows the result. */
        _change: async function (values, messageKey, messageArgs) {
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const saved = await this.api.put("ps/" + this._set + "/" + encodeURIComponent(this._id), values);
                this._show(saved);
                this.toast(messageKey, messageArgs(saved));
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        }
    });
});
