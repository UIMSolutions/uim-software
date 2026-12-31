sap.ui.define([
    "uim/bw/controller/BaseController",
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
    "sap/ui/model/type/DateTime",
    "sap/m/List",
    "sap/m/StandardListItem"
], function (BaseController, JSONModel, SimpleForm, Title, Item, ListItem, Label, Text, Input, TextArea, StepInput,
    Switch, DatePicker, Select, ComboBox, ObjectStatus, Link, MessagePopover, MessageItem, Button, Panel, Table,
    Column, ColumnListItem, ObjectIdentifier, DateTimePicker, Dialog, MessageStrip, DateTime, List, StandardListItem) {
    "use strict";

    const TITLE_FIELDS = ["technicalName", "runNumber", "name", "id"];
    const DISPLAY_FIELDS = ["name", "objectName", "description", "message"];
    // Value help texts of references: technical name and name of the referenced object.
    const LABEL_FIELDS = ["technicalName", "runNumber", "name"];
    const USABLE = ["active", "revised"];

    /**
     * Quick actions in the header, shown when the object is in one of the `from` states and the user holds the
     * scope. The backend enforces the same rules (status policy, four-eyes scopes, activation of dependencies),
     * so the buttons are a convenience, not the security boundary. A change of an active object makes it
     * "revised" automatically, so there is no "revise" button. `sets` limits an action to entity sets, `all`
     * makes it available to every versioned set; `handler` runs a controller function instead of a status change.
     */
    const ACTIONS = [
        { key: "activate", to: "active", from: ["draft", "revised"], scope: "approve", type: "Accept", icon: "sap-icon://activate", all: true },
        { key: "executeQuery", from: USABLE, scope: "analyze", type: "Emphasized", icon: "sap-icon://media-play", sets: ["queries"], handler: "_executeQuery" },
        { key: "runChain", from: USABLE, scope: "integrate", type: "Emphasized", icon: "sap-icon://process", sets: ["process-chains"], handler: "_runChain" },
        { key: "lineage", from: ["draft", "active", "revised", "obsolete"], scope: "display", icon: "sap-icon://org-chart", all: true, handler: "_showLineage" },
        { key: "markObsolete", to: "obsolete", from: USABLE, scope: "approve", type: "Reject", icon: "sap-icon://past", all: true, prompt: true }
    ];
    // Sets with run history (GET :set/:id/runs).
    const RUN_SETS = ["process-chains", "data-transfer-processes", "queries"];
    // Sets that are written by the system only (run logs).
    const READ_ONLY = ["run-logs"];

    return BaseController.extend("uim.bw.controller.EntityDetail", {
        helpTopic: "objectPage",

        onInit: function () {
            this.setModel(new JSONModel({}), "edit");
            this.setModel(new JSONModel({ editMode: false, isNew: false, canEdit: false, errors: [], whereUsed: null, runs: null }), "detail");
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
            const editable = READ_ONLY.indexOf(this._set) < 0 && this.canMaintain(this._set);
            detail.setData({ set: this._set, editMode: isNew, isNew: isNew, canEdit: editable, versioned: !!this._meta.versioned,
                errors: [], whereUsed: null, runs: null });

            if (isNew) {
                this.getModel("edit").setData(Object.assign(this._defaults(), this.getOwnerComponent().takePrefill(this._set)));
                this._updateHeader();
                this._buildForms(true);
                return;
            }
            const page = this.byId("detailPage");
            page.setBusy(true);
            try {
                const item = await this.api.get("bw/" + this._set + "/" + encodeURIComponent(this._id));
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
            if (!this._meta.versioned || !status) {
                return;
            }
            ACTIONS.filter((a) => (a.all || a.sets.indexOf(this._set) >= 0) && can[a.scope] && a.from.indexOf(data.status) >= 0)
                .forEach((a, index) => {
                    const button = new Button({
                        text: this.text("action." + a.key),
                        type: a.type || "Default",
                        icon: a.icon,
                        tooltip: a.to ? this.formatter.enumText(this.getBundle(), status.enum, a.to) : this.text("action." + a.key),
                        press: () => {
                            if (a.handler) this[a.handler](data);
                            else if (a.prompt) this._confirmStatus(a);
                            else this._setStatus(a.to);
                        }
                    });
                    title.insertAction(button, index);
                    this._actionButtons.push(button);
                });
        },

        /** Obsolete is final: the object is sealed and can only be deleted afterwards, so the user confirms it. */
        _confirmStatus: async function (action) {
            const name = this.getModel("detail").getProperty("/title");
            if (await this.confirm("action." + action.key + ".confirm", [name])) {
                this._setStatus(action.to);
            }
        },

        /** Process panels of the object page: where-used list and run history. */
        _loadProcess: async function () {
            const detail = this.getModel("detail");
            detail.setProperty("/whereUsed", null);
            detail.setProperty("/runs", null);
            const base = "bw/" + this._set + "/" + encodeURIComponent(this._id);
            const usage = this.api.get(base + "/where-used").then((r) => detail.setProperty("/whereUsed", {
                total: r.total || 0,
                items: (r.items || []).filter((u) => u.entitySet !== "run-logs")
                    .map((u) => Object.assign(u, { setText: this.setTitle(u.entitySet, false) }))
            })).catch(() => null);
            const runs = RUN_SETS.indexOf(this._set) < 0 ? null
                : this.api.get(base + "/runs", { top: 20 }).then((r) => detail.setProperty("/runs", { items: r.resources || [], total: r.count || 0 }))
                    .catch(() => null);
            await Promise.all([usage, runs]);
        },

        statusText: function (v) {
            return this.formatter.enumText(this.getBundle(), "ObjectStatus", v);
        },

        statusState: function (v) {
            return this.formatter.statusState(v, "ObjectStatus");
        },

        runText: function (v) {
            return this.formatter.enumText(this.getBundle(), "RunStatus", v);
        },

        runState: function (v) {
            return this.formatter.statusState(v, "RunStatus");
        },

        runTypeText: function (v) {
            return this.formatter.enumText(this.getBundle(), "RunType", v);
        },

        formatCountHeader: function (pattern, count) {
            return (pattern || "").replace("{0}", count || 0);
        },

        formatRunLine: function (records, ms) {
            return this.text("launchpad.runLine", [this.formatter.integer(records || 0), this.formatter.milliseconds(ms || 0)]);
        },

        onUsagePress: function (event) {
            const u = event.getSource().getBindingContext("detail").getObject();
            this.getRouter().navTo("detail", { set: u.entitySet, id: encodeURIComponent(u.id) });
        },

        onRunPress: function (event) {
            const id = event.getSource().getBindingContext("detail").getProperty("id");
            this.getRouter().navTo("detail", { set: "run-logs", id: encodeURIComponent(id) });
        },

        /** Runs a process chain now (POST process-chains/:id/run); the result shows the chain run and its steps. */
        _runChain: async function (data) {
            await this._run(async () => {
                const run = await this.api.post("bw/process-chains/" + encodeURIComponent(data.id) + "/run", {});
                const model = new JSONModel(run);
                const dialog = new Dialog({
                    title: this.text("runChain.title", [data.technicalName || data.id]),
                    contentWidth: "40rem",
                    content: [
                        new MessageStrip({
                            text: this.text("runChain.summary", [this.runText(run.status), this.formatter.integer(run.records || 0),
                                this.formatter.milliseconds(run.durationMs || 0)]),
                            type: { succeeded: "Success", warning: "Warning", failed: "Error" }[run.status] || "Information",
                            showIcon: true
                        }).addStyleClass("sapUiSmallMargin"),
                        this._runTable("run>/steps", "run", () => dialog.close())
                    ],
                    endButton: new Button({ text: this.text("common.close"), press: () => dialog.close() }),
                    afterClose: () => dialog.destroy()
                });
                dialog.setModel(model, "run");
                this.getView().addDependent(dialog);
                dialog.open();
                const saved = await this.api.get("bw/process-chains/" + encodeURIComponent(data.id));
                this._show(saved);
            });
        },

        _runTable: function (path, modelName, beforeNavigate) {
            return new Table({
                noDataText: this.text("runs.none"),
                columns: [
                    new Column({ header: new Text({ text: this.formatter.fieldLabel(this.getBundle(), "objectName") }) }),
                    new Column({ header: new Text({ text: this.formatter.fieldLabel(this.getBundle(), "status") }), width: "8rem" }),
                    new Column({ header: new Text({ text: this.formatter.fieldLabel(this.getBundle(), "records") }), hAlign: "End", width: "7rem" }),
                    new Column({ header: new Text({ text: this.formatter.fieldLabel(this.getBundle(), "message") }), minScreenWidth: "Tablet", demandPopin: true })
                ],
                items: {
                    path: path,
                    template: new ColumnListItem({
                        type: "Navigation",
                        press: (e) => {
                            const id = e.getSource().getBindingContext(modelName).getProperty("id");
                            beforeNavigate();
                            this.getRouter().navTo("detail", { set: "run-logs", id: encodeURIComponent(id) });
                        },
                        cells: [
                            new ObjectIdentifier({ title: "{" + modelName + ">objectName}", text: "{" + modelName + ">runNumber}" }),
                            new ObjectStatus({ text: { path: modelName + ">status", formatter: this.runText.bind(this) },
                                state: { path: modelName + ">status", formatter: this.runState.bind(this) } }),
                            new Text({ text: { path: modelName + ">records", formatter: this.formatter.integer } }),
                            new Text({ text: "{" + modelName + ">message}" })
                        ]
                    })
                }
            });
        },

        /**
         * Executes a query (POST queries/:id/execute): asks for the values of its variables, then shows the result
         * rows with the characteristics and key figures of the query.
         */
        _executeQuery: function (data) {
            const names = (data.variables || "").split(",").map((v) => v.trim()).filter(Boolean);
            const inputs = names.map((n) => new Input({ width: "100%", required: true, placeholder: n }));
            const run = async () => {
                const variables = {};
                names.forEach((n, i) => { variables[n] = inputs[i].getValue().trim(); });
                await this._run(async () => {
                    const result = await this.api.post("bw/queries/" + encodeURIComponent(data.id) + "/execute", {
                        variables: variables, language: localStorage.getItem("bw.language") || "en"
                    });
                    this._showQueryResult(data, result);
                    this._show(await this.api.get("bw/queries/" + encodeURIComponent(data.id)));
                });
            };
            if (!names.length) {
                run();
                return;
            }
            const content = [];
            names.forEach((n, i) => content.push(new Label({ text: n, labelFor: inputs[i], required: true }), inputs[i]));
            const dialog = new Dialog({
                title: this.text("executeQuery.variables", [data.technicalName || data.id]),
                contentWidth: "26rem",
                content: [new SimpleForm({ editable: true, layout: "ResponsiveGridLayout", labelSpanM: 12, labelSpanL: 12, content: content })],
                beginButton: new Button({
                    text: this.text("action.executeQuery"), type: "Emphasized",
                    press: () => {
                        const empty = inputs.filter((i) => !i.getValue().trim());
                        inputs.forEach((i) => i.setValueState(i.getValue().trim() ? "None" : "Error"));
                        if (empty.length) return;
                        dialog.close();
                        run();
                    }
                }),
                endButton: new Button({ text: this.text("common.cancel"), press: () => dialog.close() }),
                afterClose: () => dialog.destroy()
            });
            this.getView().addDependent(dialog);
            dialog.open();
        },

        _showQueryResult: function (query, result) {
            const columns = result.columns || [];
            const model = new JSONModel(result);
            const table = new Table({
                noDataText: this.text("executeQuery.noRows"),
                growing: true,
                growingThreshold: 50,
                columns: columns.map((c) => new Column({
                    header: new Text({ text: c.name }),
                    hAlign: c.role === "keyFigure" ? "End" : "Begin"
                })),
                items: {
                    path: "result>/rows",
                    template: new ColumnListItem({
                        cells: columns.map((c) => new Text({
                            text: { path: "result>" + c.name, formatter: c.role === "keyFigure" ? this.formatter.number : undefined }
                        }))
                    })
                }
            });
            const meta = result.meta || {};
            const dialog = new Dialog({
                title: this.text("executeQuery.title", [query.technicalName || query.id]),
                contentWidth: "48rem",
                resizable: true,
                content: [
                    new MessageStrip({
                        text: this.text("executeQuery.summary", [(result.rows || []).length, result.runNumber || "", meta.executionMode || "remote"]),
                        type: "Success", showIcon: true
                    }).addStyleClass("sapUiSmallMargin"),
                    table
                ],
                endButton: new Button({ text: this.text("common.close"), press: () => dialog.close() }),
                afterClose: () => dialog.destroy()
            });
            dialog.setModel(model, "result");
            this.getView().addDependent(dialog);
            dialog.open();
        },

        /** Data lineage (GET :set/:id/lineage): objects the object uses (upstream) and objects that use it (downstream). */
        _showLineage: async function (data) {
            await this._run(async () => {
                const r = await this.api.get("bw/" + this._set + "/" + encodeURIComponent(data.id) + "/lineage", { depth: 3 });
                const nodes = (r.nodes || []).filter((n) => n.level !== 0)
                    .sort((a, b) => a.direction.localeCompare(b.direction) || Math.abs(a.level) - Math.abs(b.level) || a.entitySet.localeCompare(b.entitySet))
                    .map((n) => Object.assign(n, {
                        setText: this.setTitle(n.entitySet, false),
                        directionText: this.text("lineage." + n.direction, [Math.abs(n.level)])
                    }));
                const model = new JSONModel({ nodes: nodes });
                const list = new List({
                    noDataText: this.text("lineage.none"),
                    items: {
                        path: "lin>/nodes",
                        template: new StandardListItem({
                            title: "{lin>label}",
                            description: "{lin>setText} · {lin>id}",
                            info: "{lin>directionText}",
                            icon: { path: "lin>direction", formatter: (d) => d === "uses" ? "sap-icon://arrow-left" : "sap-icon://arrow-right" },
                            highlight: { path: "lin>status", formatter: this.statusState.bind(this) },
                            type: "Navigation",
                            press: (e) => {
                                const n = e.getSource().getBindingContext("lin").getObject();
                                dialog.close();
                                this.getRouter().navTo("detail", { set: n.entitySet, id: encodeURIComponent(n.id) });
                            }
                        })
                    }
                });
                const dialog = new Dialog({
                    title: this.text("lineage.title", [this.getModel("detail").getProperty("/title")]),
                    contentWidth: "36rem",
                    content: [list],
                    endButton: new Button({ text: this.text("common.close"), press: () => dialog.close() }),
                    afterClose: () => dialog.destroy()
                });
                dialog.setModel(model, "lin");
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
         * e.g. an InfoArea shows its InfoObjects and DataStore objects. Loaded lazily with a field filter.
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
                    this.api.get("bw/" + meta.entitySet, filter).then((r) => {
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
                this._refCache[set] = this.api.get("bw/" + set, { $top: 1000, orderby: "id" })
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
                    ? await this.api.post("bw/" + this._set, payload)
                    : await this.api.put("bw/" + this._set + "/" + encodeURIComponent(this._id), payload);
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
                await this.api.del("bw/" + this._set + "/" + encodeURIComponent(this._id));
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
                const saved = await this.api.put("bw/" + this._set + "/" + encodeURIComponent(this._id), Object.assign({ status: status }, extra || {}));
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
