sap.ui.define([
    "sap/base/i18n/Localization"
], function (Localization) {
    "use strict";

    var TOKEN_KEY = "uim.apm.token";
    var EXPIRES_KEY = "uim.apm.expiresAt";
    var unauthorizedHandler = null;
    var refreshTimer = null;
    var mockServer = null;

    /**
     * REST client for the vibe.d backend.
     * - Adds "Authorization: Bearer <JWT>" for local logons (token kept in sessionStorage only).
     * - Behind the approuter (XSUAA) no token is stored: the approuter attaches it.
     * - Errors carry {status, code, details} from the OData-style error body.
     * - "?mock=true" in the URL serves localService/mockdata instead of the backend.
     */
    var Api = {
        useMock: function (server) {
            mockServer = server;
        },

        isMock: function () {
            return !!mockServer;
        },

        token: function () {
            return window.sessionStorage.getItem(TOKEN_KEY);
        },

        setToken: function (token, expiresAt) {
            window.sessionStorage.setItem(TOKEN_KEY, token);
            window.sessionStorage.setItem(EXPIRES_KEY, String(expiresAt || 0));
            this._scheduleRefresh(expiresAt);
        },

        clearToken: function () {
            window.sessionStorage.removeItem(TOKEN_KEY);
            window.sessionStorage.removeItem(EXPIRES_KEY);
            if (refreshTimer) { clearTimeout(refreshTimer); refreshTimer = null; }
        },

        onUnauthorized: function (fn) {
            unauthorizedHandler = fn;
        },

        request: function (method, path, body) {
            if (mockServer) {
                return mockServer.handle(method, path, body, this.token());
            }
            var headers = { "Accept": "application/json", "Accept-Language": Localization.getLanguage() };
            if (body !== undefined) { headers["Content-Type"] = "application/json"; }
            var token = this.token();
            if (token) { headers.Authorization = "Bearer " + token; }
            return fetch(path, {
                method: method,
                headers: headers,
                body: body !== undefined ? JSON.stringify(body) : undefined,
                credentials: "same-origin"
            }).then(function (res) {
                if (res.status === 204) { return null; }
                return res.text().then(function (text) {
                    var data = null;
                    try { data = text ? JSON.parse(text) : null; } catch (e) { data = null; }
                    if (!res.ok) {
                        var info = (data && data.error) || {};
                        var err = new Error(info.message || res.statusText || "Request failed");
                        err.status = res.status;
                        err.code = info.code || "http" + res.status;
                        err.details = info.details || [];
                        if (res.status === 401 && path.indexOf("/api/v1/auth/login") < 0 && unauthorizedHandler) {
                            unauthorizedHandler(err);
                        }
                        throw err;
                    }
                    return data;
                });
            });
        },

        get: function (path) { return this.request("GET", path); },
        post: function (path, body) { return this.request("POST", path, body === undefined ? {} : body); },
        put: function (path, body) { return this.request("PUT", path, body); },
        del: function (path) { return this.request("DELETE", path); },

        login: function (username, password) {
            return this.post("/api/v1/auth/login", { username: username, password: password }).then(function (r) {
                Api.setToken(r.token, r.expiresAt);
                return r;
            });
        },

        logout: function () {
            var p = this.token() ? this.post("/api/v1/auth/logout").catch(function () { return null; }) : Promise.resolve();
            return p.then(function () { Api.clearToken(); });
        },

        /** Sliding session: renew the token 2 minutes before it expires. */
        _scheduleRefresh: function (expiresAt) {
            if (refreshTimer) { clearTimeout(refreshTimer); }
            if (!expiresAt) { return; }
            var delay = Math.max(10000, expiresAt * 1000 - Date.now() - 120000);
            refreshTimer = setTimeout(function () {
                Api.post("/api/v1/auth/refresh").then(function (r) {
                    Api.setToken(r.token, r.expiresAt);
                }).catch(function () { /* 401 handler takes over */ });
            }, delay);
        },

        resumeRefresh: function () {
            this._scheduleRefresh(Number(window.sessionStorage.getItem(EXPIRES_KEY)) || 0);
        }
    };

    return Api;
});
