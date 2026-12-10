sap.ui.define([
    "uim/siem/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/m/Column",
    "sap/m/ColumnListItem",
    "sap/m/Text",
    "sap/m/ObjectIdentifier",
    "sap/m/ObjectStatus",
    "sap/m/ObjectNumber"
], function (BaseController, JSONModel, Column, ColumnListItem, Text, ObjectIdentifier, ObjectStatus, ObjectNumber) {
    "use strict";

    // First column that identifies a row; the subtitle (code / version) is shown below it.
    const TITLE_FIELDS = ["incidentNumber", "alertNumber", "ruleCode", "assetTag", "value", "message", "name"];
    const SUBTITLE_FIELDS = ["title", "name"];
    // Query parameters of a deep link that are not field filters.
    const RESERVED = ["status", "search"];
    const MAX_COLUMNS = 7;

    return BaseController.extend("uim.siem.controller.EntityList", {
        helpTopic: "listReport",

        onInit: function () {
            this.setModel(new JSONModel({ resources: [], statusOptions: [], sortOptions: [] }), "list");
            this.getRouter().getRoute("list").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            const args = event.getParameter("arguments");
            const set = args.set;
            const query = args["?query"] || {};
            const meta = this.meta(set);
            if (!meta) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            if (this._set !== set) {
                this._set = set;
                this._meta = meta;
                this._setupModel();
                this._buildTable();
            }
            // Deep link from the launchpad / notifications, e.g. #/alerts?status=open&severity=critical
            const list = this.getModel("list");
            if (Object.keys(query).length) {
                list.setProperty("/status", query.status || "");
                list.setProperty("/search", query.search || "");
                const filters = Object.keys(query).filter((k) => RESERVED.indexOf(k) < 0 && meta.fields.some((f) => f.name === k))
                    .map((k) => ({ field: k, value: query[k], text: this._filterText(k, query[k]) }));
                list.setProperty("/filters", filters);
            } else {
                list.setProperty("/filters", []);
            }
            this._load();
        },

        _setupModel: function () {
            const bundle = this.getBundle();
            const meta = this._meta;
            const statusField = meta.fields.find((f) => f.name === "status");
            const statusOptions = [{ key: "", text: this.text("list.allStatuses") }].concat(
                statusField ? statusField.values.map((v) => ({ key: v, text: this.formatter.enumText(bundle, statusField.enum, v) })) : []);
            const sortOptions = meta.fields
                .filter((f) => f.column || f.name === "createdAt" || f.name === "modifiedAt")
                .map((f) => ({ key: f.name, text: this.formatter.fieldLabel(bundle, f.name, this._set) }));

            this.getModel("list").setData({
                set: this._set,
                title: this.setTitle(this._set),
                description: this.text("entity." + this._set + ".description"),
                noDataText: this.text("list.noData"),
                search: "",
                status: "",
                orderBy: "createdAt",
                descending: true,
                statusOptions: statusOptions,
                sortOptions: sortOptions,
                resources: [],
                filters: [],
                countText: ""
            });
            this.helpTopic = "entity_" + this._set;
        },

        /** Columns come from the backend metadata (fields annotated @Column). */
        _buildTable: function () {
            const bundle = this.getBundle();
            const table = this.byId("table");
            table.unbindItems();
            table.destroyColumns();

            const columns = this._meta.fields.filter((f) => f.column).slice(0, MAX_COLUMNS);
            const titleField = TITLE_FIELDS.find((n) => columns.some((c) => c.name === n));
            const subtitleField = (columns.find((c) => c.name !== titleField && SUBTITLE_FIELDS.indexOf(c.name) >= 0) || {}).name;
            const visible = columns.filter((c) => c.name !== subtitleField);

            visible.forEach((f, index) => {
                table.addColumn(new Column({
                    header: new Text({ text: this.formatter.fieldLabel(bundle, f.name, this._set) }),
                    minScreenWidth: index < 2 ? "" : (index < 4 ? "Tablet" : "Desktop"),
                    demandPopin: index >= 2,
                    hAlign: (f.type === "integer" || f.type === "number") ? "End" : "Begin"
                }));
            });

            const cells = visible.map((f) => this._cellFor(f, f.name === titleField ? subtitleField : null));
            table.bindItems({
                path: "list>/resources",
                template: new ColumnListItem({
                    type: "Navigation",
                    press: this.onItemPress.bind(this),
                    highlight: this._meta.fields.some((f) => f.name === "status")
                        ? { path: "list>status", formatter: (s) => this.formatter.statusState(s, this._meta.statusEnum) }
                        : "None",
                    cells: cells
                }),
                templateShareable: false
            });
        },

        _cellFor: function (f, subtitleField) {
            const bundle = this.getBundle();
            const path = "list>" + f.name;
            if (subtitleField) {
                return new ObjectIdentifier({ title: "{" + path + "}", text: "{list>" + subtitleField + "}" });
            }
            if (f.type === "enum") {
                return new ObjectStatus({
                    text: { path: path, formatter: (v) => this.formatter.enumText(bundle, f.enum, v) },
                    state: { path: path, formatter: (v) => this.formatter.statusState(v, f.enum) },
                    icon: f.name === "status" || f.name === "severity" ? { path: path, formatter: (v) => this.formatter.statusIcon(v, f.enum) } : ""
                });
            }
            if (f.name === "riskScore") {
                return new ObjectNumber({ number: { path: path, formatter: this.formatter.number }, unit: "%",
                    state: { path: path, formatter: this.formatter.riskState } });
            }
            return new Text({
                text: { path: path, formatter: (v) => (v === undefined || v === null || v === "") ? "" : this.formatter.display(bundle, f, v) },
                wrapping: false
            });
        },

        _load: async function () {
            const list = this.getModel("list");
            const d = list.getData();
            const table = this.byId("table");
            table.setBusy(true);
            try {
                const params = {
                    search: d.search,
                    status: d.status,
                    orderby: d.orderBy + (d.descending ? " desc" : " asc"),
                    $top: 1000
                };
                (d.filters || []).forEach((x) => { params[x.field] = x.value; });
                const result = await this.api.get("siem/" + this._set, params);
                list.setProperty("/resources", result.resources);
                list.setProperty("/countText", this.text("list.count", [this.setTitle(this._set), result.total]));
                list.setProperty("/noDataText", d.search || d.status || (d.filters || []).length ? this.text("list.noMatch") : this.text("list.noData"));
            } catch (e) {
                list.setProperty("/resources", []);
                this.showError(e);
            } finally {
                table.setBusy(false);
            }
        },

        onSearch: function () {
            this._load();
        },

        onLiveSearch: function () {
            clearTimeout(this._searchTimer);
            this._searchTimer = setTimeout(() => this._load(), 350);
        },

        /** "Severity: Critical" of a deep-link field filter. */
        _filterText: function (name, value) {
            const bundle = this.getBundle();
            const field = this._meta.fields.find((f) => f.name === name) || { name: name, type: "string" };
            const shown = field.type === "boolean" ? this.text(value === "true" ? "common.yes" : "common.no")
                : this.formatter.display(bundle, field, value);
            return this.formatter.fieldLabel(bundle, name, this._set) + ": " + shown;
        },

        onRemoveFilter: function (event) {
            const removed = (event.getParameter("tokens") || []).map((t) => t.getKey());
            const list = this.getModel("list");
            list.setProperty("/filters", list.getProperty("/filters").filter((x) => removed.indexOf(x.field) < 0));
            this._load();
        },

        onReset: function () {
            const list = this.getModel("list");
            list.setProperty("/filters", []);
            list.setProperty("/search", "");
            list.setProperty("/status", "");
            list.setProperty("/orderBy", "createdAt");
            list.setProperty("/descending", true);
            this._load();
        },

        onItemPress: function (event) {
            const item = event.getSource().getBindingContext("list").getObject();
            this.getRouter().navTo("detail", { set: this._set, id: encodeURIComponent(item.id) });
        },

        onCreate: function () {
            this.getRouter().navTo("detail", { set: this._set, id: "new" });
        },

        /** CSV export of the current result (opens in spreadsheet tools). */
        onExport: function () {
            const bundle = this.getBundle();
            const fields = this._meta.fields.filter((f) => !f.system || f.name === "id");
            const rows = this.getModel("list").getProperty("/resources");
            const escape = (v) => {
                const s = v === undefined || v === null ? "" : String(v);
                return /[",;\n]/.test(s) ? "\"" + s.replace(/"/g, "\"\"") + "\"" : s;
            };
            const lines = [fields.map((f) => escape(this.formatter.fieldLabel(bundle, f.name, this._set))).join(";")]
                .concat(rows.map((r) => fields.map((f) => escape(r[f.name])).join(";")));
            const blob = new Blob(["﻿" + lines.join("\n")], { type: "text/csv;charset=utf-8" });
            const a = document.createElement("a");
            a.href = URL.createObjectURL(blob);
            a.download = this._set + ".csv";
            a.click();
            setTimeout(() => URL.revokeObjectURL(a.href), 1000);
        }
    });
});
