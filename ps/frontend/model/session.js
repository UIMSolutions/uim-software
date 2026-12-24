sap.ui.define([
    "sap/ui/model/json/JSONModel",
    "uim/ps/model/api"
], function (JSONModel, api) {
    "use strict";

    // The token lives in sessionStorage: it survives reloads but not the browser tab.
    const STORAGE_KEY = "ps.session";
    // The last tenant is remembered per browser so that tenant users do not retype it.
    const TENANT_KEY = "ps.tenant";
    const REFRESH_MARGIN_SECONDS = 120;
    // Scopes of the backend (domain Scope enum) → flags of the session model ({session>/can/edit}).
    const SCOPES = {
        display: "Display", collaborate: "Collaborate", edit: "Edit",
        approve: "Approve", admin: "Admin", tenantAdmin: "TenantAdmin"
    };
    // Scope needed to change objects of a set, if it is not Edit (backend editScopeOf). The project team confirms work
    // and reports milestones; creating and deleting always needs Edit.
    const EDIT_SCOPE = { "network-activities": "collaborate", milestones: "collaborate" };
    const NOTHING = Object.keys(SCOPES).reduce((o, k) => { o[k] = false; return o; }, {});

    const model = new JSONModel({
        authenticated: false,
        authMode: "local",
        localLogin: true,
        multiTenant: false,
        defaultTenant: "default",
        storage: "",
        notice: "",
        user: { displayName: "", username: "", initials: "", roles: [], scopes: [] },
        tenant: { id: "", name: "", provider: false },
        can: Object.assign({}, NOTHING),
        expiresAt: 0
    });
    let refreshTimer = null;

    function initials(name) {
        return (name || "?").split(/\s+/).filter(Boolean).slice(0, 2).map((p) => p[0].toUpperCase()).join("");
    }

    function applyUser(user, expiresAt) {
        const scopes = user.scopes || [];
        const can = {};
        Object.keys(SCOPES).forEach((k) => { can[k] = scopes.indexOf(SCOPES[k]) >= 0; });
        // Tenant administration is reserved to the platform operator of the provider tenant.
        can.tenantAdmin = can.tenantAdmin && user.provider !== false;
        model.setProperty("/user", Object.assign({}, user, { initials: initials(user.displayName || user.username) }));
        model.setProperty("/tenant", {
            id: user.tenantId || "",
            name: user.tenantName || model.getProperty("/tenant/name") || user.tenantId || "",
            provider: user.provider !== undefined ? !!user.provider : model.getProperty("/tenant/provider")
        });
        model.setProperty("/can", can);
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

        canEdit: (set) => !!model.getProperty("/can/" + (EDIT_SCOPE[set] || "edit")),

        canCreate: () => !!model.getProperty("/can/edit"),

        canDelete: () => !!model.getProperty("/can/edit"),

        /** Tenant proposed on the sign-in page: the last one used in this browser, else the provider tenant. */
        lastTenant: () => localStorage.getItem(TENANT_KEY) || "",

        /** Applies GET /auth/config (login mode, tenancy, storage). */
        configure: function (config) {
            model.setProperty("/authMode", config.mode || "local");
            model.setProperty("/localLogin", config.localLogin !== false);
            model.setProperty("/multiTenant", !!config.multiTenant);
            model.setProperty("/defaultTenant", config.defaultTenant || "default");
            model.setProperty("/storage", config.storage || "");
        },

        login: async function (tenant, username, password) {
            const tenantKey = (tenant || "").trim().toLowerCase();
            const response = await api.post("auth/login", { tenant: tenantKey, username: username, password: password });
            store(response);
            if (tenantKey) {
                localStorage.setItem(TENANT_KEY, tenantKey);
            } else {
                localStorage.removeItem(TENANT_KEY);
            }
            if (response.language && !localStorage.getItem("ps.language")) {
                localStorage.setItem("ps.language", response.language);
            }
            // Tenant name and provider flag come with /auth/me.
            this.loadIdentity().catch(() => null);
            return response;
        },

        /** Reloads /auth/me (display name, tenant name, scopes) into the session model. */
        loadIdentity: async function () {
            const me = await api.get("auth/me");
            applyUser(me, me.expiresAt);
            return me;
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
                const me = await this.loadIdentity();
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
                return this.loadIdentity();
            }
            const response = store(await api.post("auth/refresh"));
            await this.loadIdentity().catch(() => null);
            return response;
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
            model.setProperty("/can", Object.assign({}, NOTHING));
        }
    };
});
