sap.ui.define([
    "uim/gtt/controller/BaseController",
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

    const TITLE_FIELDS = ["shipmentNumber", "deliveryNumber", "orderNumber", "name", "id"];
    const DISPLAY_FIELDS = ["name", "objectNumber", "city"];
    // Value help texts of references: number and name of the referenced object.
    const LABEL_FIELDS = ["shipmentNumber", "deliveryNumber", "orderNumber", "name"];
    const PLANNED_FIELDS = ["plannedArrival", "plannedDate", "expectedDeliveryDate", "requestedDeliveryDate"];
    // Fields holding several keys (comma-separated) → entity set.
    const LIST_REFS = { shipmentIds: "shipments", deliveryIds: "deliveries", purchaseOrderIds: "purchase-orders", salesOrderIds: "sales-orders" };
    // Tracked object type of an event ↔ entity set.
    const SET_OF_TYPE = {
        shipment: "shipments", delivery: "deliveries", purchaseOrder: "purchase-orders", salesOrder: "sales-orders", trackedProcess: "tracked-processes"
    };
    const TYPE_OF_SET = Object.keys(SET_OF_TYPE).reduce((o, t) => { o[SET_OF_TYPE[t]] = t; return o; }, {});
    // Events are evidence: only these fields can be corrected afterwards (backend isPosting).
    const CORRECTABLE = { "tracking-events": ["name", "description", "sensorData"] };
    // Final states: the object can no longer be changed (backend isTerminal).
    const FINAL = {
        shipments: ["completed", "cancelled"], deliveries: ["confirmed", "cancelled"], "purchase-orders": ["invoiced", "cancelled"],
        "sales-orders": ["delivered", "cancelled"], "tracked-processes": ["completed", "cancelled"]
    };
    const isFinal = (set, status) => (FINAL[set] || []).indexOf(status) >= 0;

    const exception = (from) => ({ key: "exception", to: "exception", from: from, scope: "edit", type: "Reject", icon: "sap-icon://alert" });
    const cancel = (from) => ({ key: "cancel", to: "cancelled", from: from, scope: "approve", type: "Reject", icon: "sap-icon://decline", confirm: true });

    /**
     * Lifecycle quick actions per entity set: shown in the header when the object is in one of the `from`
     * states and the user holds the scope. The backend enforces the same rules (status policy, approvals), so
     * the buttons are a convenience, not the security boundary. `confirm` asks before a final status;
     * `handler` runs a controller function instead of a status change.
     */
    const ACTIONS = {
        shipments: [
            { key: "depart", to: "inTransit", from: ["created", "delayed", "exception"], scope: "edit", icon: "sap-icon://shipping-status" },
            { key: "deliver", to: "delivered", from: ["inTransit", "delayed", "exception"], scope: "edit", type: "Accept", icon: "sap-icon://accept" },
            { key: "complete", to: "completed", from: ["delivered"], scope: "edit", type: "Accept", icon: "sap-icon://complete", confirm: true },
            { key: "delay", to: "delayed", from: ["created", "inTransit"], scope: "edit", icon: "sap-icon://lateness" },
            exception(["created", "inTransit", "delayed", "delivered"]),
            cancel(["created", "delayed", "exception"])
        ],
        deliveries: [
            { key: "dispatch", to: "dispatched", from: ["created", "exception"], scope: "edit", icon: "sap-icon://outbox" },
            { key: "receive", to: "received", from: ["created", "dispatched", "inTransit", "exception"], scope: "edit", type: "Accept", icon: "sap-icon://inbox" },
            { key: "confirm", to: "confirmed", from: ["received"], scope: "edit", type: "Accept", icon: "sap-icon://complete", confirm: true },
            exception(["created", "dispatched", "inTransit", "received"]),
            cancel(["created", "dispatched", "exception"])
        ],
        "purchase-orders": [
            { key: "confirm", to: "confirmed", from: ["created", "exception"], scope: "edit", type: "Accept", icon: "sap-icon://accept" },
            { key: "receive", to: "received", from: ["confirmed", "shipped", "exception"], scope: "edit", icon: "sap-icon://inbox" },
            { key: "invoice", to: "invoiced", from: ["received"], scope: "edit", type: "Accept", icon: "sap-icon://complete", confirm: true },
            exception(["created", "confirmed", "shipped", "received"]),
            cancel(["created", "confirmed", "exception"])
        ],
        "sales-orders": [
            { key: "pick", to: "picking", from: ["accepted", "exception"], scope: "edit", icon: "sap-icon://cart-3" },
            { key: "pack", to: "packing", from: ["picking"], scope: "edit", icon: "sap-icon://product" },
            { key: "ship", to: "shipped", from: ["packing"], scope: "edit", icon: "sap-icon://shipping-status" },
            { key: "deliver", to: "delivered", from: ["shipped", "exception"], scope: "edit", type: "Accept", icon: "sap-icon://complete", confirm: true },
            exception(["accepted", "picking", "packing", "shipped"]),
            cancel(["accepted", "picking", "packing", "exception"])
        ],
        "tracked-processes": [
            { key: "start", to: "inProgress", from: ["initiated"], scope: "edit", icon: "sap-icon://begin" },
            { key: "resume", to: "inProgress", from: ["exception"], scope: "edit", icon: "sap-icon://restart" },
            { key: "complete", to: "completed", from: ["inProgress", "exception"], scope: "edit", type: "Accept", icon: "sap-icon://complete", confirm: true },
            exception(["initiated", "inProgress"]),
            cancel(["initiated", "inProgress", "exception"])
        ],
        "tracking-events": [
            { key: "reprocess", from: ["error"], scope: "edit", type: "Emphasized", icon: "sap-icon://chain-link", handler: "_reprocess" }
        ],
        "tracking-models": [
            { key: "activate", to: "active", from: ["draft", "deprecated"], scope: "approve", type: "Accept", icon: "sap-icon://activate" },
            { key: "deprecate", to: "deprecated", from: ["draft", "active"], scope: "model", icon: "sap-icon://past" }
        ]
    };
    // Events are reported from the page of the object they are about.
    Object.keys(FINAL).forEach((set) => {
        ACTIONS[set].unshift({ key: "reportEvent", scope: "report", icon: "sap-icon://activity-items", handler: "_reportEvent" });
    });

    return BaseController.extend("uim.gtt.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, canEdit: false, errors: [], timeline: null }), "detail");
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
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, canEdit: this.session.canEdit(this._set), canDelete: this.session.canDelete(this._set), errors: [], timeline: null });

            if (isNew) {
                this.getModel("edit").setData(Object.assign(this._defaults(), this.getOwnerComponent().takePrefill(this._set)));
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("gtt/" + this._set + "/" + encodeURIComponent(this._id));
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
                detail.setProperty("/title", (this._set === "tracking-events" ? this.eventName(data.name, data.eventType) : data[titleField]) || singular);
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
            const planned = this._meta.fields.find((f) => PLANNED_FIELDS.indexOf(f.name) >= 0);
            detail.setProperty("/planned", planned && data[planned.name] ? this.formatter.display(bundle, planned, data[planned.name]) : "");
            detail.setProperty("/canEdit", this.session.canEdit(this._set) && (detail.getProperty("/isNew") || !isFinal(this._set, data.status)));
            detail.setProperty("/lastLocation", data.lastLocationId || "");
            if (data.lastLocationId) {
                this._loadRef("locations").then((items) => {
                    const place = items.find((it) => it.id === data.lastLocationId);
                    if (place && data.id === this._id) detail.setProperty("/lastLocation", place.label);
                });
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

        /** Timeline of a document or process with the expected events of its tracking model. */
        _loadProcess: async function () {
            const detail = this.getModel("detail");
            const set = this._set;
            const id = this._id;
            if (!TYPE_OF_SET[set]) {
                return;
            }
            try {
                const t = await this.api.get("gtt/" + set + "/" + encodeURIComponent(id) + "/timeline");
                if (set !== this._set || id !== this._id) {
                    return;     // the user has moved on
                }
                const bundle = this.getBundle();
                const typeText = (v) => this.formatter.enumText(bundle, "EventType", v);
                detail.setProperty("/timeline", {
                    count: t.eventCount,
                    entries: t.entries.map((e) => Object.assign(e, {
                        title: this.eventName(e.title, e.eventType),
                        description: [typeText(e.eventType), set === "tracked-processes" ? e.objectNumber : "", e.location, e.actor].filter(Boolean).join(" \u00b7 ")
                    })),
                    expected: t.expected.map((e) => Object.assign(e, { text: typeText(e.eventType) }))
                });
            } catch (e) {
                // the panel is optional; the object itself is shown anyway
            }
        },

        formatTimelineHeader: function (pattern, count) {
            return (pattern || "").replace("{0}", count || 0);
        },

        timelineIcon: function (type) {
            return {
                departure: "sap-icon://shipping-status", arrival: "sap-icon://map", locationUpdate: "sap-icon://locate-me", exception: "sap-icon://alert",
                goodsIssue: "sap-icon://outbox", goodsReceipt: "sap-icon://inbox", proofOfDelivery: "sap-icon://signature",
                sensorReading: "sap-icon://measure", milestoneCompletion: "sap-icon://flag", statusChange: "sap-icon://status-in-process"
            }[type] || "sap-icon://circle-task";
        },

        eventState: function (type) {
            return this.formatter.statusState(type, "EventType");
        },

        onTimelinePress: function (event) {
            this._open("tracking-events", event.getSource().getBindingContext("detail").getProperty("id"));
        },

        _open: function (set, id) {
            this.getRouter().navTo("detail", { set: set, id: encodeURIComponent(id) });
        },

        /** New event for the object shown. */
        _reportEvent: function (data) {
            this.getOwnerComponent().setPrefill("tracking-events", {
                eventType: "locationUpdate", trackedObjectType: TYPE_OF_SET[this._set], trackedObjectId: data.id
            });
            this.getRouter().navTo("detail", { set: "tracking-events", id: "new" });
        },

        /** Matches an event again (POST /tracking-events/:id/reprocess). */
        _reprocess: async function (data) {
            await this._run(async () => {
                const saved = await this.api.post("gtt/tracking-events/" + encodeURIComponent(data.id) + "/reprocess");
                this._show(saved);
                this.toast(saved.status === "error" ? "event.notMatched" : "event.matched", [saved.objectNumber]);
            });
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
            this._loadProcess();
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
         * e.g. a shipment shows its deliveries, a location the documents and events that use it. Loaded lazily with a field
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
                    this.api.get("gtt/" + meta.entitySet, filter).then((r) => {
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
                const correctable = CORRECTABLE[this._set];
                const locked = correctable && !this.getModel("detail").getProperty("/isNew") && correctable.indexOf(f.name) < 0;
                const control = editable && !locked ? this._editor(f) : this._display(f);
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
            if (f.name === "trackedObjectId") {
                // the object of an event: a link as soon as it is matched
                return new Link({
                    text: { path: path },
                    enabled: { path: "edit>/status", formatter: (v) => v === "processed" || v === "correlated" },
                    press: () => this._open(SET_OF_TYPE[this.getModel("edit").getProperty("/trackedObjectType")], this.getModel("edit").getProperty(path.slice(5)))
                });
            }
            if (f.name === "processingNote") {
                return new Text({ text: { path: path, formatter: (v) => !v ? "–" : (bundle.hasText(v) ? bundle.getText(v) : v) } });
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
                    return new TextArea({ value: "{" + path + "}", rows: 4, width: "100%", growing: true, growingMaxLines: 12 });
                default:
                    if (f.ref) {
                        return this._refEditor(f, path);
                    }
                    if (LIST_REFS[f.name]) {
                        return this._listEditor(f);
                    }
                    return new Input({
                        value: "{" + path + "}",
                        placeholder: f.name === "trackedObjectId" ? this.text("event.objectHint") : "",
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
                this._refCache[set] = this.api.get("gtt/" + set, { $top: 1000, orderby: "id" })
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
                    ? await this.api.post("gtt/" + this._set, payload)
                    : await this.api.put("gtt/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
                await this.api.del("gtt/" + this._set + "/" + encodeURIComponent(this._id));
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
                const saved = await this.api.put("gtt/" + this._set + "/" + encodeURIComponent(this._id), Object.assign({ status: status }, extra || {}));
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
