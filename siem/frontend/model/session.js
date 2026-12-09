sap.ui.define([
    "sap/ui/model/json/JSONModel",
    "uim/siem/model/api"
], function (JSONModel, api) {
    "use strict";

    // The token lives in sessionStorage: it survives reloads but not the browser tab.
    const STORAGE_KEY = "siem.session";
    const REFRESH_MARGIN_SECONDS = 120;

    const model = new JSONModel({
        authenticated: false,
        authMode: "local",
        localLogin: true,
        storage: "",
        notice: "",
        user: { displayName: "", username: "", initials: "", roles: [], scopes: [] },
        can: { display: false, edit: false, approve: false, admin: false },
        expiresAt: 0
    });
    let refreshTimer = null;

    function initials(name) {
        return (name || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join("");
    }

    function applyUser(user, expiresAt) {
        const scopes = user.scopes || [];
        model.setProperty("/user", Object.assign({}, user, { initials: initials(user.displayName || user.username) }));
        model.setProperty("/can", {
            display: scopes.indexOf("Display") >= 0,
            edit: scopes.indexOf("Edit") >= 0,
            approve: scopes.indexOf("Approve") >= 0,
            admin: scopes.indexOf("Admin") >= 0
        });
        model.setProperty("/expiresAt", expiresAt || user.expiresAt || 0);
        model.setProperty("/authenticated", true);
        model.setProperty("/notice", "");
    }

    function scheduleRefresh(expiresAt) {
        clearTimeout(refreshTimer);
        if (!expiresAt || model.getProperty("/localLogin") === false) {
            return;
        }
        const delay = (expiresAt - REFRESH_MARGIN_SECONDS) * 1000 - Date.now();
        refreshTimer = setTimeout(() => {
            api.post("auth/refresh").then(store).catch(() => { /* 401 handler navigates to login */ });
        }, Math.max(delay, 5000));
    }

    function store(response) {
        api.setToken(response.access_token);
        sessionStorage.setItem(STORAGE_KEY, JSON.stringify({ token: response.access_token, expiresAt: response.expires_at }));
        applyUser(response.user, response.expires_at);
        scheduleRefresh(response.expires_at);
        return response;
    }

    return {
        model: model,

        isAuthenticated: () => model.getProperty("/authenticated"),

        can: (what) => !!model.getProperty("/can/" + what),

        login: async function (username, password) {
            const response = await api.post("auth/login", { username: username, password: password });
            store(response);
            if (response.language) {
                localStorage.setItem("siem.language", localStorage.getItem("siem.language") || response.language);
            }
            return response;
        },

        /** Restores a stored local session, or picks up the XSUAA session forwarded by the approuter. */
        restore: async function (localLogin) {
            if (localLogin) {
                const stored = JSON.parse(sessionStorage.getItem(STORAGE_KEY) || "null");
                if (!stored || !stored.token || stored.expiresAt * 1000 < Date.now()) {
                    sessionStorage.removeItem(STORAGE_KEY);
                    return false;
                }
                api.setToken(stored.token);
            }
            try {
                const me = await api.get("auth/me");
                applyUser(me, me.expiresAt);
                scheduleRefresh(me.expiresAt);
                return true;
            } catch (e) {
                this.clear();
                return false;
            }
        },

        /** Re-issues the token (local sign-in) so that changed profile data (display name, language) is in the session. */
        refresh: async function () {
            if (model.getProperty("/localLogin") === false) {
                const me = await api.get("auth/me");
                applyUser(me, me.expiresAt);
                return me;
            }
            return store(await api.post("auth/refresh"));
        },

        /** Updates user fields of the session model without a new token (e.g. after saving the profile). */
        patchUser: function (values) {
            const user = Object.assign({}, model.getProperty("/user"), values);
            applyUser(user, model.getProperty("/expiresAt"));
        },

        logout: async function () {
            try {
                await api.post("auth/logout");
            } catch (e) {
                // token may already be invalid
            }
            this.clear();
        },

        clear: function () {
            clearTimeout(refreshTimer);
            api.setToken(null);
            sessionStorage.removeItem(STORAGE_KEY);
            model.setProperty("/authenticated", false);
            model.setProperty("/can", { display: false, edit: false, approve: false, admin: false });
        }
    };
});
