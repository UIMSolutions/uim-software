sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/m/MessageBox",
    "sap/m/Label",
    "sap/m/Text",
    "sap/m/Input",
    "sap/m/TextArea",
    "sap/m/DatePicker",
    "sap/m/StepInput",
    "sap/m/Switch",
    "sap/m/Select",
    "sap/m/ComboBox",
    "sap/m/ObjectStatus",
    "sap/m/VBox",
    "sap/m/Table",
    "sap/m/Column",
    "sap/m/ColumnListItem",
    "sap/ui/core/Item",
    "sap/ui/core/ListItem",
    "sap/ui/layout/form/SimpleForm",
    "sap/uxap/ObjectPageSection",
    "sap/uxap/ObjectPageSubSection",
    "uim/apm/model/entities"
], function (BaseController, JSONModel, MessageBox, Label, Text, Input, TextArea, DatePicker, StepInput, Switch, Select,
    ComboBox, ObjectStatus, VBox, Table, Column, ColumnListItem, Item, ListItem, SimpleForm, ObjectPageSection,
    ObjectPageSubSection, entities) {
    "use strict";

    // Related objects shown on the equipment object page.
    var RELATED = {
        equipment: [
            { entity: "indicators", columns: ["name", "value", "unit", "status"] },
            { entity: "failure-modes", columns: ["name", "severity", "riskPriorityNumber", "riskClass"] },
            { entity: "instructions", columns: ["name", "instructionType", "priority"] }
        ]
    };
    var REF_TARGETS = ["models", "locations", "equipment"];

    return BaseController.extend("uim.apm.controller.EntityDetail", {
        onInit: function () {
            this.setModel(new JSONModel({ busy: false, editMode: false, isNew: false, data: {}, states: {}, refs: {}, related: {} }), "view");
            this.getRouter().getRoute("detail").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            if (!this.isAuthenticated()) { return; }
            var args = event.getParameter("arguments");
            if (!entities.has(args.entity)) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            var view = this.getModel("view");
            var isNew = args.id === "new";
            if (isNew && !this.can("write")) {
                this.getRouter().navTo("list", { entity: args.entity }, true);
                return;
            }
            this._entity = args.entity;
            this._meta = entities.get(args.entity);
            view.setData({
                busy: false, editMode: isNew, isNew: isNew, data: {}, states: {}, refs: view.getProperty("/refs") || {}, related: {},
                singular: this.text("entity." + args.entity + ".singular"),
                plural: this.text("entity." + args.entity + ".plural"),
                newTitle: this.text("detail.newTitle", [this.text("entity." + args.entity + ".singular")])
            });
            this._buildPage();
            this._loadRefs();
            if (isNew) {
                view.setProperty("/data", this._defaults());
            } else {
                this._load(args.id);
            }
            this.byId("objectPage").setSelectedSection(null);
        },

        _defaults: function () {
            var data = { id: "" };
            this._meta.sections.forEach(function (s) {
                s.fields.forEach(function (name) {
                    var f = entities.field(this._entity, name);
                    if (f.type === "enum" && !f.readOnly) { data[name] = f.values[0]; }
                    if (f.type === "bool") { data[name] = false; }
                    if (f.type === "number") { data[name] = 0; }
                }, this);
            }, this);
            return data;
        },

        _load: function (id) {
            var view = this.getModel("view");
            view.setProperty("/busy", true);
            return this.api.get(entities.url(this._entity, id)).then(function (data) {
                Object.keys(data).forEach(function (k) {
                    if (Array.isArray(data[k])) { data[k] = data[k].join(", "); } // tags edited as text
                });
                view.setProperty("/data", data);
                this._original = JSON.parse(JSON.stringify(data));
                this._loadRelated(id);
            }.bind(this)).catch(function (err) {
                if (err.status === 404) {
                    this.getRouter().getTargets().display("notFound");
                } else {
                    this.showError(err);
                }
            }.bind(this)).finally(function () {
                view.setProperty("/busy", false);
            });
        },

        /** Value help data for reference fields (id -> name). */
        _loadRefs: function () {
            var view = this.getModel("view");
            REF_TARGETS.forEach(function (target) {
                this.api.get(entities.url(target) + "?$top=1000&$orderby=name").then(function (data) {
                    view.setProperty("/refs/" + target, (data.resources || []).map(function (e) { return { id: e.id, name: e.name }; }));
                }).catch(function () { /* value help is optional */ });
            }, this);
        },

        _loadRelated: function (id) {
            var view = this.getModel("view");
            (RELATED[this._entity] || []).forEach(function (rel) {
                var filter = this._entity === "equipment" ? "equipmentId" : "modelId";
                this.api.get(entities.url(rel.entity) + "?" + filter + "=" + encodeURIComponent(id)).then(function (data) {
                    view.setProperty("/related/" + rel.entity, data.resources || []);
                }).catch(function () { /* optional */ });
            }, this);
        },

        // ---- page construction -------------------------------------------------------------

        _buildPage: function () {
            var page = this.byId("objectPage");
            page.destroySections();
            this._meta.sections.forEach(function (s) {
                page.addSection(new ObjectPageSection({
                    title: this.text(s.title),
                    titleUppercase: false,
                    visible: s.title === "section.admin" ? "{= !${view>/isNew} }" : true,
                    subSections: [new ObjectPageSubSection({ blocks: [this._form(s.fields)] })]
                }));
            }, this);
            (RELATED[this._entity] || []).forEach(function (rel) {
                page.addSection(new ObjectPageSection({
                    title: this.text("entity." + rel.entity + ".plural"),
                    titleUppercase: false,
                    visible: "{= !${view>/isNew} }",
                    subSections: [new ObjectPageSubSection({ blocks: [this._relatedTable(rel)] })]
                }));
            }, this);
            this._buildHeader();
        },

        _buildHeader: function () {
            var box = this.byId("headerContent");
            box.destroyItems();
            var fields = [this._meta.status, this._meta.highlight].filter(function (v, i, a) { return v && a.indexOf(v) === i; });
            if (this._entity === "failure-modes") { fields.push("riskPriorityNumber"); }
            fields.forEach(function (name) {
                var f = entities.field(this._entity, name);
                var path = "view>/data/" + name;
                box.addItem(new VBox({
                    items: [
                        new Label({ text: this.text("field." + name) }),
                        new ObjectStatus({
                            text: f.type === "enum" ? { path: path, formatter: this.enumText.bind(this, f.enumName) } : "{" + path + "}",
                            state: { path: path, formatter: name === "riskPriorityNumber" ? this.formatter.rpnState : this.formatter.state },
                            inverted: true
                        })
                    ]
                }).addStyleClass("sapUiMediumMarginEnd sapUiSmallMarginBottom"));
            }, this);
        },

        _form: function (fieldNames) {
            var content = [];
            fieldNames.forEach(function (name) {
                var f = entities.field(this._entity, name);
                var editable = !f.readOnly;
                content.push(new Label({ text: this.text("field." + name), required: !!f.required, showColon: true }));
                content.push(this._display(f));
                if (editable) { content.push(this._editor(f)); }
            }, this);
            return new SimpleForm({
                editable: true,
                layout: "ColumnLayout",
                columnsM: 2,
                columnsL: 2,
                columnsXL: 3,
                content: content
            });
        },

        /** True when the field shows its editor in the current state. */
        _editVisible: function (f) {
            if (f.readOnly) { return false; }
            if (f.name === "id") { return "{= ${view>/editMode} && ${view>/isNew} }"; }
            return "{view>/editMode}";
        },

        _displayVisible: function (f) {
            if (f.readOnly) { return true; }
            if (f.name === "id") { return "{= !(${view>/editMode} && ${view>/isNew}) }"; }
            return "{= !${view>/editMode} }";
        },

        _display: function (f) {
            var path = "view>/data/" + f.name;
            var visible = this._displayVisible(f);
            switch (f.type) {
            case "enum":
                return new ObjectStatus({
                    text: { path: path, formatter: this.enumText.bind(this, f.enumName) },
                    state: { path: path, formatter: this.formatter.state }, visible: visible
                });
            case "date":
                return new Text({ text: { path: path, formatter: this.formatter.date }, visible: visible });
            case "datetime":
                return new Text({ text: { path: path, formatter: this.formatter.dateTime }, visible: visible });
            case "bool":
                return new Text({ text: { path: path, formatter: function (v) { return this.text(v ? "yes" : "no"); }.bind(this) }, visible: visible });
            case "ref":
                return new Text({
                    text: { parts: [path, "view>/refs/" + f.target], formatter: this._refText },
                    visible: visible
                });
            default:
                return new Text({ text: "{" + path + "}", visible: visible, renderWhitespace: f.type === "textarea" });
            }
        },

        _refText: function (id, refs) {
            if (!id) { return ""; }
            var hit = (refs || []).find(function (r) { return r.id === id; });
            return hit ? hit.name + " (" + id + ")" : id;
        },

        _editor: function (f) {
            var path = "view>/data/" + f.name;
            var common = {
                visible: this._editVisible(f),
                valueState: "{= ${view>/states/" + f.name + "} || 'None' }",
                valueStateText: "{view>/stateTexts/" + f.name + "}"
            };
            switch (f.type) {
            case "textarea":
                return new TextArea(Object.assign({ value: "{" + path + "}", rows: 3, growing: true, width: "100%" }, common));
            case "date":
                return new DatePicker(Object.assign({ value: "{" + path + "}", valueFormat: "yyyy-MM-dd", displayFormat: "medium" }, common));
            case "number":
                return new StepInput(Object.assign({ value: "{" + path + "}", min: f.min, max: f.max, width: "100%" }, common));
            case "bool":
                return new Switch({ state: "{" + path + "}", visible: common.visible, customTextOn: this.text("yes"), customTextOff: this.text("no") });
            case "enum":
                return new Select({
                    selectedKey: "{" + path + "}", visible: common.visible, width: "100%", forceSelection: true,
                    items: f.values.map(function (v) { return new Item({ key: v, text: this.enumText(f.enumName, v) }); }, this)
                });
            case "ref":
                return new ComboBox(Object.assign({
                    selectedKey: "{" + path + "}", width: "100%", showSecondaryValues: true, filterSecondaryValues: true,
                    placeholder: this.text("detail.selectRef"),
                    items: { path: "view>/refs/" + f.target, templateShareable: false,
                        template: new ListItem({ key: "{view>id}", text: "{view>name}", additionalText: "{view>id}" }) }
                }, common));
            default:
                return new Input(Object.assign({
                    value: "{" + path + "}", width: "100%",
                    placeholder: f.name === "id" ? this.text("detail.idPlaceholder") : (f.type === "tags" ? this.text("detail.tagsPlaceholder") : "")
                }, common));
            }
        },

        _relatedTable: function (rel) {
            var cells = rel.columns.map(function (name) {
                var f = entities.field(rel.entity, name);
                var path = "view>" + name;
                return f.type === "enum"
                    ? new ObjectStatus({ text: { path: path, formatter: this.enumText.bind(this, f.enumName) }, state: { path: path, formatter: this.formatter.state } })
                    : new Text({ text: "{" + path + "}" });
            }, this);
            return new Table({
                noDataText: this.text("noData"),
                columns: rel.columns.map(function (name) { return new Column({ header: new Text({ text: this.text("field." + name) }) }); }, this),
                items: {
                    path: "view>/related/" + rel.entity, templateShareable: false,
                    template: new ColumnListItem({
                        type: "Navigation", cells: cells,
                        press: function (e) {
                            this.getRouter().navTo("detail", { entity: rel.entity, id: e.getSource().getBindingContext("view").getProperty("id") });
                        }.bind(this)
                    })
                }
            });
        },

        // ---- actions -------------------------------------------------------------------------

        onEdit: function () {
            this.getModel("view").setProperty("/editMode", true);
        },

        onCancel: function () {
            var view = this.getModel("view");
            view.setProperty("/states", {});
            if (view.getProperty("/isNew")) {
                this.navBack("list", { entity: this._entity });
                return;
            }
            view.setProperty("/data", JSON.parse(JSON.stringify(this._original)));
            view.setProperty("/editMode", false);
        },

        onSave: function () {
            var view = this.getModel("view");
            var data = Object.assign({}, view.getProperty("/data"));
            if (!this._checkRequired(data)) { return; }
            ["createdBy", "createdAt", "modifiedBy", "modifiedAt", "tenantId"].forEach(function (k) { delete data[k]; });
            var isNew = view.getProperty("/isNew");
            if (isNew && !data.id) { delete data.id; }
            view.setProperty("/busy", true);
            var call = isNew ? this.api.post(entities.url(this._entity), data) : this.api.put(entities.url(this._entity, data.id), data);
            call.then(function (saved) {
                view.setProperty("/states", {});
                this.toast(isNew ? "detail.created" : "detail.saved", [saved.name]);
                if (isNew) {
                    this.getRouter().navTo("detail", { entity: this._entity, id: saved.id }, true);
                } else {
                    view.setProperty("/editMode", false);
                    this._load(saved.id);
                }
            }.bind(this)).catch(function (err) {
                this._markErrors(err);
                this.showError(err);
            }.bind(this)).finally(function () {
                view.setProperty("/busy", false);
            });
        },

        _checkRequired: function (data) {
            var view = this.getModel("view");
            var states = {}, texts = {}, ok = true;
            this._meta.sections.forEach(function (s) {
                s.fields.forEach(function (name) {
                    var f = entities.field(this._entity, name);
                    if (f.required && !String(data[name] === undefined || data[name] === null ? "" : data[name]).trim()) {
                        states[name] = "Error";
                        texts[name] = this.text("validation.required");
                        ok = false;
                    }
                }, this);
            }, this);
            view.setProperty("/states", states);
            view.setProperty("/stateTexts", texts);
            if (!ok) { this.toast("detail.fillRequired"); }
            return ok;
        },

        _markErrors: function (err) {
            var states = {}, texts = {};
            (err.details || []).forEach(function (d) {
                if (!d.target) { return; }
                states[d.target] = "Error";
                texts[d.target] = this.getBundle().hasText("validation." + d.code) ? this.text("validation." + d.code) : d.code;
            }, this);
            this.getModel("view").setProperty("/states", states);
            this.getModel("view").setProperty("/stateTexts", texts);
        },

        onDelete: function () {
            var data = this.getModel("view").getProperty("/data");
            MessageBox.warning(this.text("detail.deleteConfirm", [data.name || data.id]), {
                actions: [MessageBox.Action.DELETE, MessageBox.Action.CANCEL],
                emphasizedAction: MessageBox.Action.DELETE,
                onClose: function (action) {
                    if (action !== MessageBox.Action.DELETE) { return; }
                    this.api.del(entities.url(this._entity, data.id)).then(function () {
                        this.toast("detail.deleted", [data.name || data.id]);
                        this.getRouter().navTo("list", { entity: this._entity }, true);
                    }.bind(this)).catch(this.showError.bind(this));
                }.bind(this)
            });
        },

        onHelp: function () {
            this.getRouter().navTo("help", { topic: this._entity });
        },

        onNavOverview: function () {
            this.getRouter().navTo("overview");
        },

        onNavList: function () {
            this.getRouter().navTo("list", { entity: this._entity });
        }
    });
});
