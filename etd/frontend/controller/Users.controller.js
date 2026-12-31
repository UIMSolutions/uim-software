sap.ui.define([
    "uim/etd/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment",
    "sap/ui/model/Filter",
    "sap/ui/model/FilterOperator"
], function (BaseController, JSONModel, Fragment, Filter, FilterOperator) {
    "use strict";

    return BaseController.extend("uim.etd.controller.Users", {
        helpTopic: "iam",

        onInit: function () {
            this.setModel(new JSONModel({ users: [], roles: [], audit: [] }), "iam");
            this.getRouter().getRoute("users").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (!this.session.can("admin")) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            this._load();
        },

        _load: async function () {
            const page = this.byId("usersPage");
            page.setBusy(true);
            try {
                const [users, roles] = await Promise.all([this.api.get("iam/users"), this.api.get("iam/roles")]);
                this.getModel("iam").setProperty("/users", users.resources);
                this.getModel("iam").setProperty("/roles", roles.resources);
                if (this.byId("iamTabs").getSelectedKey() === "audit") {
                    await this._loadAudit();
                }
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        _loadAudit: async function () {
            const audit = await this.api.get("iam/audit", { $top: 500 });
            this.getModel("iam").setProperty("/audit", audit.resources);
        },

        onTabSelect: function (event) {
            if (event.getParameter("key") === "audit") {
                this._loadAudit().catch((e) => this.showError(e));
            }
        },

        roleDescription: function (name) {
            return this.text("role." + name);
        },

        scopesText: function (scopes) {
            return this.text("iam.scopes") + ": " + (scopes || []).map((s) => this.text("scope." + s)).join(", ");
        },

        onCreate: function () {
            this._openDialog({ isNew: true, username: "", displayName: "", email: "", language: window.etdLanguages.current, roles: ["Viewer"],
                active: true, mustChangePassword: true, password: "", error: "" });
        },

        onEdit: function (event) {
            const u = event.getSource().getBindingContext("iam").getObject();
            this._openDialog(Object.assign({}, u, { isNew: false, language: u.language || window.etdLanguages.current, password: "", error: "", roles: u.roles.slice() }));
        },

        _openDialog: async function (data) {
            if (!this._dialog) {
                this._dialog = await Fragment.load({ id: this.getView().getId(), name: "uim.etd.view.fragments.UserDialog", controller: this });
                this.getView().addDependent(this._dialog);
            }
            this.setModel(new JSONModel(data), "user");
            this._dialog.open();
        },

        onSaveUser: async function () {
            const u = this.getModel("user").getData();
            const payload = { displayName: u.displayName, email: u.email, language: u.language, roles: u.roles, active: u.active,
                mustChangePassword: !!u.mustChangePassword };
            if (u.password) payload.password = u.password;
            try {
                if (u.isNew) {
                    payload.username = u.username;
                    await this.api.post("iam/users", payload);
                    this.toast("iam.created", [u.username]);
                } else {
                    await this.api.put("iam/users/" + encodeURIComponent(u.id), payload);
                    this.toast("iam.saved", [u.username]);
                }
                this._dialog.close();
                this._load();
            } catch (e) {
                this.getModel("user").setProperty("/error", [e.message].concat((e.details || []).map((d) => d.message)).join(" "));
            }
        },

        /** The user should replace a password that the administrator knows; not needed for the own one. */
        onPasswordTyped: function (event) {
            const u = this.getModel("user").getData();
            if (!u.isNew && u.id !== this.getModel("session").getProperty("/user/id")) {
                this.getModel("user").setProperty("/mustChangePassword", !!event.getParameter("value"));
            }
        },

        onSearch: function (event) {
            const text = event.getParameter("newValue");
            const filters = text ? [new Filter({
                and: false,
                filters: ["username", "displayName", "email"].map((path) => new Filter(path, FilterOperator.Contains, text))
            })] : [];
            this.byId("usersTable").getBinding("items").filter(filters);
        },

        onEndSessions: async function (event) {
            const u = event.getSource().getBindingContext("iam").getObject();
            try {
                await this.api.post("iam/users/" + encodeURIComponent(u.id) + "/revoke-sessions");
                this.toast("iam.signedOutAll", [u.username]);
            } catch (e) {
                this.showError(e);
            }
        },

        onCloseUser: function () {
            this._dialog.close();
        },

        onUnlock: async function (event) {
            const u = event.getSource().getBindingContext("iam").getObject();
            try {
                await this.api.put("iam/users/" + encodeURIComponent(u.id), { unlock: true });
                this.toast("iam.unlocked", [u.username]);
                this._load();
            } catch (e) {
                this.showError(e);
            }
        },

        onDelete: async function (event) {
            const u = event.getSource().getBindingContext("iam").getObject();
            if (!(await this.confirm("iam.confirmDelete", [u.username]))) {
                return;
            }
            try {
                await this.api.del("iam/users/" + encodeURIComponent(u.id));
                this.toast("iam.deleted", [u.username]);
                this._load();
            } catch (e) {
                this.showError(e);
            }
        }
    });
});
