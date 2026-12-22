sap.ui.define([
    "uim/siem/controller/BaseController",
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
    "sap/m/Dialog",
    "sap/m/MessageStrip",
    "sap/ui/model/type/DateTime"
], function (BaseController, JSONModel, SimpleForm, Title, Item, ListItem, Label, Text, Input, TextArea, StepInput,
    Switch, DatePicker, Select, ComboBox, ObjectStatus, Link, MessagePopover, MessageItem, Button, Panel, Table,
    Column, ColumnListItem, ObjectIdentifier, DateTimePicker, Dialog, MessageStrip, DateTime) {
    "use strict";

    const TITLE_FIELDS = ["incidentNumber", "alertNumber", "ruleCode", "assetTag", "value", "name", "title", "id"];
    const DISPLAY_FIELDS = ["title", "name", "message", "indicatorType", "hostname"];
    // Value help texts of references: number and name of the referenced object.
    const LABEL_FIELDS = ["incidentNumber", "alertNumber", "ruleCode", "assetTag", "value", "title", "name"];
    const OPEN_ALERT = ["open", "acknowledged", "investigating"];
    const ACTIVE_INCIDENT = ["open", "investigating", "contained", "eradicated", "recovered"];

    /**
     * Lifecycle quick actions per entity set: shown in the header when the object is in one of the `from`
     * states and the user holds the scope. The backend enforces the same rules (status policy, approvals,
     * assignees, escalation), so the buttons are a convenience, not the security boundary.
     * `prompt` asks for a reason field before the change; `handler` runs a controller function instead of a
     * status change (assign, escalate, dry run of a rule).
     */
    const ACTIONS = {
        alerts: [
            { key: "assignToMe", from: OPEN_ALERT, scope: "edit", icon: "sap-icon://employee", handler: "_assignToMe" },
            { key: "acknowledge", to: "acknowledged", from: ["open"], scope: "edit", icon: "sap-icon://accept" },
            { key: "investigate", to: "investigating", from: ["open", "acknowledged"], scope: "edit", icon: "sap-icon://inspection" },
            { key: "escalate", from: OPEN_ALERT, scope: "respond", type: "Emphasized", icon: "sap-icon://shield", handler: "_escalate" },
            { key: "resolve", to: "resolved", from: OPEN_ALERT.concat("escalated"), scope: "edit", type: "Accept", icon: "sap-icon://complete", prompt: "resolution" },
            { key: "falsePositive", to: "falsePositive", from: OPEN_ALERT, scope: "edit", type: "Reject", icon: "sap-icon://decline", prompt: "resolution" },
            { key: "reopen", to: "investigating", from: ["resolved"], scope: "edit", icon: "sap-icon://undo" }
        ],
        incidents: [
            { key: "investigate", to: "investigating", from: ["open"], scope: "respond", icon: "sap-icon://inspection" },
            { key: "contain", to: "contained", from: ["open", "investigating"], scope: "respond", type: "Emphasized", icon: "sap-icon://locked", prompt: "containmentActions" },
            { key: "eradicate", to: "eradicated", from: ["contained"], scope: "respond", icon: "sap-icon://delete" },
            { key: "recover", to: "recovered", from: ["eradicated"], scope: "respond", type: "Accept", icon: "sap-icon://restart" },
            { key: "closeIncident", to: "closed", from: ACTIVE_INCIDENT, scope: "approve", icon: "sap-icon://complete", prompt: ["summary", "lessonsLearned"] }
        ],
        "security-events": [
            { key: "suppress", to: "suppressed", from: ["received", "processed", "correlated"], scope: "edit", icon: "sap-icon://hide", prompt: "suppressionReason" },
            { key: "archive", to: "archived", from: ["received", "processed", "correlated", "suppressed"], scope: "edit", icon: "sap-icon://attachment-zip-file" }
        ],
        "correlation-rules": [
            { key: "testRule", from: ["draft", "testing", "enabled", "disabled"], scope: "engineer", icon: "sap-icon://lab", handler: "_testRule" },
            { key: "startTest", to: "testing", from: ["draft", "disabled"], scope: "engineer", icon: "sap-icon://process" },
            { key: "enable", to: "enabled", from: ["draft", "testing", "disabled"], scope: "approve", type: "Accept", icon: "sap-icon://activate" },
            { key: "disable", to: "disabled", from: ["enabled"], scope: "engineer", type: "Reject", icon: "sap-icon://pause" },
            { key: "retire", to: "retired", from: ["draft", "testing", "disabled"], scope: "engineer", icon: "sap-icon://past" }
        ],
        "threat-indicators": [
            { key: "expire", to: "expired", from: ["active"], scope: "edit", icon: "sap-icon://past" },
            { key: "activate", to: "active", from: ["expired"], scope: "edit", type: "Accept", icon: "sap-icon://activate" },
            { key: "revoke", to: "revoked", from: ["active", "expired"], scope: "approve", type: "Reject", icon: "sap-icon://decline" }
        ],
        assets: [
            { key: "maintenance", to: "maintenance", from: ["active"], scope: "edit", icon: "sap-icon://wrench" },
            { key: "activate", to: "active", from: ["maintenance"], scope: "edit", type: "Accept", icon: "sap-icon://activate" },
            { key: "decommission", to: "decommissioned", from: ["active", "maintenance"], scope: "approve", type: "Reject", icon: "sap-icon://decline" }
        ]
    };
    // Scope needed to create, change and delete objects of a set (backend editScopeOf).
    const EDIT_SCOPE = { incidents: "respond", "correlation-rules": "engineer" };

    return BaseController.extend("uim.siem.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, canEdit: false, errors: [], timeline: null, risk: null, sightings: null }), "detail");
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
            const editable = this._set !== "security-events" && this.session.can(EDIT_SCOPE[this._set] || "edit");
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, canEdit: editable, errors: [], timeline: null, risk: null, sightings: null });

            if (isNew) {
                this.getModel("edit").setData(Object.assign(this._defaults(), this.getOwnerComponent().takePrefill(this._set)));
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("siem/" + this._set + "/" + encodeURIComponent(this._id));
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

        /** Asks for the reason field(s) of a status change (resolution, containment actions, summary and lessons
         * learned, suppression reason); `action.prompt` is a field name or a list of field names. */
        _promptStatus: function (target, action) {
            const edit = this.getModel("edit");
            const fields = [].concat(action.prompt);
            const areas = fields.map((name) => new TextArea({ width: "100%", rows: 3, value: edit.getProperty("/" + name) || "" }));
            const content = [];
            fields.forEach((name, i) => content.push(
                new Label({ text: this.formatter.fieldLabel(this.getBundle(), name, this._set), labelFor: areas[i], required: true }), areas[i]));
            const dialog = new Dialog({
                title: this.text("action." + action.key),
                type: "Message",
                contentWidth: "28rem",
                content: content,
                beginButton: new Button({
                    text: this.text("common.ok"), type: "Emphasized",
                    press: () => {
                        const payload = {};
                        fields.forEach((name, i) => { payload[name] = areas[i].getValue().trim(); });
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

        /** Process panels of the object page: incident timeline, asset risk, indicator sightings. */
        _loadProcess: async function () {
            const detail = this.getModel("detail");
            detail.setProperty("/timeline", null);
            detail.setProperty("/risk", null);
            detail.setProperty("/sightings", null);
            const id = encodeURIComponent(this._id);
            try {
                if (this._set === "incidents") {
                    const t = await this.api.get("siem/incidents/" + id + "/timeline");
                    detail.setProperty("/timeline", {
                        alerts: (t.alerts || []).length,
                        events: t.eventCount || 0,
                        entries: (t.entries || []).map((e) => Object.assign(e, { kindText: this.text("timeline." + e.kind) }))
                    });
                } else if (this._set === "assets") {
                    detail.setProperty("/risk", await this.api.get("siem/assets/" + id + "/risk"));
                } else if (this._set === "threat-indicators") {
                    const r = await this.api.get("siem/threat-indicators/" + id + "/sightings");
                    detail.setProperty("/sightings", { events: r.events || [], total: (r.events || []).length });
                }
            } catch (e) {
                // panels are optional; the object itself is shown anyway
            }
        },

        severityText: function (v) {
            return this.formatter.enumText(this.getBundle(), "Severity", v);
        },

        severityState: function (v) {
            return this.formatter.statusState(v, "Severity");
        },

        alertStatusText: function (v) {
            return this.formatter.enumText(this.getBundle(), "AlertStatus", v);
        },

        alertStatusState: function (v) {
            return this.formatter.statusState(v, "AlertStatus");
        },

        formatTimelineHeader: function (pattern, alerts, events) {
            return (pattern || "").replace("{0}", alerts || 0).replace("{1}", events || 0);
        },

        formatTimelineDescription: function (kind, actor) {
            return [kind, actor].filter(Boolean).join(" \u00b7 ");
        },

        formatCountHeader: function (pattern, count) {
            return (pattern || "").replace("{0}", count || 0);
        },

        timelineIcon: function (kind) {
            return {
                incidentDetected: "sap-icon://flag", incidentContained: "sap-icon://locked", incidentClosed: "sap-icon://complete",
                alertRaised: "sap-icon://alert", alertAcknowledged: "sap-icon://accept", event: "sap-icon://activity-items"
            }[kind] || "sap-icon://circle-task";
        },

        onTimelinePress: function (event) {
            const e = event.getSource().getBindingContext("detail").getObject();
            if (e.entitySet && e.id && !(e.entitySet === this._set && e.id === this._id)) {
                this.getRouter().navTo("detail", { set: e.entitySet, id: encodeURIComponent(e.id) });
            }
        },

        onRiskAlertPress: function (event) {
            const id = event.getSource().getBindingContext("detail").getProperty("id");
            this.getRouter().navTo("detail", { set: "alerts", id: encodeURIComponent(id) });
        },

        onSightingPress: function (event) {
            const id = event.getSource().getBindingContext("detail").getProperty("id");
            this.getRouter().navTo("detail", { set: "security-events", id: encodeURIComponent(id) });
        },

        /** POST /alerts/:id/assign without assignee: the alert goes to the caller (open alerts become acknowledged). */
        _assignToMe: async function (data) {
            await this._run(async () => {
                const saved = await this.api.post("siem/alerts/" + encodeURIComponent(data.id) + "/assign", {});
                this._show(saved);
                this.toast("alert.assigned", [saved.alertNumber || saved.id, saved.assignedTo]);
            });
        },

        /** Escalation into a new or an active incident (POST /alerts/escalate). */
        _escalate: function (data) {
            const incident = new ComboBox({ width: "100%", showSecondaryValues: true, placeholder: this.text("escalate.newIncident") });
            this.api.get("siem/incidents", { $top: 200, orderby: "createdAt desc" }).then((r) => r.resources
                .filter((i) => ACTIVE_INCIDENT.indexOf(i.status) >= 0)
                .forEach((i) => incident.addItem(new ListItem({ key: i.id, text: i.incidentNumber + " – " + i.title, additionalText: i.severity }))))
                .catch(() => null);
            const title = new Input({ width: "100%", value: data.title });
            const category = new Select({ width: "100%", selectedKey: "other",
                items: this.meta("incidents").fields.find((f) => f.name === "category").values
                    .map((v) => new Item({ key: v, text: this.formatter.enumText(this.getBundle(), "IncidentCategory", v) })) });
            const summary = new TextArea({ width: "100%", rows: 3, value: data.description || "" });
            const newOnly = [title, category, summary];
            incident.attachSelectionChange(() => newOnly.forEach((c) => c.setEnabled(!incident.getSelectedKey())));
            const dialog = new Dialog({
                title: this.text("escalate.title"),
                contentWidth: "30rem",
                content: [new SimpleForm({
                    editable: true, layout: "ResponsiveGridLayout", labelSpanM: 12, labelSpanL: 12,
                    content: [
                        new Text({ text: this.text("escalate.text", [data.alertNumber || data.id]) }),
                        new Label({ text: this.text("escalate.incident"), labelFor: incident }), incident,
                        new Label({ text: this.formatter.fieldLabel(this.getBundle(), "title", "incidents"), labelFor: title }), title,
                        new Label({ text: this.formatter.fieldLabel(this.getBundle(), "category", "incidents"), labelFor: category }), category,
                        new Label({ text: this.formatter.fieldLabel(this.getBundle(), "summary", "incidents"), labelFor: summary }), summary
                    ]
                })],
                beginButton: new Button({
                    text: this.text("action.escalate"), type: "Emphasized",
                    press: async () => {
                        dialog.close();
                        const body = { alertIds: [data.id] };
                        if (incident.getSelectedKey()) {
                            body.incidentId = incident.getSelectedKey();
                        } else {
                            Object.assign(body, { title: title.getValue().trim(), category: category.getSelectedKey(), summary: summary.getValue().trim() });
                        }
                        await this._run(async () => {
                            const created = await this.api.post("siem/alerts/escalate", body);
                            this._refCache = {};
                            this.toast("escalate.done", [created.incidentNumber || created.id]);
                            this.getRouter().navTo("detail", { set: "incidents", id: encodeURIComponent(created.id) });
                        });
                    }
                }),
                endButton: new Button({ text: this.text("common.cancel"), press: () => dialog.close() }),
                afterClose: () => dialog.destroy()
            });
            this.getView().addDependent(dialog);
            dialog.open();
        },

        /** Dry run of a rule against the stored events of the lookback window (POST correlation-rules/:id/test). */
        _testRule: async function (data) {
            await this._run(async () => {
                const r = await this.api.post("siem/correlation-rules/" + encodeURIComponent(data.id) + "/test");
                const model = new JSONModel(r);
                const samples = new Table({
                    noDataText: this.text("ruleTest.noMatches"),
                    columns: [new Column({ header: new Text({ text: this.formatter.fieldLabel(this.getBundle(), "timestamp") }), width: "11rem" }),
                        new Column({ header: new Text({ text: this.formatter.fieldLabel(this.getBundle(), "message") }) }),
                        new Column({ header: new Text({ text: this.text("ruleTest.group") }), minScreenWidth: "Tablet", demandPopin: true })],
                    items: { path: "test>/samples", template: new ColumnListItem({ type: "Navigation",
                        press: (e) => { dialog.close(); this.getRouter().navTo("detail", { set: "security-events", id: encodeURIComponent(e.getSource().getBindingContext("test").getProperty("id")) }); },
                        cells: [new Text({ text: { path: "test>timestamp", formatter: this.formatter.dateTime } }), new Text({ text: "{test>message}" }), new Text({ text: "{test>groupKey}" })] }) }
                });
                const dialog = new Dialog({
                    title: this.text("ruleTest.title", [data.ruleCode || data.id]),
                    contentWidth: "44rem",
                    content: [
                        new MessageStrip({
                            text: this.text("ruleTest.summary", [r.evaluated, r.matched, r.alerts, Math.round((r.lookbackMinutes || 0) / 60)]),
                            type: r.alerts > 0 ? "Warning" : "Success", showIcon: true
                        }).addStyleClass("sapUiSmallMargin"),
                        samples
                    ],
                    endButton: new Button({ text: this.text("common.close"), press: () => dialog.close() }),
                    afterClose: () => dialog.destroy()
                });
                dialog.setModel(model, "test");
                this.getView().addDependent(dialog);
                dialog.open();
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
         * e.g. an incident shows its alerts, an asset its alerts and events. Loaded lazily with a field filter.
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
                    this.api.get("siem/" + meta.entitySet, filter).then((r) => {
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
                combo.addItem(new ListItem({ key: "", text: "" }));
                items.forEach((it) => combo.addItem(new ListItem({ key: it.id, text: it.id, additionalText: it.label })));
                combo.setSelectedKey(this.getModel("edit").getProperty("/" + f.name));
            });
            return combo;
        },

        _loadRef: function (set) {
            if (!this._refCache[set]) {
                this._refCache[set] = this.api.get("siem/" + set, { $top: 1000, orderby: "id" })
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
                    ? await this.api.post("siem/" + this._set, payload)
                    : await this.api.put("siem/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
                await this.api.del("siem/" + this._set + "/" + encodeURIComponent(this._id));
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
                const saved = await this.api.put("siem/" + this._set + "/" + encodeURIComponent(this._id), Object.assign({ status: status }, extra || {}));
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
