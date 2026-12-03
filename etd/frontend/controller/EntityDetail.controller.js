sap.ui.define([
    "uim/etd/controller/BaseController",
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
    "sap/m/ObjectIdentifier"
], function (BaseController, JSONModel, SimpleForm, Title, Item, ListItem, Label, Text, Input, TextArea, StepInput,
    Switch, DatePicker, Select, ComboBox, ObjectStatus, Link, MessagePopover, MessageItem, Button, Panel, Table,
    Column, ColumnListItem, ObjectIdentifier) {
    "use strict";

    const TITLE_FIELDS = ["title", "summary", "name", "value", "eventType", "id"];
    const DISPLAY_FIELDS = ["code", "indicatorType", "eventType", "name"];
    const LABEL_FIELDS = ["code", "name", "title", "summary", "value", "eventType"];

    /**
     * Quick actions per entity set: shown in the header when the object is in one of the `from` states and the
     * user holds the scope. Status actions (`to`) change the status; command actions (`command`) call
     * POST /{set}/{id}/{command}. The backend enforces the same rules (status policy, closure gate), so the
     * buttons are a convenience, not the security boundary.
     */
    const ACTIONS = {
        incidents: [
            { key: "triage", to: "triaged", from: ["open"], scope: "edit", icon: "sap-icon://filter" },
            { key: "investigate", to: "investigating", from: ["open", "triaged", "contained", "eradicated", "recovered", "falsePositive"], scope: "edit", icon: "sap-icon://search" },
            { key: "contain", to: "contained", from: ["triaged", "investigating"], scope: "edit", icon: "sap-icon://locked" },
            { key: "eradicate", to: "eradicated", from: ["contained"], scope: "edit", icon: "sap-icon://delete" },
            { key: "recover", to: "recovered", from: ["contained", "eradicated"], scope: "edit", icon: "sap-icon://refresh" },
            { key: "closeIncident", to: "closed", from: ["eradicated", "recovered"], scope: "edit", type: "Accept", icon: "sap-icon://complete" },
            { key: "falsePositive", to: "falsePositive", from: ["open", "triaged", "investigating"], scope: "approve", type: "Reject", icon: "sap-icon://decline" }
        ],
        alerts: [
            { key: "pickUp", to: "investigating", from: ["open"], scope: "edit", icon: "sap-icon://employee-approvals" },
            { key: "escalate", command: "escalate", from: ["open", "investigating"], scope: "edit", type: "Emphasized", icon: "sap-icon://shield" },
            { key: "dismiss", to: "falsePositive", from: ["open", "investigating"], scope: "edit", type: "Reject", icon: "sap-icon://decline" },
            { key: "closeAlert", to: "closed", from: ["open", "investigating", "falsePositive"], scope: "edit", type: "Accept", icon: "sap-icon://complete" }
        ],
        "detection-rules": [
            { key: "test", to: "testing", from: ["draft", "disabled"], scope: "edit", icon: "sap-icon://lab" },
            { key: "activate", to: "active", from: ["draft", "testing", "disabled"], scope: "approve", type: "Accept", icon: "sap-icon://play" },
            { key: "disable", to: "disabled", from: ["active"], scope: "edit", type: "Reject", icon: "sap-icon://pause" }
        ],
        "threat-indicators": [
            { key: "sync", command: "sync", from: ["active"], scope: "edit", icon: "sap-icon://synchronize" },
            { key: "revoke", to: "revoked", from: ["active", "expired", "allowListed"], scope: "edit", type: "Reject", icon: "sap-icon://decline" },
            { key: "allowList", to: "allowListed", from: ["active", "expired"], scope: "approve", icon: "sap-icon://shield" }
        ],
        "security-events": [
            { key: "ignore", to: "ignored", from: ["received"], scope: "edit", icon: "sap-icon://hide" }
        ],
        "log-sources": [
            { key: "activateSource", to: "active", from: ["onboarding", "silent", "error"], scope: "edit", type: "Accept", icon: "sap-icon://connected" }
        ]
    };

    return BaseController.extend("uim.etd.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, errors: [], assessment: null }), "detail");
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
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, errors: [], assessment: null });

            if (isNew) {
                this.getModel("edit").setData(this._defaults());
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("etd/" + this._set + "/" + encodeURIComponent(this._id));
                this._original = item;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(item)));
                this._updateHeader();
                this._buildForms(false);
                this._loadAssessment();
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
            (ACTIONS[this._set] || []).filter((a) => can[a.scope] && a.from.indexOf(data.status) >= 0).forEach((a, index) => {
                const button = new Button({
                    text: this.text("action." + a.key),
                    type: a.type || "Default",
                    icon: a.icon,
                    tooltip: a.command ? this.text("action." + a.key + ".tooltip") : this.formatter.enumText(this.getBundle(), status.enum, a.to),
                    press: () => (a.command ? this._runCommand(a) : this._setStatus(a.to))
                });
                title.insertAction(button, index);
                this._actionButtons.push(button);
            });
        },

        /** Closure gate of an incident (GET incidents/{id}/assessment). */
        _loadAssessment: async function () {
            const detail = this.getModel("detail");
            if (this._set !== "incidents") {
                detail.setProperty("/assessment", null);
                return;
            }
            try {
                const r = await this.api.get("etd/incidents/" + encodeURIComponent(this._id) + "/assessment");
                r.blockerTexts = r.blockers.map((b) => this.text(b, [r.openAlerts]));
                r.countsText = this.text("gate.counts", [r.linkedAlerts, r.openAlerts]);
                detail.setProperty("/assessment", r);
            } catch (e) {
                detail.setProperty("/assessment", null);
            }
        },

        /** Command actions: escalate an alert into an incident, synchronize an indicator with threat intelligence. */
        _runCommand: async function (action) {
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const result = await this.api.post("etd/" + this._set + "/" + encodeURIComponent(this._id) + "/" + action.command);
                if (action.command === "escalate") {
                    this.toast("msg.escalated", [result.id]);
                    this.getRouter().navTo("detail", { set: "incidents", id: encodeURIComponent(result.id) });
                    return;
                }
                this._original = result;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(result)));
                this._updateHeader();
                this._buildForms(false);
                this.toast("msg." + action.command + "Done", [result.externalRef || result.id]);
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
         * e.g. an incident shows its alerts, a detection rule its alerts and events. Loaded lazily with a field filter.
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
                    this.api.get("etd/" + meta.entitySet, filter).then((r) => {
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
                        description: f.name === "budget" ? "{edit>/currency}" : ""
                    });
                case "date":
                    return new DatePicker({ value: "{" + path + "}", valueFormat: "yyyy-MM-dd", displayFormat: "medium", width: "100%" });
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
                this._refCache[set] = this.api.get("etd/" + set, { $top: 1000, orderby: "id" })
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
                    ? await this.api.post("etd/" + this._set, payload)
                    : await this.api.put("etd/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
                this._loadAssessment();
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
                await this.api.del("etd/" + this._set + "/" + encodeURIComponent(this._id));
                this.toast("msg.deleted", [name]);
                this.getRouter().navTo("list", { set: this._set }, true);
            } catch (e) {
                this.showError(e);
            }
        },

        /** Quick status change; backend errors (e.g. closure gate) are shown with their details. */
        _setStatus: async function (status) {
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const saved = await this.api.put("etd/" + this._set + "/" + encodeURIComponent(this._id), { status: status });
                this._original = saved;
                this.getModel("edit").setData(JSON.parse(JSON.stringify(saved)));
                this._updateHeader();
                this._buildForms(false);
                this._loadAssessment();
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
