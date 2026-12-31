sap.ui.define([
    "sap/ui/core/UIComponent",
    "sap/ui/model/json/JSONModel",
    "uim/eam/model/models",
    "uim/eam/model/api",
    "uim/eam/model/languages",
    "uim/eam/model/session"
], function (UIComponent, JSONModel, models, api, languages, session) {
    "use strict";

    // Hashes reachable without a session (sign-in and help).
    const isPublicHash = (hash) => hash === "login" || hash === "help" || hash.indexOf("help/") === 0;

    return UIComponent.extend("uim.eam.Component", {
        metadata: {
            manifest: "json",
            interfaces: ["sap.ui.core.IAsyncContentCreation"]
        },

        init: function () {
            UIComponent.prototype.init.apply(this, arguments);

            this.setModel(models.createDeviceModel(), "device");
            this.setModel(session.model, "session");
            this.setModel(languages.createModel(), "languages");
            this.setModel(new JSONModel({ entitySets: [], bySet: {} }), "meta");
            this.setModel(new JSONModel({ tiles: [], alerts: {}, alertCount: 0, orders: [], plans: [], performance: {} }), "overview");
            this.setModel(new JSONModel({ total: 0, items: [] }), "notifications");

            api.onUnauthorized(this._onUnauthorized.bind(this));
            this._ready = this._bootstrap();

            // Route guard: every hash change passes parse() before a route matches.
            const router = this.getRouter();
            const parse = router.parse.bind(router);
            router.parse = (hash) => {
                if (!session.isAuthenticated() && !isPublicHash(hash || "")) {
                    this._returnHash = hash;
                    router.navTo("login", {}, true);
                    return;
                }
                parse(hash);
            };
            this._ready.finally(() => router.initialize());
        },

        /** Resolves when configuration, session and metadata are loaded. */
        whenReady: function () {
            return this._ready;
        },

        getContentDensityClass: function () {
            return sap.ui.require("sap/ui/Device").support.touch ? "sapUiSizeCozy" : "sapUiSizeCompact";
        },

        _bootstrap: async function () {
            const [config, metadata] = await Promise.all([
                api.get("auth/config").catch(() => ({ mode: "local", localLogin: true })),
                api.get("eam/$metadata").catch(() => ({ entitySets: [] }))
            ]);
            session.model.setProperty("/authMode", config.mode);
            session.model.setProperty("/localLogin", config.localLogin);
            session.model.setProperty("/storage", config.storage || "");
            session.model.setProperty("/multiTenant", !!config.multiTenant);
            session.model.setProperty("/providerTenant", config.providerTenant || "");

            const bySet = {};
            metadata.entitySets.forEach((s) => { bySet[s.entitySet] = s; });
            this.getModel("meta").setData({ entitySets: metadata.entitySets, bySet: bySet });

            await session.restore(config.localLogin);
        },

        /** Initial values for the next "new" object page of a set (e.g. an item for a maintenance plan). */
        setPrefill: function (set, values) {
            this._prefill = { set: set, values: values };
        },

        /** Returns and forgets the prefill of a set ({} if there is none). */
        takePrefill: function (set) {
            const prefill = this._prefill && this._prefill.set === set ? this._prefill.values : {};
            this._prefill = null;
            return prefill;
        },

        /** Hash requested before sign-in (deep link), consumed once after login. */
        takeReturnHash: function () {
            const hash = this._returnHash;
            this._returnHash = null;
            return hash && hash !== "login" ? hash : null;
        },

        _onUnauthorized: function () {
            const wasAuthenticated = session.isAuthenticated();
            session.clear();
            if (session.model.getProperty("/localLogin") === false) {
                // XSUAA via approuter: the approuter re-authenticates on reload.
                window.location.reload();
                return;
            }
            if (wasAuthenticated) {
                session.model.setProperty("/notice", "sessionExpired");
            }
            this.getRouter().navTo("login", {}, true);
        }
    });
});
