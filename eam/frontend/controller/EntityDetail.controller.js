sap.ui.define([
    "uim/eam/controller/BaseController",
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
    "sap/m/Dialog"
], function (BaseController, JSONModel, SimpleForm, Title, Item, ListItem, Label, Text, Input, TextArea, StepInput,
    Switch, DatePicker, Select, ComboBox, ObjectStatus, Link, MessagePopover, MessageItem, Button, Panel, Table,
    Column, ColumnListItem, ObjectIdentifier, DateTimePicker, Dialog) {
    "use strict";

    const TITLE_FIELDS = ["orderNumber", "notificationNumber", "planNumber", "equipmentNumber", "locationLabel", "workCenterCode",
        "materialNumber", "name", "id"];
    const DISPLAY_FIELDS = ["name", "equipmentId", "functionalLocationId", "workCenterId", "maintenancePlanId"];
    // Value help texts of references: number and name of the referenced object.
    const LABEL_FIELDS = ["orderNumber", "notificationNumber", "planNumber", "equipmentNumber", "locationLabel", "workCenterCode",
        "materialNumber", "name"];

    /**
     * Lifecycle quick actions per entity set: shown in the header when the object is in one of the `from`
     * states and the user holds the scope. The backend enforces the same rules (state machines, supervisor
     * decisions, open orders, work center on release), so the buttons are a convenience, not the security
     * boundary. `prompt` asks for a text field before the change; `handler` runs a controller function instead
     * of a status change (create an order from a notification, schedule a maintenance plan).
     */
    const ACTIONS = {
        "functional-locations": [
            { key: "activate", to: "active", from: ["inactive", "underConstruction"], scope: "edit", type: "Accept", icon: "sap-icon://activate" },
            { key: "deactivate", to: "inactive", from: ["active", "underConstruction"], scope: "edit", icon: "sap-icon://decline" },
            { key: "decommission", to: "decommissioned", from: ["active", "inactive", "underConstruction"], scope: "approve", type: "Reject", icon: "sap-icon://delete" }
        ],
        equipment: [
            { key: "activate", to: "active", from: ["inactive", "inStorage", "reserved", "inMaintenance"], scope: "edit", type: "Accept", icon: "sap-icon://activate" },
            { key: "deactivate", to: "inactive", from: ["active", "reserved", "inStorage"], scope: "edit", icon: "sap-icon://decline" },
            { key: "decommission", to: "decommissioned", from: ["active", "inactive", "inStorage", "reserved"], scope: "approve", type: "Reject", icon: "sap-icon://delete" }
        ],
        "work-centers": [
            { key: "deactivate", to: "inactive", from: ["active"], scope: "edit", type: "Reject", icon: "sap-icon://decline" },
            { key: "activate", to: "active", from: ["inactive"], scope: "edit", type: "Accept", icon: "sap-icon://activate" }
        ],
        "material-boms": [
            { key: "obsolete", to: "obsolete", from: ["active"], scope: "edit", icon: "sap-icon://past" },
            { key: "activate", to: "active", from: ["obsolete"], scope: "edit", type: "Accept", icon: "sap-icon://activate" }
        ],
        "maintenance-notifications": [
            { key: "createOrder", from: ["outstanding", "postponed"], scope: "edit", type: "Emphasized", icon: "sap-icon://wrench", handler: "_createOrder" },
            { key: "postpone", to: "postponed", from: ["outstanding", "inProcess"], scope: "edit", icon: "sap-icon://pause" },
            { key: "resume", to: "outstanding", from: ["postponed"], scope: "edit", icon: "sap-icon://restart" },
            { key: "complete", to: "completed", from: ["outstanding", "inProcess"], scope: "edit", type: "Accept", icon: "sap-icon://complete" },
            { key: "reopen", to: "inProcess", from: ["completed"], scope: "edit", icon: "sap-icon://undo" },
            { key: "cancel", to: "cancelled", from: ["outstanding", "postponed"], scope: "edit", type: "Reject", icon: "sap-icon://decline" }
        ],
        "maintenance-orders": [
            { key: "release", to: "released", from: ["created"], scope: "approve", type: "Accept", icon: "sap-icon://approvals" },
            { key: "start", to: "inProgress", from: ["released"], scope: "edit", type: "Emphasized", icon: "sap-icon://media-play" },
            { key: "complete", to: "completed", from: ["released", "inProgress"], scope: "edit", type: "Accept", icon: "sap-icon://complete", prompt: "notes" },
            { key: "reopen", to: "inProgress", from: ["completed"], scope: "edit", icon: "sap-icon://undo" },
            { key: "close", to: "closed", from: ["completed"], scope: "approve", icon: "sap-icon://locked" },
            { key: "reset", to: "created", from: ["released"], scope: "edit", icon: "sap-icon://undo" },
            { key: "cancel", to: "cancelled", from: ["created", "released"], scope: "edit", type: "Reject", icon: "sap-icon://decline" }
        ],
        "maintenance-plans": [
            { key: "schedule", from: ["active"], scope: "edit", type: "Emphasized", icon: "sap-icon://appointment-2", handler: "_schedulePlan" },
            { key: "suspend", to: "suspended", from: ["active"], scope: "edit", icon: "sap-icon://pause" },
            { key: "resume", to: "active", from: ["suspended"], scope: "edit", type: "Accept", icon: "sap-icon://restart" },
            { key: "complete", to: "completed", from: ["active", "suspended"], scope: "approve", icon: "sap-icon://complete" }
        ],
        "maintenance-items": [
            { key: "deactivate", to: "inactive", from: ["active"], scope: "edit", icon: "sap-icon://decline" },
            { key: "activate", to: "active", from: ["inactive"], scope: "edit", type: "Accept", icon: "sap-icon://activate" }
        ]
    };

    return BaseController.extend("uim.eam.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, errors: [], history: null, order: null }), "detail");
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
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, errors: [], history: null, order: null });

            if (isNew) {
                this.getModel("edit").setData(Object.assign(this._defaults(), this.getOwnerComponent().takePrefill(this._set)));
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("eam/" + this._set + "/" + encodeURIComponent(this._id));
                this._original = item;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(item)));
                this._updateHeader();
                this._buildForms(false);
                this._loadProcess();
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
                detail.setProperty("/title", data[titleField] || singular);
                const sub = DISPLAY_FIELDS.find((n) => n !== titleField && data[n]);
                detail.setProperty("/subtitle", singular + (sub ? " · " + data[sub] : "") + " · " + data.id);
            }
            const status = this._meta.fields.find((f) => f.name === "status");
            if (status && data.status) {
                detail.setProperty("/statusText", this.formatter.enumText(bundle, status.enum, data.status));
                detail.setProperty("/statusState", this.formatter.statusState(data.status, status.enum));
                detail.setProperty("/statusIcon", this.formatter.statusIcon(data.status, status.enum));
            } else {
                detail.setProperty("/statusText", "");
            }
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
            actions.filter((a) => can[a.scope] && a.from.indexOf(data.status) >= 0).forEach((a, index) => {
                const target = a.to;
                const button = new Button({
                    text: this.text("action." + a.key),
                    type: a.type || "Default",
                    icon: a.icon,
                    tooltip: target ? this.formatter.enumText(this.getBundle(), status.enum, target) : this.text("action." + a.key),
                    press: () => {
                        if (a.handler) this[a.handler](data);
                        else if (a.prompt) this._promptStatus(target, a);
                        else this._setStatus(target);
                    }
                });
                title.insertAction(button, index);
                this._actionButtons.push(button);
            });
        },

        /** Asks for the reason field of a status change (e.g. hold reason, reversal reason, block reason). */
        _promptStatus: function (target, action) {
            const area = new TextArea({ width: "100%", rows: 3, value: this.getModel("edit").getProperty("/" + action.prompt) || "" });
            const dialog = new Dialog({
                title: this.text("action." + action.key),
                type: "Message",
                content: [new Label({ text: this.formatter.fieldLabel(this.getBundle(), action.prompt, this._set), labelFor: area, required: true }), area],
                beginButton: new Button({
                    text: this.text("common.ok"), type: "Emphasized",
                    press: () => {
                        const payload = {};
                        payload[action.prompt] = area.getValue().trim();
                        dialog.close();
                        this._setStatus(target, payload);
                    }
                }),
                endButton: new Button({ text: this.text("common.cancel"), press: () => dialog.close() }),
                afterClose: () => dialog.destroy()
            });
            this.getView().addDependent(dialog);
            dialog.open();
        },

        /** Process panels of the object page: maintenance history of an equipment, progress of a maintenance order. */
        _loadProcess: async function () {
            const detail = this.getModel("detail");
            detail.setProperty("/history", null);
            detail.setProperty("/order", null);
            const data = this.getModel("edit").getData();
            try {
                if (this._set === "equipment") {
                    const history = await this.api.get("eam/equipment/" + encodeURIComponent(this._id) + "/history");
                    history.costText = (history.costYtd || []).map((c) => this.formatter.amount(c.value, c.currency)).join(" + ")
                        || this.formatter.amount(0, data.currency || "EUR");
                    detail.setProperty("/history", history);
                } else if (this._set === "maintenance-orders") {
                    const planned = Number(data.plannedHours) || 0;
                    const actual = Number(data.actualHours) || 0;
                    const open = ["created", "released", "inProgress"].indexOf(data.status) >= 0;
                    const end = data.plannedEndDate || data.plannedStartDate;
                    detail.setProperty("/order", {
                        percent: planned > 0 ? Math.round(100 * actual / planned) : 0,
                        display: Math.min(100, planned > 0 ? Math.round(100 * actual / planned) : 0),
                        overrun: planned > 0 && actual > planned,
                        costDelta: (Number(data.actualCost) || 0) - (Number(data.estimatedCost) || 0),
                        overdue: open && !!end && end < new Date().toISOString().slice(0, 10)
                    });
                }
            } catch (e) {
                detail.setProperty("/history", null);
            }
        },

        formatHours: function (pattern, actual, planned) {
            const n = (v) => this.formatter.number(v || 0);
            return (pattern || "").replace("{0}", n(actual)).replace("{1}", n(planned));
        },

        /** "3 months" (cycle of a maintenance plan). */
        formatCycle: function (length, unit) {
            return length ? length + " " + this.formatter.enumText(this.getBundle(), "CycleUnit", unit) : "";
        },

        onHistoryPlanPress: function (event) {
            const id = event.getSource().getBindingContext("detail").getProperty("id");
            this.getRouter().navTo("detail", { set: "maintenance-plans", id: encodeURIComponent(id) });
        },

        /** Notification → maintenance order (POST maintenance-notifications/:id/order); work center and hours may be set. */
        _createOrder: function (data) {
            const workCenter = new ComboBox({ width: "100%", showSecondaryValues: true });
            this._loadRef("work-centers").then((items) => items.filter((w) => w.status === "active").forEach((w) =>
                workCenter.addItem(new ListItem({ key: w.id, text: w.label || w.id, additionalText: w.id }))));
            const hours = new StepInput({ value: 0, min: 0, max: 10000, step: 0.5, displayValuePrecision: 1, width: "100%" });
            const dialog = new Dialog({
                title: this.text("createOrder.title"),
                type: "Message",
                contentWidth: "28rem",
                content: [
                    new Text({ text: this.text(data.breakdown ? "createOrder.textBreakdown" : "createOrder.text",
                        [data.notificationNumber || data.id]) }).addStyleClass("sapUiSmallMarginBottom"),
                    new Label({ text: this.text("createOrder.workCenter"), labelFor: workCenter }), workCenter,
                    new Label({ text: this.formatter.fieldLabel(this.getBundle(), "plannedHours"), labelFor: hours }), hours
                ],
                beginButton: new Button({
                    text: this.text("action.createOrder"), type: "Emphasized",
                    press: async () => {
                        dialog.close();
                        const body = {};
                        if (workCenter.getSelectedKey()) body.workCenterId = workCenter.getSelectedKey();
                        if (hours.getValue() > 0) body.plannedHours = hours.getValue();
                        const page = this.byId("detailPage");
                        page.setBusy(true);
                        try {
                            const order = await this.api.post("eam/maintenance-notifications/" + encodeURIComponent(data.id) + "/order", body);
                            this.toast("createOrder.done", [order.orderNumber || order.id]);
                            this._refCache = {};
                            this.getRouter().navTo("detail", { set: "maintenance-orders", id: encodeURIComponent(order.id) });
                        } catch (e) {
                            this.showError(e);
                        } finally {
                            page.setBusy(false);
                        }
                    }
                }),
                endButton: new Button({ text: this.text("common.cancel"), press: () => dialog.close() }),
                afterClose: () => dialog.destroy()
            });
            this.getView().addDependent(dialog);
            dialog.open();
        },

        /** Schedules a preventive maintenance plan: one order per active item for the next due date. */
        _schedulePlan: async function (data) {
            if (!(await this.confirm("schedule.confirm", [data.planNumber || data.id, this.formatter.date(data.nextDueDate)]))) {
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const orders = await this.api.post("eam/maintenance-plans/" + encodeURIComponent(data.id) + "/schedule", {});
                this.toast("schedule.done", [orders.length]);
                const saved = await this.api.get("eam/maintenance-plans/" + encodeURIComponent(this._id));
                this._original = saved;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(saved)));
                this._updateHeader();
                this._buildForms(false);
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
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
         * e.g. a demand plan shows its supply plans and scenarios. Loaded lazily with a field filter.
         */
        _relatedSections: function () {
            const bundle = this.getBundle();
            const sets = this.getModel("meta").getProperty("/entitySets") || [];
            const panels = [];
            sets.forEach((meta) => {
                meta.fields.filter((f) => f.ref === this._set).forEach((refField) => {
                    const cols = meta.fields.filter((f) => f.column && f.name !== refField.name).slice(0, 4);
                    const title = this.setTitle(meta.entitySet);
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
                        content: [table]
                    }).addStyleClass("sapUiResponsiveMargin");
                    const filter = {};
                    filter[refField.name] = this._id;
                    filter.$top = 100;
                    this.api.get("eam/" + meta.entitySet, filter).then((r) => {
                        model.setProperty("/items", r.resources);
                        panel.setHeaderText(this.text("related.count", [title, r.total]));
                        panel.setExpanded(r.total > 0);
                    }).catch(() => panel.setVisible(false));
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
            if (f.ref) {
                return new Link({
                    text: { path: path, formatter: (v) => v || "–" },
                    enabled: { path: path, formatter: (v) => !!v },
                    press: () => this.getRouter().navTo("detail", { set: f.ref, id: encodeURIComponent(this.getModel("edit").getProperty("/" + f.name)) })
                });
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
                        min: f.min !== undefined ? f.min : undefined,
                        max: f.max !== undefined ? f.max : undefined,
                        width: "100%"
                    });
                case "number":
                    return new Input({
                        value: { path: path, type: "sap.ui.model.type.Float", formatOptions: { maxFractionDigits: 2 } },
                        type: "Number",
                        description: this.formatter.unitBinding(f.name, "edit>/")
                    });
                case "date":
                    return new DatePicker({ value: "{" + path + "}", valueFormat: "yyyy-MM-dd", displayFormat: "medium", width: "100%" });
                case "datetime":
                    return new DateTimePicker({ value: "{" + path + "}", valueFormat: "yyyy-MM-dd'T'HH:mm:ss'Z'", displayFormat: "medium",
                        width: "100%", showCurrentDateButton: true, timezone: "UTC" });
                case "text":
                case "json":
                    return new TextArea({ value: "{" + path + "}", rows: 4, width: "100%", growing: true, growingMaxLines: 12 });
                default:
                    if (f.ref) {
                        return this._refEditor(f, path);
                    }
                    return new Input({
                        value: "{" + path + "}",
                        maxLength: f.length || 0,
                        placeholder: f.length ? "EUR" : ""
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

        _loadRef: function (set) {
            if (!this._refCache[set]) {
                this._refCache[set] = this.api.get("eam/" + set, { $top: 1000, orderby: "id" })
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
                    ? await this.api.post("eam/" + this._set, payload)
                    : await this.api.put("eam/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
                this._loadProcess();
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
                if (data[f.name] !== undefined) payload[f.name] = data[f.name];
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
                messages.push({ title: d.field ? this.formatter.fieldLabel(bundle, d.field) : error.message, subtitle: d.message, type: "Error" });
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
                await this.api.del("eam/" + this._set + "/" + encodeURIComponent(this._id));
                this.toast("msg.deleted", [name]);
                this.getRouter().navTo("list", { set: this._set }, true);
            } catch (e) {
                this.showError(e);
            }
        },

        /** Quick status change; backend errors (e.g. completion gate) are shown with their details. */
        _setStatus: async function (status, extra) {
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const saved = await this.api.put("eam/" + this._set + "/" + encodeURIComponent(this._id), Object.assign({ status: status }, extra || {}));
                this._original = saved;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(saved)));
                this._updateHeader();
                this._buildForms(false);
                this._loadProcess();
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
