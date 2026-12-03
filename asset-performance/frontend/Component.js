sap.ui.define([
    "sap/ui/core/UIComponent",
    "sap/m/MessageBox",
    "uim/apm/model/models",
    "uim/apm/model/api"
], function (UIComponent, MessageBox, models, Api) {
    "use strict";

    var PUBLIC_ROUTES = ["login", "help"];

    return UIComponent.extend("uim.apm.Component", {
        metadata: {
            manifest: "json",
            interfaces: ["sap.ui.core.IAsyncContentCreation"]
        },

        init: function () {
            UIComponent.prototype.init.apply(this, arguments);
            this.setModel(models.createDeviceModel(), "device");
            this.setModel(models.createSessionModel(), "session");
            this.setModel(models.createUiModel(), "ui");

            Api.onUnauthorized(this._onSessionLost.bind(this));
            var router = this.getRouter();
            router.attachBeforeRouteMatched(this._guard, this);

            this._ready = Promise.resolve(this.getModel("i18n").getResourceBundle())
                .then(function (bundle) { this._bundle = bundle; }.bind(this))
                .then(this._prepareMock.bind(this))
                .then(this._loadAuthConfig.bind(this))
                .then(this.restoreSession.bind(this))
                .catch(function () { /* stays logged out */ })
                .then(function () { router.initialize(); });
        },

        /** The loaded i18n bundle (the async ResourceModel only hands out a Promise). */
        getBundle: function () {
            return this._bundle;
        },

        /** Resolves once the session state is known. */
        whenReady: function () {
            return this._ready;
        },

        /** Re-validates the stored token (or the approuter session) via /auth/me. */
        restoreSession: function () {
            var cfg = this.getModel("session").getProperty("/authConfig");
            if (!Api.token() && !cfg.xsuaaLogin) {
                return Promise.resolve(false);
            }
            return Api.get("/api/v1/auth/me").then(function (me) {
                this.setUser(me);
                Api.resumeRefresh();
                return true;
            }.bind(this));
        },

        setUser: function (me) {
            var session = this.getModel("session");
            me.initials = (me.displayName || me.username || "?").split(/[\s._-]+/).map(function (p) {
                return p.charAt(0);
            }).join("").substring(0, 2).toUpperCase();
            session.setProperty("/user", me);
            session.setProperty("/permissions", me.permissions || { read: false, write: false, admin: false });
            session.setProperty("/authenticated", true);
        },

        clearUser: function () {
            var session = this.getModel("session");
            session.setProperty("/authenticated", false);
            session.setProperty("/user", { displayName: "", username: "", tenant: "", roles: [], initials: "" });
            session.setProperty("/permissions", { read: false, write: false, admin: false });
        },

        /** Hash to return to after logon. */
        takeReturnHash: function () {
            var h = this._returnHash || "";
            this._returnHash = null;
            return h;
        },

        _guard: function (event) {
            var name = event.getParameter("name");
            if (PUBLIC_ROUTES.indexOf(name) >= 0 || this.getModel("session").getProperty("/authenticated")) {
                return;
            }
            this._returnHash = window.location.hash.replace(/^#\/?/, "");
            // Defer so that the current navigation finishes before redirecting.
            setTimeout(function () { this.getRouter().navTo("login", {}, true); }.bind(this), 0);
        },

        _onSessionLost: function (err) {
            if (!this.getModel("session").getProperty("/authenticated")) {
                return;
            }
            Api.clearToken();
            this.clearUser();
            var bundle = this.getBundle();
            MessageBox.warning(err.message || bundle.getText("sessionExpired"), {
                title: bundle.getText("sessionExpiredTitle"),
                onClose: function () { this.getRouter().navTo("login", {}, true); }.bind(this)
            });
        },

        _loadAuthConfig: function () {
            return Api.get("/api/v1/auth/config").then(function (cfg) {
                this.getModel("session").setProperty("/authConfig", cfg);
            }.bind(this)).catch(function () { /* defaults */ });
        },

        _prepareMock: function () {
            if (new URLSearchParams(window.location.search).get("mock") !== "true") {
                return Promise.resolve();
            }
            return new Promise(function (resolve) {
                sap.ui.require(["uim/apm/localService/mockServer"], function (server) {
                    server.init().then(function () { Api.useMock(server); resolve(); });
                });
            });
        }
    });
});
