sap.ui.define([
    "uim/etd/model/mockServer"
], function (mockServer) {
    "use strict";

    const BASE = "/api/v1/";
    const useMock = new URLSearchParams(window.location.search).get("mock") === "true";
    let token = null;
    let csrfToken = null;
    let unauthorizedHandler = null;
    let passwordChangeHandler = null;
    const SAFE_METHODS = ["GET", "HEAD", "OPTIONS"];

    /**
     * Behind the SAP approuter the browser is authenticated by a session cookie, so state-changing
     * requests need a CSRF token (fetched once with "X-CSRF-Token: Fetch"). With the local JWT login
     * the token is sent explicitly and no cookie is involved.
     */
    async function fetchCsrfToken() {
        const response = await fetch(BASE + "auth/me", { headers: { "X-CSRF-Token": "Fetch" }, credentials: "same-origin" });
        csrfToken = response.headers.get("X-CSRF-Token");
    }

    /** Error with the localized backend message and field details. */
    class ApiError extends Error {
        constructor(status, body) {
            const err = (body && body.error) || {};
            super(err.message || ("HTTP " + status));
            this.status = status;
            this.code = err.code || "";
            this.messageKey = err.messageKey || "";
            this.details = err.details || [];
        }
    }

    async function request(method, path, body, retried) {
        if (useMock) {
            return mockServer.handle(method, path, body);
        }
        const needsCsrf = !token && SAFE_METHODS.indexOf(method) < 0;
        if (needsCsrf && !csrfToken) {
            await fetchCsrfToken().catch(() => { csrfToken = null; });
        }
        const headers = {
            "Accept": "application/json",
            "Accept-Language": window.etdLanguages.current
        };
        if (token) {
            headers.Authorization = "Bearer " + token;
        }
        if (body !== undefined) {
            headers["Content-Type"] = "application/json";
        }
        if (needsCsrf && csrfToken) {
            headers["X-CSRF-Token"] = csrfToken;
        }
        let response;
        try {
            response = await fetch(BASE + path, {
                method: method,
                headers: headers,
                body: body !== undefined ? JSON.stringify(body) : undefined,
                credentials: "same-origin"
            });
        } catch (e) {
            throw new ApiError(0, { error: { code: "network", message: e.message } });
        }
        if (needsCsrf && !retried && response.status === 403 && (response.headers.get("X-CSRF-Token") || "").toLowerCase() === "required") {
            csrfToken = null;
            return request(method, path, body, true);
        }
        if (response.status === 204) {
            return null;
        }
        const text = await response.text();
        let data = null;
        if (text) {
            try {
                data = JSON.parse(text);
            } catch (e) {
                data = null;
            }
        }
        if (!response.ok) {
            const error = new ApiError(response.status, data);
            if (response.status === 401 && token && unauthorizedHandler && path.indexOf("auth/login") < 0) {
                unauthorizedHandler(error);
            }
            if (error.messageKey === "error.passwordChangeRequired" && passwordChangeHandler) {
                passwordChangeHandler(error);
            }
            throw error;
        }
        return data;
    }

    function query(params) {
        const parts = [];
        Object.keys(params || {}).forEach((k) => {
            const v = params[k];
            if (v !== undefined && v !== null && v !== "") {
                parts.push(encodeURIComponent(k) + "=" + encodeURIComponent(v));
            }
        });
        return parts.length ? "?" + parts.join("&") : "";
    }

    return {
        ApiError: ApiError,
        isMock: () => useMock,
        setToken: (value) => { token = value; },
        onUnauthorized: (handler) => { unauthorizedHandler = handler; },
        onPasswordChangeRequired: (handler) => { passwordChangeHandler = handler; },
        get: (path, params) => request("GET", path + query(params)),
        post: (path, body) => request("POST", path, body === undefined ? {} : body),
        put: (path, body) => request("PUT", path, body),
        patch: (path, body) => request("PATCH", path, body),
        del: (path) => request("DELETE", path)
    };
});
