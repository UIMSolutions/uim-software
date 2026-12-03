sap.ui.define([], function () {
    "use strict";

    /*
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/mockdata/<collection>.json and lives in memory only.
     * Any user name with password "mock" logs on; "viewer" gets read-only rights.
     */
    var BASE = "/api/v1/asset-performance/";
    var COLLECTIONS = ["equipment", "models", "locations", "failure-modes", "assessments", "instructions", "functions", "indicators"];
    var db = {};
    var user = null;

    function ok(data) { return Promise.resolve(data); }
    function fail(status, code) {
        var e = new Error(code); e.status = status; e.code = code; e.details = [];
        return Promise.reject(e);
    }
    function me() {
        var admin = user !== "viewer";
        return {
            id: "usr-" + user, username: user, displayName: user, email: "", tenant: "mock", language: "en", authSource: "local",
            roles: admin ? ["APM.Display", "APM.Edit", "APM.Admin"] : ["APM.Display"],
            permissions: { read: true, write: admin, admin: admin }
        };
    }

    return {
        init: function () {
            var root = sap.ui.require.toUrl("uim/apm/localService/mockdata/");
            return Promise.all(COLLECTIONS.concat(["users"]).map(function (c) {
                return fetch(root + c + ".json").then(function (r) { return r.ok ? r.json() : []; }).then(function (d) { db[c] = d; });
            }));
        },

        handle: function (method, path, body) {
            var url = new URL(path, window.location.origin);
            var p = url.pathname;
            if (p === "/api/v1/auth/config") { return ok({ mode: "local", localLogin: true, xsuaaLogin: false, languages: ["en", "de"] }); }
            if (p === "/api/v1/auth/login") {
                if (body.password !== "mock") { return fail(401, "invalidCredentials"); }
                user = body.username || "mock";
                return ok({ token: "mock-token", tokenType: "Bearer", expiresAt: 0, user: me() });
            }
            if (p === "/api/v1/auth/logout") { user = null; return ok(null); }
            if (!user) { return fail(401, "unauthorized"); }
            if (p === "/api/v1/auth/me") { return ok(me()); }
            if (p === "/api/v1/iam/roles") {
                return ok({ resources: [{ id: "APM.Display" }, { id: "APM.Edit" }, { id: "APM.Admin" }] });
            }
            if (p.indexOf("/api/v1/iam/users") === 0) { return ok({ count: db.users.length, resources: db.users }); }
            if (p === BASE + "overview") { return ok(this._overview()); }

            var rest = p.substring(BASE.length).split("/");
            var col = db[rest[0]];
            if (!col) { return fail(404, "notFound"); }
            var id = rest[1] && decodeURIComponent(rest[1]);
            var idx = col.findIndex(function (e) { return e.id === id; });
            switch (method) {
            case "GET":
                if (id) { return idx >= 0 ? ok(col[idx]) : fail(404, "notFound"); }
                var q = (url.searchParams.get("$search") || "").toLowerCase();
                var items = col.filter(function (e) { return !q || JSON.stringify(e).toLowerCase().indexOf(q) >= 0; });
                return ok({ count: items.length, resources: items });
            case "POST":
                var created = Object.assign({ id: rest[0].substring(0, 3) + "-" + Date.now().toString(36) }, body, { createdAt: new Date().toISOString() });
                col.push(created);
                return ok(created);
            case "PUT":
                if (idx < 0) { return fail(404, "notFound"); }
                col[idx] = Object.assign({}, col[idx], body, { modifiedAt: new Date().toISOString() });
                return ok(col[idx]);
            case "DELETE":
                if (idx >= 0) { col.splice(idx, 1); }
                return ok(null);
            default:
                return fail(400, "badRequest");
            }
        },

        _overview: function () {
            var counts = {};
            COLLECTIONS.forEach(function (c) { counts[c] = db[c].length; });
            var today = new Date().toISOString().substring(0, 10);
            return {
                counts: counts,
                openAssessments: db.assessments.filter(function (a) { return a.status === "draft" || a.status === "inProgress"; }).length,
                overdueCount: db.equipment.filter(function (e) { return e.nextMaintenanceDate && e.nextMaintenanceDate < today; }).length,
                criticalIndicators: db.indicators.filter(function (i) { return i.status === "critical" || i.status === "warning"; }),
                topRisks: db["failure-modes"].slice().sort(function (a, b) { return b.riskPriorityNumber - a.riskPriorityNumber; }).slice(0, 5),
                overdueMaintenance: db.equipment.filter(function (e) { return e.nextMaintenanceDate && e.nextMaintenanceDate < today; }),
                upcomingMaintenance: db.equipment.filter(function (e) { return e.nextMaintenanceDate >= today; }),
                reviewsDue: db.assessments.slice(0, 5),
                failureModesByRisk: {}, indicatorsByStatus: {}, equipmentByCriticality: {}, equipmentByStatus: {}
            };
        }
    };
});
