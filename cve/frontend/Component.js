sap.ui.define([
    "sap/ui/core/UIComponent",
    "uim/cve/model/api",
    "uim/cve/model/session",
    "uim/cve/model/texts"
], function (UIComponent, api, session, texts) {
    "use strict";

    return UIComponent.extend("uim.cve.Component", {
        metadata: {
            manifest: "json",
            interfaces: ["sap.ui.core.IAsyncContentCreation"]
        },

        init: function () {
            UIComponent.prototype.init.apply(this, arguments);
            this.setModel(session.model, "session");

            const router = this.getRouter();
            // Without a usable session every address leads to the sign-in; it is opened again afterwards.
            const parse = router.parse.bind(router);
            router.parse = (hash) => {
                if (session.isReady() === (hash === "login")) {
                    if (hash !== "login") {
                        this._returnHash = hash;
                    }
                    router.navTo(session.isReady() ? "overview" : "login", {}, true);
                    return;
                }
                parse(hash);
            };
            api.onSessionLost(() => {
                session.clear(true);
                router.navTo("login", {}, true);
            });
            Promise.all([texts.init(), session.restore()]).finally(() => router.initialize());
        },

        /** Opens the page that was requested before the sign-in. */
        enter: function () {
            const hash = this._returnHash || "";
            this._returnHash = null;
            this.getRouter().getHashChanger().replaceHash(hash);
        }
    });
});
