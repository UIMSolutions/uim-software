sap.ui.define([], function () {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/; changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/ewm/localService/");
    const cache = {};
    const user = {
        id: "USR-MOCK", username: "admin", displayName: "Mock Administrator", tenantId: "default",
        roles: ["Administrator"], scopes: ["Display", "Edit", "Approve", "Admin"], expiresAt: Math.floor(Date.now() / 1000) + 3600
    };

    const profile = { username: "admin", displayName: user.displayName, email: "", language: "en" };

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
            if (segments[1] === "config") return { mode: "local", localLogin: true, languages: window.EWM_LANGUAGES.list.map((l) => l.key), storage: "mock" };
            if (["login", "refresh", "password"].indexOf(segments[1]) >= 0) {
                return { access_token: "mock", token_type: "Bearer", expires_in: 3600, expires_at: user.expiresAt, user: user };
            }
            if (segments[1] === "me") return user;
            if (segments[1] === "profile") {
                return method === "PUT" ? Object.assign(profile, body) : profile;
            }
            return null;
        }
        if (segments[0] === "iam") {
            if (segments[1] === "roles") return { resources: [{ name: "Viewer", scopes: ["Display"] }, { name: "WarehouseClerk", scopes: ["Display", "Edit"] }, { name: "ShiftSupervisor", scopes: ["Display", "Edit", "Approve"] }, { name: "Administrator", scopes: ["Display", "Edit", "Approve", "Admin"] }] };
            if (segments[1] === "users") return { count: 1, resources: [Object.assign({ active: true, locked: false, language: "en" }, user)] };
            return { count: 0, resources: [] };
        }
        if (segments[1] === "$metadata") {
            return (await fetch(root + "metadata.json")).json();
        }
        if (segments[1] === "overview" || segments[1] === "summary") {
            const meta = await (await fetch(root + "metadata.json")).json();
            const tiles = [];
            for (const m of meta.entitySets) {
                const items = await load(m.entitySet);
                const byStatus = {};
                items.forEach((i) => { byStatus[i.status] = (byStatus[i.status] || 0) + 1; });
                tiles.push({ entitySet: m.entitySet, icon: m.icon, total: items.length, byStatus: byStatus });
            }
            // exceptions, utilization and deliveries due: snapshot of the demo data
            const snapshot = await (await fetch(root + "mockdata/overview.json")).json();
            return Object.assign({ tiles: tiles, generatedAt: new Date().toISOString() }, snapshot);
        }
        if (segments[1] === "outbound-deliveries" && segments[3] === "readiness") {
            const snapshot = await (await fetch(root + "mockdata/overview.json")).json();
            const delivery = snapshot.deliveries.find((d) => d.id === segments[2]);
            return delivery ? delivery.readiness : { tasks: 0, openTasks: 0, requested: 0, picked: 0, pickedPercent: 0, handlingUnits: 0,
                unpackedHandlingUnits: 0, allowPartial: false, ready: false, blockers: ["gate.notPicked"], warnings: ["gate.noHandlingUnits"] };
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
