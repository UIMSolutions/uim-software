sap.ui.define([
    "sap/ui/core/UIComponent",
    "sap/ui/model/json/JSONModel",
    "uim/defense/model/models",
    "uim/defense/model/api",
    "uim/defense/model/session",
    "uim/defense/model/languages"
], function (UIComponent, JSONModel, models, api, session, languages) {
    "use strict";

    // Hashes reachable without a session (sign-in and help).
    const isPublicHash = (hash) => hash === "login" || hash === "help" || hash.indexOf("help/") === 0;

    return UIComponent.extend("uim.defense.Component", {
        metadata: {
            manifest: "json",
            interfaces: ["sap.ui.core.IAsyncContentCreation"]
        },

        init: function () {
            UIComponent.prototype.init.apply(this, arguments);

            this.setModel(models.createDeviceModel(), "device");
            this.setModel(session.model, "session");
            this.setModel(new JSONModel(languages.list), "languages");
            document.documentElement.lang = languages.current();
            this.setModel(new JSONModel({ entitySets: [], bySet: {} }), "meta");
            this.setModel(new JSONModel({ tiles: [], alerts: {}, alertCount: 0 }), "overview");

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
                if (session.mustChangePassword() && !isPublicHash(hash || "")) {
                    router.navTo("login", {}, true);   // the App controller asks for the new password there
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
                api.get("defense/$metadata").catch(() => ({ entitySets: [] }))
            ]);
            session.model.setProperty("/authMode", config.mode);
            session.model.setProperty("/localLogin", config.localLogin);
            session.model.setProperty("/storage", config.storage || "");

            const bySet = {};
            metadata.entitySets.forEach((s) => { bySet[s.entitySet] = s; });
            this.getModel("meta").setData({ entitySets: metadata.entitySets, bySet: bySet });

            await session.restore(config.localLogin);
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
