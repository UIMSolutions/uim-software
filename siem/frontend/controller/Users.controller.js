sap.ui.define([
    "uim/siem/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment"
], function (BaseController, JSONModel, Fragment) {
    "use strict";

    /** Identity and access management of the signed-in tenant: users, roles (built-in and custom), audit log. */
    return BaseController.extend("uim.siem.controller.Users", {
        helpTopic: "iam",

        onInit: function () {
            this.setModel(new JSONModel({ users: [], roles: [], scopes: [], audit: [] }), "iam");
            this.getRouter().getRoute("users").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function (event) {
            if (!this.session.can("admin")) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            const tab = event.getParameter("arguments").tab || "users";
            this.byId("iamTabs").setSelectedKey(["users", "roles", "audit"].indexOf(tab) >= 0 ? tab : "users");
            this.helpTopic = tab === "roles" ? "roles" : "iam";
            this._load();
        },

        _load: async function () {
            const page = this.byId("usersPage");
            page.setBusy(true);
            try {
                const [users, roles, scopes] = await Promise.all([this.api.get("iam/users"), this.api.get("iam/roles"), this.api.get("iam/scopes")]);
                const model = this.getModel("iam");
                model.setProperty("/users", users.resources);
                model.setProperty("/roles", roles.resources);
                model.setProperty("/scopes", scopes.resources);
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
            const key = event.getParameter("key");
            this.getRouter().navTo("users", key === "users" ? {} : { tab: key }, true);
        },

        formatSubtitle: function (text, tenant) {
            return tenant && this.getModel("session").getProperty("/multiTenant") ? text + " · " + tenant : text;
        },

        // --- formatters ----------------------------------------------------------------------------
        /** Localized name of a built-in role, the name itself for custom roles. */
        roleTitle: function (name) {
            const key = "roleName." + name;
            return this.getBundle().hasText(key) ? this.text(key) : name;
        },

        roleNames: function (roles) {
            return (roles || []).map((r) => this.roleTitle(r)).join(", ");
        },

        roleDescription: function (name, description) {
            if (description) {
                return description;
            }
            const key = "role." + name;
            return this.getBundle().hasText(key) ? this.text(key) : "";
        },

        scopeText: function (scope) {
            const key = "scope." + scope;
            return this.getBundle().hasText(key) ? this.text(key) : scope;
        },

        scopeList: function (scopes) {
            return (scopes || []).map((s) => this.scopeText(s)).join(", ");
        },

        // --- users ---------------------------------------------------------------------------------
        onCreate: function () {
            this._openDialog({ isNew: true, username: "", displayName: "", email: "", language: "en", roles: ["Viewer"], active: true, password: "", error: "" });
        },

        onEdit: function (event) {
            const u = event.getSource().getBindingContext("iam").getObject();
            this._openDialog(Object.assign({}, u, { isNew: false, password: "", error: "", roles: u.roles.slice() }));
        },

        _openDialog: async function (data) {
            if (!this._dialog) {
                this._dialog = await Fragment.load({ id: this.getView().getId(), name: "uim.siem.view.fragments.UserDialog", controller: this });
                this.getView().addDependent(this._dialog);
            }
            this.setModel(new JSONModel(data), "user");
            this._dialog.open();
        },

        onSaveUser: async function () {
            const u = this.getModel("user").getData();
            const payload = { displayName: u.displayName, email: u.email, language: u.language, roles: u.roles, active: u.active };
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
                this.getModel("user").setProperty("/error", this.errorText(e));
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
        },

        // --- roles (GET / POST / PUT / DELETE /api/v1/iam/roles) -----------------------------------
        onCreateRole: function () {
            this._openRoleDialog({ isNew: true, id: "", name: "", description: "", scopes: ["Display"] });
        },

        onEditRole: function (event) {
            const r = event.getSource().getBindingContext("iam").getObject();
            if (r.builtIn) {
                return;
            }
            this._openRoleDialog(Object.assign({}, r, { isNew: false }));
        },

        _openRoleDialog: async function (role) {
            if (!this._roleDialog) {
                this._roleDialog = await Fragment.load({ id: this.getView().getId(), name: "uim.siem.view.fragments.RoleDialog", controller: this });
                this.getView().addDependent(this._roleDialog);
            }
            // Only scopes a tenant may grant are offered; Display is always part of a role.
            const options = this.getModel("iam").getProperty("/scopes").filter((s) => s.grantable).map((s) => ({
                name: s.name,
                text: this.scopeText(s.name) + " – " + this.text("scopeHint." + s.name),
                selected: s.name === "Display" || (role.scopes || []).indexOf(s.name) >= 0
            }));
            this.setModel(new JSONModel(Object.assign({}, role, { scopeOptions: options, error: "" })), "role");
            this._roleDialog.open();
        },

        onSaveRole: async function () {
            const model = this.getModel("role");
            const r = model.getData();
            const payload = {
                description: (r.description || "").trim(),
                scopes: r.scopeOptions.filter((o) => o.selected).map((o) => o.name)
            };
            try {
                if (r.isNew) {
                    payload.name = (r.name || "").trim();
                    await this.api.post("iam/roles", payload);
                    this.toast("iam.roleCreated", [payload.name]);
                } else {
                    await this.api.put("iam/roles/" + encodeURIComponent(r.id), payload);
                    this.toast("iam.roleSaved", [r.name]);
                }
                this._roleDialog.close();
                this._load();
            } catch (e) {
                model.setProperty("/error", this.errorText(e));
            }
        },

        onCloseRole: function () {
            this._roleDialog.close();
        },

        onDeleteRole: async function (event) {
            const r = event.getSource().getBindingContext("iam").getObject();
            if (!(await this.confirm("iam.confirmDeleteRole", [r.name]))) {
                return;
            }
            try {
                await this.api.del("iam/roles/" + encodeURIComponent(r.id));
                this.toast("iam.roleDeleted", [r.name]);
                this._load();
            } catch (e) {
                this.showError(e);
            }
        }
    });
});
