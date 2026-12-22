sap.ui.define([], function () {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/ (a snapshot of the demo tenant); changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/gtt/localService/");
    const cache = {};
    const now = () => new Date().toISOString();
    const user = {
        id: "USR-MOCK", username: "admin", displayName: "Mock Administrator", tenantId: "default", tenantName: "Provider Control Tower", provider: true,
        roles: ["Administrator", "PlatformOperator"], scopes: ["Display", "Report", "Edit", "Model", "Approve", "Admin", "TenantAdmin"],
        expiresAt: Math.floor(Date.now() / 1000) + 3600
    };
    const roles = [
        { id: "Viewer", name: "Viewer", scopes: ["Display"], builtIn: true, userCount: 0, description: "" },
        { id: "EventReporter", name: "EventReporter", scopes: ["Display", "Report"], builtIn: true, userCount: 0, description: "" },
        { id: "TrackingSpecialist", name: "TrackingSpecialist", scopes: ["Display", "Report", "Edit"], builtIn: true, userCount: 0, description: "" },
        { id: "ModelDesigner", name: "ModelDesigner", scopes: ["Display", "Report", "Edit", "Model"], builtIn: true, userCount: 0, description: "" },
        { id: "ControlTowerManager", name: "ControlTowerManager", scopes: ["Display", "Report", "Edit", "Model", "Approve"], builtIn: true, userCount: 0, description: "" },
        { id: "Administrator", name: "Administrator", scopes: ["Display", "Report", "Edit", "Model", "Approve", "Admin"], builtIn: true, userCount: 1, description: "" },
        { id: "PlatformOperator", name: "PlatformOperator", scopes: ["Display", "TenantAdmin"], builtIn: true, userCount: 1, description: "" }
    ];
    const scopes = ["Display", "Report", "Edit", "Model", "Approve", "Admin"].map((s) => ({ name: s, grantable: true }))
        .concat([{ name: "TenantAdmin", grantable: false }]);
    const tenants = [
        { id: "default", name: "Provider Control Tower", status: "active", provider: true, userCount: 1, documentCount: 40, maxUsers: 0, retentionDays: 365, contactEmail: "", description: "" },
        { id: "acme", name: "ACME Logistics", status: "active", provider: false, userCount: 2, documentCount: 6, maxUsers: 25, retentionDays: 365, contactEmail: "logistics@acme.example", description: "" }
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
        return [i.shipmentNumber || i.deliveryNumber || i.orderNumber || "", i.name || ""]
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
        if (segments[3] === "timeline") {
            const type = { shipments: "shipment", deliveries: "delivery", "purchase-orders": "purchaseOrder", "sales-orders": "salesOrder", "tracked-processes": "trackedProcess" }[segments[1]];
            const object = (await load(segments[1])).find((i) => i.id === segments[2]) || {};
            const linked = { shipment: object.shipmentIds, delivery: object.deliveryIds, purchaseOrder: object.purchaseOrderIds, salesOrder: object.salesOrderIds };
            const events = (await load("tracking-events")).filter((e) => (e.trackedObjectType === type && e.trackedObjectId === object.id)
                || (type === "trackedProcess" && (linked[e.trackedObjectType] || "").split(",").indexOf(e.trackedObjectId) >= 0))
                .sort((a, b) => b.eventTimestamp.localeCompare(a.eventTimestamp));
            const model = (await load("tracking-models")).find((m) => m.id === object.trackingModelId) || {};
            return {
                entitySet: segments[1], id: object.id, eventCount: events.length,
                entries: events.map((e) => ({ time: e.eventTimestamp, eventType: e.eventType, title: e.name, milestone: e.milestone, location: e.locationId,
                    actor: e.reportedBy, id: e.id, objectType: e.trackedObjectType, objectNumber: e.objectNumber })),
                expected: (model.expectedEvents || "").split(",").map((t) => t.trim()).filter(Boolean).map((t) => {
                    const first = events.filter((e) => e.eventType === t).pop();
                    return { eventType: t, reached: !!first, time: first ? first.eventTimestamp : "" };
                })
            };
        }
        if (segments[1] === "tracking-events" && segments[3] === "reprocess") {
            return (await load("tracking-events")).find((e) => e.id === segments[2]);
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
