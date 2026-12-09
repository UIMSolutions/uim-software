sap.ui.define([
    "uim/eam/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment"
], function (BaseController, JSONModel, Fragment) {
    "use strict";

    /**
     * Platform administration (Platform scope, provider tenant only): onboarding of tenants with their first
     * administrator, suspension / reactivation and offboarding (removes all data of a suspended tenant).
     * Subscriptions from the SAP BTP SaaS registry appear here with source "subscription".
     */
    return BaseController.extend("uim.eam.controller.Tenants", {
        helpTopic: "tenants",

        onInit: function () {
            this.setModel(new JSONModel({ tenants: [] }), "platform");
            this.getRouter().getRoute("tenants").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (!this.session.can("platform")) {
                this.getRouter().getTargets().display("notFound");
                return;
            }
            this._load();
        },

        _load: async function () {
            const page = this.byId("tenantsPage");
            page.setBusy(true);
            try {
                const result = await this.api.get("platform/tenants");
                this.getModel("platform").setProperty("/tenants", result.resources);
            } catch (e) {
                this.showError(e);
            } finally {
                page.setBusy(false);
            }
        },

        statusText: function (status) {
            return this.text("tenants.status." + status);
        },

        sourceText: function (source) {
            return source ? this.text("tenants.source." + source) : "";
        },

        onCreate: function () {
            this._openDialog({ isNew: true, id: "", name: "", subdomain: "", contactEmail: "", adminUsername: "admin",
                adminPassword: "", adminEmail: "", status: "active", error: "" });
        },

        onEdit: function (event) {
            const t = event.getSource().getBindingContext("platform").getObject();
            this._openDialog(Object.assign({}, t, { isNew: false, error: "" }));
        },

        _openDialog: async function (data) {
            if (!this._dialog) {
                this._dialog = await Fragment.load({ id: this.getView().getId(), name: "uim.eam.view.fragments.TenantDialog", controller: this });
                this.getView().addDependent(this._dialog);
            }
            this.setModel(new JSONModel(data), "tenant");
            this._dialog.open();
        },

        onSaveTenant: async function () {
            const t = this.getModel("tenant").getData();
            const payload = { name: t.name, subdomain: t.subdomain, contactEmail: t.contactEmail };
            try {
                if (t.isNew) {
                    Object.assign(payload, { id: (t.id || "").trim().toLowerCase(), adminUsername: t.adminUsername,
                        adminPassword: t.adminPassword, adminEmail: t.adminEmail });
                    await this.api.post("platform/tenants", payload);
                    this.toast("tenants.created", [payload.id]);
                } else {
                    await this.api.put("platform/tenants/" + encodeURIComponent(t.id), payload);
                    this.toast("tenants.saved", [t.id]);
                }
                this._dialog.close();
                this._load();
            } catch (e) {
                this.getModel("tenant").setProperty("/error", [e.message].concat((e.details || []).map((d) => d.message)).join(" "));
            }
        },

        onCloseTenant: function () {
            this._dialog.close();
        },

        onSuspend: async function (event) {
            const t = event.getSource().getBindingContext("platform").getObject();
            if (!(await this.confirm("tenants.confirmSuspend", [t.name || t.id]))) {
                return;
            }
            await this._setStatus(t, "suspended");
        },

        onActivate: async function (event) {
            await this._setStatus(event.getSource().getBindingContext("platform").getObject(), "active");
        },

        _setStatus: async function (t, status) {
            try {
                await this.api.patch("platform/tenants/" + encodeURIComponent(t.id), { status: status });
                this.toast(status === "active" ? "tenants.activated" : "tenants.suspended", [t.name || t.id]);
                this._load();
            } catch (e) {
                this.showError(e);
            }
        },

        onDelete: async function (event) {
            const t = event.getSource().getBindingContext("platform").getObject();
            if (!(await this.confirm("tenants.confirmDelete", [t.name || t.id]))) {
                return;
            }
            try {
                await this.api.del("platform/tenants/" + encodeURIComponent(t.id));
                this.toast("tenants.deleted", [t.name || t.id]);
                this._load();
            } catch (e) {
                this.showError(e);
            }
        }
    });
});
