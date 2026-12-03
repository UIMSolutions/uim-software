sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/m/Column",
    "sap/m/ColumnListItem",
    "sap/m/Text",
    "sap/m/ObjectIdentifier",
    "sap/m/ObjectStatus",
    "sap/m/ObjectNumber",
    "sap/m/ViewSettingsDialog",
    "sap/m/ViewSettingsItem",
    "uim/apm/model/entities"
], function (BaseController, JSONModel, Column, ColumnListItem, Text, ObjectIdentifier, ObjectStatus, ObjectNumber,
    ViewSettingsDialog, ViewSettingsItem, entities) {
    "use strict";

    return BaseController.extend("uim.apm.controller.EntityList", {
        onInit: function () {
            this.setModel(new JSONModel({ busy: false, items: [], count: 0, search: "", orderBy: "name", descending: false }), "view");
            this.getRouter().getRoute("list").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            if (!this.isAuthenticated()) { return; }
            var key = event.getParameter("arguments").entity;
            if (!entities.has(key)) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            var view = this.getModel("view");
            if (this._entity !== key) {
                this._entity = key;
                this._meta = entities.get(key);
                view.setProperty("/search", "");
                view.setProperty("/orderBy", "name");
                view.setProperty("/descending", false);
                view.setProperty("/icon", this._meta.icon);
                view.setProperty("/title", this.text("entity." + key + ".plural"));
                view.setProperty("/description", this.text("entity." + key + ".description"));
                this._buildTable();
                if (this._sortDialog) { this._sortDialog.destroy(); this._sortDialog = null; }
            }
            this._load();
        },

        /** Columns and cell templates are derived from the entity metadata. */
        _buildTable: function () {
            var table = this.byId("table");
            var key = this._entity;
            table.unbindItems();
            table.destroyColumns();
            var cells = [];
            this._meta.columns.forEach(function (name, i) {
                var f = entities.field(key, name);
                table.addColumn(new Column({
                    header: new Text({ text: this.text("field." + name), wrapping: false }),
                    importance: i < 2 ? "High" : (i < 4 ? "Medium" : "Low"),
                    hAlign: f.type === "number" ? "End" : "Begin",
                    width: i === 0 ? "16rem" : undefined
                }));
                cells.push(this._cell(f, i === 0));
            }, this);
            table.bindItems({
                path: "view>/items",
                template: new ColumnListItem({
                    type: "Navigation",
                    press: this.onItemPress.bind(this),
                    highlight: this._meta.highlight ? { path: "view>" + this._meta.highlight, formatter: this.formatter.state } : "None",
                    cells: cells
                }),
                templateShareable: false
            });
        },

        _cell: function (f, isTitle) {
            var path = "view>" + f.name;
            if (isTitle) {
                return new ObjectIdentifier({ title: "{" + path + "}", text: "{view>id}" });
            }
            switch (f.type) {
            case "enum":
                return new ObjectStatus({
                    text: { path: path, formatter: this.enumText.bind(this, f.enumName) },
                    state: { path: path, formatter: this.formatter.state }
                });
            case "number":
                return f.name === "riskPriorityNumber"
                    ? new ObjectNumber({ number: "{" + path + "}", state: { path: path, formatter: this.formatter.rpnState } })
                    : new ObjectNumber({ number: "{" + path + "}" });
            case "date":
                return new ObjectStatus({
                    text: { path: path, formatter: this.formatter.date },
                    state: f.name === "nextMaintenanceDate"
                        ? { path: path, formatter: function (v) { return this.formatter.isOverdue(v) ? "Error" : "None"; }.bind(this) }
                        : "None"
                });
            case "datetime":
                return new Text({ text: { path: path, formatter: this.formatter.dateTime } });
            case "bool":
                return new Text({ text: { path: path, formatter: function (v) { return this.text(v ? "yes" : "no"); }.bind(this) } });
            default:
                return new Text({ text: "{" + path + "}", wrapping: false });
            }
        },

        _load: function () {
            var view = this.getModel("view");
            var params = new URLSearchParams();
            if (view.getProperty("/search")) { params.set("$search", view.getProperty("/search")); }
            params.set("$orderby", view.getProperty("/orderBy") + (view.getProperty("/descending") ? " desc" : ""));
            params.set("$top", "1000");
            view.setProperty("/busy", true);
            this.api.get(entities.url(this._entity) + "?" + params.toString()).then(function (data) {
                view.setProperty("/items", data.resources || []);
                view.setProperty("/count", data.count || 0);
                view.setProperty("/countText", this.text("list.count", [this.text("entity." + this._entity + ".plural"), data.count || 0]));
            }.bind(this)).catch(this.showError.bind(this)).finally(function () {
                view.setProperty("/busy", false);
            });
        },

        onSearch: function () {
            this._load();
        },

        onRefresh: function () {
            this._load();
        },

        onSort: function () {
            if (!this._sortDialog) {
                var view = this.getModel("view");
                this._sortDialog = new ViewSettingsDialog({
                    sortItems: this._meta.columns.map(function (name) {
                        return new ViewSettingsItem({ key: name, text: this.text("field." + name), selected: name === view.getProperty("/orderBy") });
                    }, this),
                    sortDescending: view.getProperty("/descending"),
                    confirm: function (e) {
                        view.setProperty("/orderBy", e.getParameter("sortItem").getKey());
                        view.setProperty("/descending", e.getParameter("sortDescending"));
                        this._load();
                    }.bind(this)
                });
                this.getView().addDependent(this._sortDialog);
            }
            this._sortDialog.open();
        },

        onCreate: function () {
            this.getRouter().navTo("detail", { entity: this._entity, id: "new" });
        },

        onItemPress: function (event) {
            var id = event.getSource().getBindingContext("view").getProperty("id");
            this.getRouter().navTo("detail", { entity: this._entity, id: id });
        }
    });
});
