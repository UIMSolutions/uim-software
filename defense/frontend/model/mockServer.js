sap.ui.define([
    "uim/defense/model/languages"
], function (languages) {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/; changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/defense/localService/");
    const cache = {};
    const user = {
        id: "USR-MOCK", username: "admin", displayName: "Mock Administrator", tenantId: "default",
        roles: ["Administrator"], scopes: ["Display", "Edit", "Approve", "Admin"], expiresAt: Math.floor(Date.now() / 1000) + 3600
    };

    async function load(set) {
        if (!cache[set]) {
            const res = await fetch(root + "mockdata/" + set + ".json");
            cache[set] = res.ok ? (await res.json()).resources : [];
        }
        return cache[set];
    }

    function parse(path) {
        const [p, q] = path.split("?");
        return { segments: p.split("/"), params: new URLSearchParams(q || "") };
    }

    async function handle(method, path, body) {
        const { segments, params } = parse(path);
        if (segments[0] === "auth") {
            if (segments[1] === "config") return { mode: "local", localLogin: true, languages: languages.list.map((l) => l.key), storage: "mock" };
            if (segments[1] === "login" || segments[1] === "refresh" || segments[1] === "password") {
                return { access_token: "mock", token_type: "Bearer", expires_in: 3600, expires_at: user.expiresAt, user: user };
            }
            if (segments[1] === "me") return user;
            return null;
        }
        if (segments[0] === "iam") {
            if (segments[1] === "roles") return { resources: [{ name: "Viewer", scopes: ["Display"] }, { name: "Planner", scopes: ["Display", "Edit"] }, { name: "Approver", scopes: ["Display", "Approve"] }, { name: "Administrator", scopes: ["Display", "Edit", "Approve", "Admin"] }] };
            if (segments[1] === "users") return { count: 1, resources: [Object.assign({ active: true, locked: false, language: "en" }, user)] };
            return { count: 0, resources: [] };
        }
        if (segments[1] === "$metadata") {
            return (await fetch(root + "metadata.json")).json();
        }
        if (segments[1] === "overview") {
            const meta = await (await fetch(root + "metadata.json")).json();
            const tiles = [];
            for (const s of meta.entitySets) {
                const items = await load(s.entitySet);
                const byStatus = {};
                items.forEach((i) => { byStatus[i.status] = (byStatus[i.status] || 0) + 1; });
                tiles.push({ entitySet: s.entitySet, icon: s.icon, total: items.length, byStatus: byStatus });
            }
            return { tiles: tiles, alerts: { criticalReadiness: 1, overdueMaintenance: 1, syncConflicts: 1 } };
        }
        const set = segments[1];
        const id = segments[2];
        const items = await load(set);
        if (method === "GET" && !id) {
            const search = (params.get("search") || "").toLowerCase();
            const status = params.get("status") || "";
            const result = items.filter((i) => (!search || JSON.stringify(i).toLowerCase().indexOf(search) >= 0) && (!status || i.status === status));
            return { count: result.length, total: result.length, resources: result };
        }
        const index = items.findIndex((i) => i.id === id);
        if (method === "GET") return items[index];
        if (method === "POST") {
            const created = Object.assign({ id: set.slice(0, 3).toUpperCase() + "-" + Math.random().toString(16).slice(2, 10).toUpperCase(), createdAt: new Date().toISOString(), createdBy: "admin" }, body);
            items.push(created);
            return created;
        }
        if (method === "PUT") {
            items[index] = Object.assign({}, items[index], body, { modifiedAt: new Date().toISOString(), modifiedBy: "admin" });
            return items[index];
        }
        if (method === "DELETE") items.splice(index, 1);
        return null;
    }

    return { handle: handle };
});
