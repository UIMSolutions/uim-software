sap.ui.define([], function () {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/ (a snapshot of the demo tenant); changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/bw/localService/");
    const cache = {};
    const now = () => new Date().toISOString();
    const user = {
        id: "USR-MOCK", username: "admin", displayName: "Mock Administrator", tenantId: "default", tenantName: "Provider Warehouse", provider: true,
        roles: ["Administrator", "PlatformOperator"], scopes: ["Display", "Edit", "Integrate", "Analyze", "Plan", "Approve", "Admin", "TenantAdmin"],
        expiresAt: Math.floor(Date.now() / 1000) + 3600
    };
    const ALL = ["Display", "Edit", "Integrate", "Analyze", "Plan", "Approve"];
    const role = (id, scopes, userCount) => ({ id: id, name: id, scopes: scopes, builtIn: true, userCount: userCount || 0, description: "" });
    const roles = [
        role("Viewer", ["Display"]),
        role("Analyst", ["Display", "Analyze"]),
        role("Modeler", ["Display", "Edit", "Analyze"]),
        role("DataEngineer", ["Display", "Edit", "Integrate"]),
        role("Planner", ["Display", "Analyze", "Plan"]),
        role("BwArchitect", ALL),
        role("Administrator", ALL.concat("Admin"), 1),
        role("PlatformOperator", ["Display", "TenantAdmin"], 1)
    ];
    const scopes = ALL.concat("Admin").map((s) => ({ name: s, grantable: true }))
        .concat([{ name: "TenantAdmin", grantable: false }]);
    const tenants = [
        { id: "default", name: "Provider Warehouse", status: "active", provider: true, userCount: 1, documentCount: 40, maxUsers: 0, retentionDays: 90, contactEmail: "", description: "" },
        { id: "acme", name: "ACME Corp Analytics", status: "active", provider: false, userCount: 2, documentCount: 2, maxUsers: 25, retentionDays: 90, contactEmail: "bi@acme.example", description: "" }
    ];
    let notifications = null;

    async function json(file) {
        const res = await fetch(root + file);
        return res.ok ? res.json() : null;
    }

    async function load(set) {
        if (!cache[set]) {
            const data = await json("mockdata/" + set + ".json");
            cache[set] = data ? data.resources : [];
        }
        return cache[set];
    }

    function parse(path) {
        const [p, q] = path.split("?");
        return { segments: p.split("/"), params: new URLSearchParams(q || "") };
    }

    function titleOf(i) {
        return [i.technicalName || i.runNumber || "", i.name || i.objectName || i.message || ""]
            .filter(Boolean).join(" · ") || i.id;
    }

    async function handleAuth(method, segments, body) {
        switch (segments[1]) {
            case "config": return { mode: "local", localLogin: true, languages: ["en", "de"], storage: "mock", multiTenant: true, defaultTenant: "default" };
            case "login":
            case "refresh": return { access_token: "mock", token_type: "Bearer", expires_in: 3600, expires_at: user.expiresAt, user: user };
            case "me": return user;
            case "tenant": return tenants[0];
            case "profile":
                if (method !== "GET") Object.assign(user, body || {});
                return Object.assign({ editable: true, email: "", language: "en", lastLoginAt: now() }, user);
            default: return null;
        }
    }

    function handleIam(method, segments, body) {
        if (segments[1] === "roles") {
            if (method === "POST") {
                const role = Object.assign({ id: body.name, builtIn: false, userCount: 0 }, body);
                roles.push(role);
                return role;
            }
            const index = roles.findIndex((r) => r.id === segments[2]);
            if (method === "PUT") return Object.assign(roles[index], body);
            if (method === "DELETE") { roles.splice(index, 1); return null; }
            return segments[2] ? roles[index] : { count: roles.length, resources: roles };
        }
        if (segments[1] === "scopes") return { resources: scopes };
        if (segments[1] === "users") return { count: 1, resources: [Object.assign({ active: true, locked: false, language: "en" }, user)] };
        return { count: 0, resources: [] };
    }

    function handleTenants(method, segments, body) {
        const index = tenants.findIndex((t) => t.id === segments[2]);
        if (method === "POST") {
            const tenant = Object.assign({ status: "active", provider: false, userCount: 1, documentCount: 0 }, body);
            tenants.push(tenant);
            return tenant;
        }
        if (method === "PUT") return Object.assign(tenants[index], body);
        if (method === "DELETE") { tenants.splice(index, 1); return null; }
        return segments[2] ? tenants[index] : { count: tenants.length, resources: tenants };
    }

    async function handleNotifications(method, segments) {
        if (!notifications) {
            notifications = await json("mockdata/notifications.json");
        }
        const items = notifications.items;
        if (segments[2] === "read-all") items.forEach((n) => { n.read = true; });
        else if (method === "POST" && segments[3] === "read") items.filter((n) => n.id === segments[2]).forEach((n) => { n.read = true; });
        else if (method === "DELETE") notifications.items = segments[2] ? items.filter((n) => n.id !== segments[2]) : [];
        if (method !== "GET") return null;
        return Object.assign({}, notifications, { unread: notifications.items.filter((n) => !n.read).length, total: notifications.items.length, generatedAt: now() });
    }

    async function handle(method, path, body) {
        const { segments, params } = parse(path);
        if (segments[0] === "auth") return handleAuth(method, segments, body);
        if (segments[0] === "iam") return handleIam(method, segments, body);
        if (segments[0] === "platform") return handleTenants(method, segments, body);
        if (segments[1] === "$metadata") return json("metadata.json");
        if (segments[1] === "notifications") return handleNotifications(method, segments);
        if (segments[1] === "overview" || segments[1] === "summary") {
            const meta = await json("metadata.json");
            const tiles = [];
            for (const m of meta.entitySets) {
                const items = await load(m.entitySet);
                const byStatus = {};
                items.forEach((i) => { byStatus[i.status] = (byStatus[i.status] || 0) + 1; });
                tiles.push({ entitySet: m.entitySet, icon: m.icon, total: items.length, byStatus: byStatus });
            }
            return Object.assign({ tiles: tiles, generatedAt: now() }, await json("mockdata/overview.json"));
        }
        if (segments[1] === "search") {
            const q = (params.get("q") || "").toLowerCase();
            const top = Number(params.get("top")) || 5;
            const meta = await json("metadata.json");
            const groups = [];
            for (const m of meta.entitySets) {
                const hits = (await load(m.entitySet)).filter((i) => JSON.stringify(i).toLowerCase().indexOf(q) >= 0);
                if (hits.length) {
                    groups.push({ entitySet: m.entitySet, icon: m.icon, total: hits.length,
                        items: hits.slice(0, top).map((i) => ({ id: i.id, status: i.status || "", title: titleOf(i) })) });
                }
            }
            return { query: q, total: groups.reduce((n, g) => n + g.total, 0), groups: groups };
        }
        if (segments[3] === "where-used" || segments[3] === "lineage") {
            // references of the snapshot: every field ending in "Id" that names an object of the set's metadata
            const meta = await json("metadata.json");
            const nodes = [];
            for (const m of meta.entitySets) {
                for (const f of m.fields.filter((x) => x.ref === segments[1])) {
                    (await load(m.entitySet)).filter((i) => i[f.name] === segments[2]).forEach((i) => nodes.push({
                        entitySet: m.entitySet, id: i.id, label: titleOf(i), status: i.status || "", field: f.name, level: 1, direction: "usedBy"
                    }));
                }
            }
            if (segments[3] === "where-used") {
                return { entitySet: segments[1], id: segments[2], total: nodes.length, items: nodes };
            }
            return { root: segments[1] + "/" + segments[2], nodes: nodes, edges: [] };
        }
        if (segments[3] === "runs") {
            const runs = (await load("run-logs")).filter((r) => r.objectId === segments[2]);
            return { count: runs.length, resources: runs };
        }
        if (segments[1] === "queries" && segments[3] === "execute") {
            const query = (await load("queries")).find((q) => q.id === segments[2]) || {};
            const dims = (query.rows || "0CALMONTH").split(",").map((x) => x.trim()).filter(Boolean);
            const measures = (query.columns || "0AMOUNT").split(",").map((x) => x.trim()).filter(Boolean);
            const rows = [0, 1, 2, 3, 4, 5].map((i) => {
                const row = {};
                dims.forEach((d) => { row[d] = d + "_" + (i + 1); });
                measures.forEach((m, j) => { row[m] = Math.round((1000 + ((i + 1) * 7919 + j * 104729) % 9000) * 100) / 100; });
                return row;
            });
            query.executionCount = (query.executionCount || 0) + 1;
            return { columns: dims.map((d) => ({ name: d, role: "characteristic" })).concat(measures.map((m) => ({ name: m, role: "keyFigure" }))),
                rows: rows, meta: { executionMode: "mock" }, runNumber: "RUN-MOCK", runId: "RUN-MOCK", query: { id: query.id, technicalName: query.technicalName } };
        }
        if (segments[1] === "process-chains" && segments[3] === "run") {
            const chain = (await load("process-chains")).find((c) => c.id === segments[2]) || {};
            Object.assign(chain, { lastRunStatus: "succeeded", lastRunAt: now(), runCount: (chain.runCount || 0) + 1 });
            return { id: "RUN-MOCK", runNumber: "RUN-MOCK", objectId: chain.id, objectName: chain.technicalName, runType: "processChain",
                status: "succeeded", records: 0, durationMs: 120, startedAt: now(), finishedAt: now(), message: "mock run", steps: [] };
        }
        const set = segments[1];
        const id = segments[2];
        const items = await load(set);
        if (method === "GET" && !id) {
            const search = (params.get("search") || "").toLowerCase();
            const status = params.get("status") || "";
            const reserved = ["search", "status", "orderby", "$top", "$skip"];
            const fieldFilters = [...params.keys()].filter((k) => reserved.indexOf(k) < 0);
            const result = items.filter((i) => (!search || JSON.stringify(i).toLowerCase().indexOf(search) >= 0)
                && (!status || i.status === status)
                && fieldFilters.every((k) => String(i[k]) === params.get(k)));
            return { count: result.length, total: result.length, resources: result };
        }
        const index = items.findIndex((i) => i.id === id);
        if (method === "GET") return items[index];
        if (method === "POST") {
            const created = Object.assign({ id: set.slice(0, 3).toUpperCase() + "-" + Math.random().toString(16).slice(2, 10).toUpperCase(),
                tenantId: user.tenantId, createdAt: now(), createdBy: user.username }, body);
            items.push(created);
            return created;
        }
        if (method === "PUT") {
            items[index] = Object.assign({}, items[index], body, { modifiedAt: now(), modifiedBy: user.username });
            return items[index];
        }
        if (method === "DELETE") items.splice(index, 1);
        return null;
    }

    return { handle: handle };
});
