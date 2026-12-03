sap.ui.define([
    "uim/mes/controller/BaseController",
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

    const TITLE_FIELDS = ["orderNumber", "batchNumber", "workCenterCode", "materialNumber", "title", "characteristic", "name", "id"];
    const DISPLAY_FIELDS = ["name", "operationNumber", "materialId", "workCenterId", "productionOrderId", "operationId", "batchId", "reason"];
    const LABEL_FIELDS = ["orderNumber", "batchNumber", "workCenterCode", "materialNumber", "operationNumber", "title", "characteristic", "name"];

    /**
     * Lifecycle quick actions per entity set: shown in the header when the object is in one of the `from`
     * states and the user holds the scope. The backend enforces the same rules (status policy, completion gate,
     * released order, active operation, work center availability), so the buttons are a convenience, not the
     * security boundary. `prompt` asks for a reason field before the change (e.g. the hold reason).
     */
    const ACTIONS = {
        "work-centers": [
            { key: "activate", to: "active", from: ["maintenance", "blocked"], scope: "edit", type: "Accept", icon: "sap-icon://activate" },
            { key: "maintenance", to: "maintenance", from: ["active"], scope: "edit", icon: "sap-icon://wrench" },
            { key: "block", to: "blocked", from: ["active", "maintenance"], scope: "edit", type: "Reject", icon: "sap-icon://locked" }
        ],
        materials: [
            { key: "block", to: "blocked", from: ["active"], scope: "edit", type: "Reject", icon: "sap-icon://locked" },
            { key: "unblock", to: "active", from: ["blocked"], scope: "edit", type: "Accept", icon: "sap-icon://unlocked" }
        ],
        "production-orders": [
            { key: "release", to: "released", from: ["created", "onHold"], scope: "approve", type: "Accept", icon: "sap-icon://approvals" },
            { key: "resume", to: "inProcess", from: ["onHold"], scope: "edit", icon: "sap-icon://media-play" },
            { key: "hold", to: "onHold", from: ["released", "inProcess"], scope: "edit", icon: "sap-icon://media-pause", prompt: "holdReason" },
            { key: "complete", to: "completed", from: ["inProcess"], scope: "edit", type: "Accept", icon: "sap-icon://complete" },
            { key: "close", to: "closed", from: ["completed"], scope: "approve", icon: "sap-icon://locked" },
            { key: "cancel", to: "cancelled", from: ["created", "released", "onHold"], scope: "edit", type: "Reject", icon: "sap-icon://decline" }
        ],
        operations: [
            { key: "start", to: "active", from: ["queued"], scope: "edit", type: "Accept", icon: "sap-icon://begin" },
            { key: "resume", to: "active", from: ["onHold"], scope: "edit", icon: "sap-icon://media-play" },
            { key: "hold", to: "onHold", from: ["active"], scope: "edit", icon: "sap-icon://media-pause", prompt: "holdReason" },
            { key: "complete", to: "completed", from: ["active"], scope: "edit", type: "Accept", icon: "sap-icon://complete" },
            { key: "cancel", to: "cancelled", from: ["queued", "onHold"], scope: "edit", type: "Reject", icon: "sap-icon://decline" }
        ],
        "production-confirmations": [
            { key: "reverse", to: "reversed", from: ["posted"], scope: "approve", type: "Reject", icon: "sap-icon://undo", prompt: "reversalReason" }
        ],
        "material-consumptions": [
            { key: "reverse", to: "reversed", from: ["posted"], scope: "approve", type: "Reject", icon: "sap-icon://undo", prompt: "reversalReason" }
        ],
        "downtime-events": [
            { key: "end", to: "closed", from: ["open"], scope: "edit", type: "Accept", icon: "sap-icon://stop" }
        ],
        "quality-inspections": [
            { key: "startInspection", to: "inInspection", from: ["planned"], scope: "edit", icon: "sap-icon://begin" },
            { key: "record", to: "recorded", from: ["planned", "inInspection"], scope: "edit", icon: "sap-icon://edit" },
            { key: "accept", to: "accepted", from: ["recorded"], scope: "approve", type: "Accept", icon: "sap-icon://accept" },
            { key: "reject", to: "rejected", from: ["recorded"], scope: "approve", type: "Reject", icon: "sap-icon://decline" }
        ],
        nonconformances: [
            { key: "review", to: "underReview", from: ["open"], scope: "edit", icon: "sap-icon://inspection" },
            { key: "close", to: "closed", from: ["dispositioned"], scope: "approve", type: "Accept", icon: "sap-icon://complete" }
        ],
        batches: [
            { key: "release", to: "released", from: ["qualityHold", "blocked"], scope: "approve", type: "Accept", icon: "sap-icon://approvals" },
            { key: "block", to: "blocked", from: ["qualityHold", "released"], scope: "edit", type: "Reject", icon: "sap-icon://locked", prompt: "blockReason" }
        ]
    };

    return BaseController.extend("uim.mes.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, errors: [], readiness: null, genealogy: null }), "detail");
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
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, errors: [], readiness: null, genealogy: null });

            if (isNew) {
                this.getModel("edit").setData(this._defaults());
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("mes/" + this._set + "/" + encodeURIComponent(this._id));
                this._original = item;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(item)));
                this._updateHeader();
                this._buildForms(false);
                this._loadReadiness();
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
                const target = a.next ? status.values[status.values.indexOf(data.status) + 1] : a.to;
                const button = new Button({
                    text: this.text("action." + a.key),
                    type: a.type || "Default",
                    icon: a.icon,
                    tooltip: this.formatter.enumText(this.getBundle(), status.enum, target),
                    press: () => a.prompt ? this._promptStatus(target, a)
                        : this._setStatus(target, a.set ? this._copyField(data, a.set) : null)
                });
                title.insertAction(button, index);
                this._actionButtons.push(button);
            });
        },

        /** "target=source" copies a field; "target?=source" only if the target is empty (e.g. receive the expected quantity). */
        _copyField: function (data, rule) {
            const onlyIfEmpty = rule.indexOf("?=") > 0;
            const [target, source] = rule.split(onlyIfEmpty ? "?=" : "=");
            const payload = {};
            if (!onlyIfEmpty || !data[target]) {
                payload[target] = data[source];
            }
            return payload;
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

        /** Completion gate of a production order and genealogy of a batch (process panels of the object page). */
        _loadReadiness: async function () {
            const detail = this.getModel("detail");
            detail.setProperty("/readiness", null);
            detail.setProperty("/genealogy", null);
            const id = encodeURIComponent(this._id);
            try {
                if (this._set === "production-orders") {
                    const r = await this.api.get("mes/production-orders/" + id + "/readiness");
                    const args = r.messageArgs || [];
                    r.blockerTexts = r.blockers.map((b) => this.text(b, args));
                    r.warningTexts = r.warnings.map((w) => this.text(w, args));
                    r.confirmedDisplay = Math.min(r.confirmedPercent, 100);
                    r.countsText = this.text("gate.counts", [r.operations - r.openOperations, r.operations,
                        r.inspections - r.openInspections, r.inspections]);
                    detail.setProperty("/readiness", r);
                } else if (this._set === "batches") {
                    const g = await this.api.get("mes/batches/" + id + "/genealogy");
                    const label = (n) => (n.batchNumber || n.batchId) + " · " + this.formatter.number(n.quantity);
                    g.whereFrom.forEach((n) => { n.text = label(n); });
                    g.whereUsed.forEach((n) => { n.text = label(n); });
                    detail.setProperty("/genealogy", g);
                }
            } catch (e) {
                detail.setProperty("/readiness", null);
                detail.setProperty("/genealogy", null);
            }
        },

        /** "Level {0}" with the genealogy level. */
        formatLevel: function (pattern, level) {
            return (pattern || "").replace("{0}", level);
        },

        onGenealogyPress: function (event) {
            const node = event.getSource().getBindingContext("detail").getObject();
            this.getRouter().navTo("detail", { set: "batches", id: encodeURIComponent(node.batchId) });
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
                    this.api.get("mes/" + meta.entitySet, filter).then((r) => {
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
                this._refCache[set] = this.api.get("mes/" + set, { $top: 1000, orderby: "id" })
                    .then((r) => r.resources.map((x) => ({ id: x.id, label: LABEL_FIELDS.map((n) => x[n]).filter(Boolean).slice(0, 2).join(" – ") })))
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
                    ? await this.api.post("mes/" + this._set, payload)
                    : await this.api.put("mes/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
                this._loadReadiness();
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
                await this.api.del("mes/" + this._set + "/" + encodeURIComponent(this._id));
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
                const saved = await this.api.put("mes/" + this._set + "/" + encodeURIComponent(this._id), Object.assign({ status: status }, extra || {}));
                this._original = saved;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(saved)));
                this._updateHeader();
                this._buildForms(false);
                this._loadReadiness();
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
