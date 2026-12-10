sap.ui.define([
    "uim/siem/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment"
], function (BaseController, JSONModel, Fragment) {
    "use strict";

    /**
     * Tenant administration (scope TenantAdmin in the provider tenant): onboard a tenant with its first
     * administrator, change limits and retention, suspend / resume it and offboard it (deletes all its data).
     */
    return BaseController.extend("uim.siem.controller.Tenants", {
        helpTopic: "tenants",

        onInit: function () {
            this.setModel(new JSONModel({ all: [], items: [], filter: "" }), "tenants");
            this.getRouter().getRoute("tenants").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (!this.session.can("tenantAdmin")) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            this.onRefresh();
        },

        onRefresh: async function () {
            const page = this.byId("tenantsPage");
            page.setBusy(true);
            try {
                const result = await this.api.get("platform/tenants");
                this.getModel("tenants").setProperty("/all", result.resources);
                this.onFilter();
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        onFilter: function () {
            const model = this.getModel("tenants");
            const q = (model.getProperty("/filter") || "").trim().toLowerCase();
            model.setProperty("/items", model.getProperty("/all").filter((t) => !q
                || [t.id, t.name, t.contactEmail, t.description].some((v) => (v || "").toLowerCase().indexOf(q) >= 0)));
        },

        formatCount: function (pattern, items) {
            return (pattern || "").replace("{0}", (items || []).length);
        },

        statusText: function (status) {
            return status ? this.text("tenants.status." + status) : "";
        },

        onCreate: function () {
            this._open({
                isNew: true, id: "", name: "", description: "", contactEmail: "", maxUsers: 0, retentionDays: 90,
                adminUsername: "admin", adminDisplayName: "", adminEmail: "", adminPassword: ""
            });
        },

        onEdit: function (event) {
            const t = event.getSource().getBindingContext("tenants").getObject();
            this._open(Object.assign({}, t, { isNew: false }));
        },

        _open: async function (data) {
            if (!this._dialog) {
                this._dialog = await Fragment.load({ id: this.getView().getId(), name: "uim.siem.view.fragments.TenantDialog", controller: this });
                this.getView().addDependent(this._dialog);
            }
            this.setModel(new JSONModel(Object.assign({ error: "" }, data)), "tenant");
            this._dialog.open();
        },

        onSave: async function () {
            const model = this.getModel("tenant");
            const t = model.getData();
            const payload = {
                name: (t.name || "").trim(),
                description: (t.description || "").trim(),
                contactEmail: (t.contactEmail || "").trim(),
                maxUsers: Number(t.maxUsers) || 0,
                retentionDays: Number(t.retentionDays) || 90
            };
            try {
                if (t.isNew) {
                    Object.assign(payload, {
                        id: (t.id || "").trim().toLowerCase(),
                        adminUsername: (t.adminUsername || "").trim(),
                        adminDisplayName: (t.adminDisplayName || "").trim(),
                        adminEmail: (t.adminEmail || "").trim(),
                        adminPassword: t.adminPassword
                    });
                    await this.api.post("platform/tenants", payload);
                    this.toast("tenants.created", [payload.id]);
                } else {
                    await this.api.put("platform/tenants/" + encodeURIComponent(t.id), payload);
                    this.toast("tenants.saved", [t.id]);
                }
                this._dialog.close();
                this.onRefresh();
            } catch (e) {
                model.setProperty("/error", this.errorText(e));
            }
        },

        onClose: function () {
            this._dialog.close();
        },

        _setStatus: async function (tenant, status, confirmKey, toastKey) {
            if (confirmKey && !(await this.confirm(confirmKey, [tenant.name || tenant.id]))) {
                return;
            }
            try {
                await this.api.put("platform/tenants/" + encodeURIComponent(tenant.id), { status: status });
                this.toast(toastKey, [tenant.id]);
                this.onRefresh();
            } catch (e) {
                this.showError(e);
            }
        },

        onSuspend: function (event) {
            const t = event.getSource().getBindingContext("tenants").getObject();
            this._setStatus(t, "suspended", "tenants.confirmSuspend", "tenants.suspended");
        },

        onResume: function (event) {
            const t = event.getSource().getBindingContext("tenants").getObject();
            this._setStatus(t, "active", null, "tenants.resumed");
        },

        /** Offboarding: only suspended tenants; all their data is deleted. */
        onDelete: async function (event) {
            const t = event.getSource().getBindingContext("tenants").getObject();
            if (!(await this.confirm("tenants.confirmOffboard", [t.name || t.id, t.documentCount, t.userCount]))) {
                return;
            }
            try {
                await this.api.del("platform/tenants/" + encodeURIComponent(t.id));
                this.toast("tenants.offboarded", [t.id]);
                this.onRefresh();
            } catch (e) {
                this.showError(e);
            }
        }
    });
});
