sap.ui.define([
    "sap/ui/model/json/JSONModel",
    "uim/cve/model/api",
    "uim/cve/model/texts"
], function (JSONModel, api, texts) {
    "use strict";

    const signedOut = () => ({
        ready: false, local: true, expired: false, mustChangePassword: false, minPasswordLength: 12,
        user: {}, canEdit: false, canApprove: false, canAdmin: false, canManageUsers: false
    });
    const model = new JSONModel(signedOut());

    /** Reads the own profile. The backend checks every permission again; the flags only hide buttons. */
    async function load() {
        const user = await api.get("auth/me");
        const can = (scope) => user.scopes.includes(scope);
        Object.entries({
            user: user, expired: false, mustChangePassword: user.mustChangePassword, ready: !user.mustChangePassword,
            canEdit: can("Edit"), canApprove: can("Approve"), canAdmin: can("Admin"),
            canManageUsers: can("Admin") && model.getProperty("/local")
        }).forEach(([key, value]) => model.setProperty("/" + key, value));
        if (user.language && user.language !== texts.current()) {
            await texts.setLanguage(user.language);
        }
    }

    function clear(expired) {
        api.forget();
        const local = model.getProperty("/local");
        const minPasswordLength = model.getProperty("/minPasswordLength");
        model.setData(Object.assign(signedOut(),
            { local: local, minPasswordLength: minPasswordLength, expired: !!expired }));
    }

    return {
        model: model,
        load: load,
        clear: clear,
        isReady: () => model.getProperty("/ready"),

        /** Continues the session of the cookie, e.g. after a reload. */
        restore: async function () {
            try {
                const config = await api.config();
                model.setProperty("/local", config.mode === "local");
                model.setProperty("/minPasswordLength", config.minPasswordLength);
                if (config.mode === "local") {
                    await api.refresh();
                }
                await load();
            } catch (e) {
                clear(false);
            }
        }
    };
});
