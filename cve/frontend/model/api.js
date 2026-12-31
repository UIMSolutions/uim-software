sap.ui.define(["sap/base/i18n/Localization"], function (Localization) {
    "use strict";

    const BASE = "/api/v1/";
    // The access token lives in memory only: it is neither in a cookie nor in the browser storage.
    let accessToken = null;
    let refreshing = null;
    let csrfToken = null;
    let external = false;
    let sessionLost = () => {};

    /** Error of the backend with a localized message and the fields it refers to. */
    class ApiError extends Error {
        constructor(status, error) {
            super((error && error.message) || "");
            this.status = status;
            this.key = (error && error.messageKey) || "errorNetwork";
            this.details = (error && error.details) || [];
        }
    }

    async function send(method, path, body) {
        const headers = { "Accept": "application/json", "Accept-Language": Localization.getLanguage() };
        if (accessToken) {
            headers.Authorization = "Bearer " + accessToken;
        }
        if (method !== "GET") {
            headers["Content-Type"] = "application/json";
            if (external) {
                // Behind the approuter the session is a cookie: changes need its CSRF token.
                csrfToken = csrfToken || (await fetch(BASE + "auth/me", { headers: { "X-CSRF-Token": "Fetch" } }))
                    .headers.get("X-CSRF-Token");
                headers["X-CSRF-Token"] = csrfToken || "";
            }
        }
        let response;
        try {
            response = await fetch(BASE + path, {
                method: method,
                headers: headers,
                credentials: "same-origin",
                body: method === "GET" ? undefined : JSON.stringify(body || {})
            });
        } catch (e) {
            throw new ApiError(0);
        }
        const data = await response.json().catch(() => null);
        if (!response.ok) {
            throw new ApiError(response.status, data && data.error);
        }
        return data;
    }

    /** Fetches a new access token for the session cookie; parallel callers share one request. */
    function refresh() {
        refreshing = refreshing || send("POST", "auth/refresh")
            .then((result) => { accessToken = result.accessToken; })
            .finally(() => { refreshing = null; });
        return refreshing;
    }

    async function request(method, path, body) {
        try {
            return await send(method, path, body);
        } catch (e) {
            if (e.status === 403 && external) {
                csrfToken = null;
            }
            if (e.status !== 401) {
                throw e;
            }
        }
        try {
            if (external) {
                window.location.reload();
            }
            await refresh();
        } catch (e) {
            if (e.status === 401) {
                sessionLost();
            }
            throw e;
        }
        return send(method, path, body);
    }

    return {
        get: (path) => request("GET", path),
        post: (path, body) => request("POST", path, body),
        patch: (path, body) => request("PATCH", path, body),
        remove: (path) => request("DELETE", path),

        /** All pages of a list. */
        list: async function (set, query) {
            const items = [];
            let count;
            do {
                const parameters = new URLSearchParams(Object.assign({ top: 500, skip: items.length }, query));
                const page = await request("GET", set + "?" + parameters);
                items.push(...page.items);
                count = page.items.length ? page.count : 0;
            } while (items.length < count);
            return items;
        },

        /** Requests that decide about the session themselves; a 401 is an answer, not a lost session. */
        config: async function () {
            const config = await send("GET", "auth/config");
            external = config.mode !== "local";
            return config;
        },
        login: async function (username, password) {
            accessToken = (await send("POST", "auth/login", { username: username, password: password })).accessToken;
        },
        changePassword: async function (current, replacement) {
            accessToken = (await request("POST", "auth/password",
                { currentPassword: current, newPassword: replacement })).accessToken;
        },
        logout: async function () {
            await send("POST", "auth/logout");
        },
        refresh: refresh,
        forget: () => { accessToken = null; },
        onSessionLost: (handler) => { sessionLost = handler; }
    };
});
