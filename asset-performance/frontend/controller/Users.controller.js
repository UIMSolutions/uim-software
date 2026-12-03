sap.ui.define([
    "uim/apm/controller/BaseController",
    "sap/ui/model/json/JSONModel",
    "sap/ui/core/Fragment",
    "sap/m/MessageBox",
    "sap/m/Dialog",
    "sap/m/Input",
    "sap/m/Button",
    "sap/m/Label",
    "sap/m/VBox"
], function (BaseController, JSONModel, Fragment, MessageBox, Dialog, Input, Button, Label, VBox) {
    "use strict";

    var BASE = "/api/v1/iam/users";

    return BaseController.extend("uim.apm.controller.Users", {
        onInit: function () {
            this.setModel(new JSONModel({ users: [], all: [], busy: false }), "view");
            this.setModel(new JSONModel({}), "dialog");
            this.getRouter().getRoute("users").attachPatternMatched(this._onMatched, this);
        },

        _onMatched: function () {
            if (!this.isAuthenticated()) { return; }
            if (!this.can("admin")) {
                this.getRouter().navTo("overview", {}, true);
                return;
            }
            this._load();
            this.api.get("/api/v1/iam/roles").then(function (r) {
                this.getModel("dialog").setProperty("/roles", r.resources);
            }.bind(this)).catch(function () { /* optional */ });
        },

        _load: function () {
            var view = this.getModel("view");
            view.setProperty("/busy", true);
            this.api.get(BASE).then(function (r) {
                view.setProperty("/all", r.resources);
                view.setProperty("/users", r.resources);
            }).catch(this.showError.bind(this)).finally(function () { view.setProperty("/busy", false); });
        },

        rolesText: function (roles) {
            return (roles || []).map(function (r) { return this.formatter.roleText(this.getBundle(), r); }, this).join(", ");
        },

        onRefresh: function () {
            this._load();
        },

        onFilter: function (event) {
            var q = (event.getParameter("newValue") || "").toLowerCase();
            var view = this.getModel("view");
            view.setProperty("/users", view.getProperty("/all").filter(function (u) {
                return !q || (u.username + " " + u.displayName + " " + u.email).toLowerCase().indexOf(q) >= 0;
            }));
        },

        onCreate: function () {
            this._openDialog(true, { username: "", displayName: "", email: "", language: "en", roles: ["APM.Display"], active: true });
        },

        onEdit: function (event) {
            var user = event.getSource().getBindingContext("view").getObject();
            this._openDialog(false, JSON.parse(JSON.stringify(user)));
        },

        _openDialog: function (isNew, user) {
            var dialog = this.getModel("dialog");
            dialog.setProperty("/isNew", isNew);
            dialog.setProperty("/user", user);
            dialog.setProperty("/password", "");
            dialog.setProperty("/states", {});
            dialog.setProperty("/stateTexts", {});
            if (!this._dialog) {
                this._dialog = Fragment.load({ id: this.getView().getId(), name: "uim.apm.view.fragment.UserDialog", controller: this })
                    .then(function (d) { this.getView().addDependent(d); return d; }.bind(this));
            }
            this._dialog.then(function (d) { d.open(); });
        },

        onDialogSave: function () {
            var dialog = this.getModel("dialog");
            var user = dialog.getProperty("/user");
            var isNew = dialog.getProperty("/isNew");
            var body = Object.assign({}, user);
            if (isNew) { body.password = dialog.getProperty("/password"); }
            var call = isNew ? this.api.post(BASE, body) : this.api.put(BASE + "/" + encodeURIComponent(user.id), body);
            call.then(function () {
                this.toast(isNew ? "users.created" : "users.saved", [user.username]);
                this._dialog.then(function (d) { d.close(); });
                this._load();
            }.bind(this)).catch(function (err) {
                var states = {}, texts = {};
                (err.details || []).forEach(function (d) {
                    if (d.target) {
                        states[d.target] = "Error";
                        texts[d.target] = this.getBundle().hasText("validation." + d.code) ? this.text("validation." + d.code) : d.code;
                    }
                }, this);
                dialog.setProperty("/states", states);
                dialog.setProperty("/stateTexts", texts);
                this.showError(err);
            }.bind(this));
        },

        onDialogCancel: function () {
            this._dialog.then(function (d) { d.close(); });
        },

        onDialogClosed: function () {
            this.getModel("dialog").setProperty("/password", "");
        },

        onResetPassword: function (event) {
            var user = event.getSource().getBindingContext("view").getObject();
            var input = new Input({ type: "Password", placeholder: this.text("users.passwordPolicy"), width: "100%" });
            var dialog = new Dialog({
                title: this.text("users.resetPasswordFor", [user.username]),
                contentWidth: "24rem",
                content: new VBox({ items: [new Label({ text: this.text("field.newPassword"), labelFor: input, required: true }), input] })
                    .addStyleClass("sapUiSmallMargin"),
                beginButton: new Button({
                    text: this.text("save"), type: "Emphasized",
                    press: function () {
                        this.api.post(BASE + "/" + encodeURIComponent(user.id) + "/password", { password: input.getValue() }).then(function () {
                            this.toast("users.passwordReset", [user.username]);
                            dialog.close();
                        }.bind(this)).catch(this.showError.bind(this));
                    }.bind(this)
                }),
                endButton: new Button({ text: this.text("cancel"), press: function () { dialog.close(); } }),
                afterClose: function () { dialog.destroy(); }
            });
            this.getView().addDependent(dialog);
            dialog.open();
        },

        onDelete: function (event) {
            var user = event.getSource().getBindingContext("view").getObject();
            MessageBox.warning(this.text("users.deleteConfirm", [user.username]), {
                actions: [MessageBox.Action.DELETE, MessageBox.Action.CANCEL],
                emphasizedAction: MessageBox.Action.DELETE,
                onClose: function (action) {
                    if (action !== MessageBox.Action.DELETE) { return; }
                    this.api.del(BASE + "/" + encodeURIComponent(user.id)).then(function () {
                        this.toast("users.deleted", [user.username]);
                        this._load();
                    }.bind(this)).catch(this.showError.bind(this));
                }.bind(this)
            });
        }
    });
});
