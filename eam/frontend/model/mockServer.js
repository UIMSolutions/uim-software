sap.ui.define(["uim/eam/model/languages"], function (languages) {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/; changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/eam/localService/");
    const cache = {};
    const user = {
        id: "USR-MOCK", username: "admin", displayName: "Mock Administrator", tenantId: "default", tenantName: "Provider",
        roles: ["PlatformAdministrator"], scopes: ["Display", "Edit", "Approve", "Admin", "Platform"], expiresAt: Math.floor(Date.now() / 1000) + 3600
    };
    const tenants = [
        { id: "default", name: "Provider", subdomain: "default", contactEmail: "", status: "active", source: "bootstrap", provider: true, userCount: 5 }
    ];
    const ROLES = [
        { name: "Viewer", scopes: ["Display"] },
        { name: "Technician", scopes: ["Display", "Edit"] },
        { name: "MaintenancePlanner", scopes: ["Display", "Edit"] },
        { name: "MaintenanceSupervisor", scopes: ["Display", "Edit", "Approve"] },
        { name: "Administrator", scopes: ["Display", "Edit", "Approve", "Admin"] },
        { name: "PlatformAdministrator", scopes: ["Display", "Edit", "Approve", "Admin", "Platform"] }
    ];
    const today = () => new Date().toISOString().slice(0, 10);
    const newId = (prefix) => prefix + "-" + Math.random().toString(16).slice(2, 10).toUpperCase();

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
            if (segments[1] === "config") {
                return { mode: "local", localLogin: true, languages: languages.keys(), storage: "mock", multiTenant: true, providerTenant: "default" };
            }
            if (segments[1] === "login" || segments[1] === "refresh" || segments[1] === "password") {
                return { access_token: "mock", token_type: "Bearer", expires_in: 3600, expires_at: user.expiresAt, user: user };
            }
            if (segments[1] === "me") return user;
            if (segments[1] === "profile") {
                if (method !== "GET") Object.assign(user, body || {});
                return Object.assign({ editable: true, email: "", language: "en", lastLoginAt: new Date().toISOString() }, user);
            }
            return null;
        }
        if (segments[0] === "iam") {
            if (segments[1] === "roles") return { resources: ROLES };
            if (segments[1] === "users") return { count: 1, resources: [Object.assign({ active: true, locked: false, language: "en" }, user)] };
            return { count: 0, resources: [] };
        }
        if (segments[0] === "platform" && segments[1] === "tenants") {
            const index = tenants.findIndex((t) => t.id === segments[2]);
            if (method === "GET") return segments[2] ? tenants[index] : { count: tenants.length, resources: tenants };
            if (method === "POST") {
                const created = { id: body.id, name: body.name, subdomain: body.subdomain || body.id, contactEmail: body.contactEmail || "",
                    status: "active", source: "manual", provider: false, userCount: 1, createdAt: new Date().toISOString() };
                tenants.push(created);
                return created;
            }
            if (method === "PUT" || method === "PATCH") return Object.assign(tenants[index], body);
            if (method === "DELETE") tenants.splice(index, 1);
            return null;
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
            // exceptions, maintenance figures, orders and plans due: snapshot of the demo data
            const snapshot = await (await fetch(root + "mockdata/overview.json")).json();
            return Object.assign({ tiles: tiles, generatedAt: new Date().toISOString() }, snapshot);
        }
        if (segments[1] === "notifications") {
            const snapshot = await (await fetch(root + "mockdata/overview.json")).json();
            const catalog = await new Promise((resolve) => sap.ui.require(["uim/eam/model/attention"], resolve));
            const items = catalog.filter((a) => a.type !== "Information" && snapshot.alerts[a.key] > 0).map((a) => ({
                key: a.key, count: snapshot.alerts[a.key], severity: a.type, icon: a.icon, entitySet: a.set, status: a.status || "" }));
            return { total: items.reduce((n, i) => n + i.count, 0), items: items, generatedAt: new Date().toISOString() };
        }
        if (segments[1] === "search") {
            const q = (params.get("q") || "").toLowerCase();
            const top = Number(params.get("top")) || 5;
            const meta = await (await fetch(root + "metadata.json")).json();
            const groups = [];
            for (const m of meta.entitySets) {
                const hits = (await load(m.entitySet)).filter((i) => JSON.stringify(i).toLowerCase().indexOf(q) >= 0);
                if (hits.length) {
                    groups.push({ entitySet: m.entitySet, icon: m.icon, total: hits.length, items: hits.slice(0, top).map((i) => ({
                        id: i.id, status: i.status || "",
                        title: [i.orderNumber || i.notificationNumber || i.planNumber || i.equipmentNumber || i.locationLabel || i.workCenterCode || i.materialNumber || i.id, i.name].filter(Boolean).join(" \u00b7 ") })) });
                }
            }
            return { query: q, total: groups.reduce((n, g) => n + g.total, 0), groups: groups };
        }
        if (segments[1] === "equipment" && segments[3] === "history") {
            const e = (await load("equipment")).find((x) => x.id === segments[2]) || {};
            const orders = (await load("maintenance-orders")).filter((o) => o.equipmentId === e.id);
            const notifications = (await load("maintenance-notifications")).filter((n) => n.equipmentId === e.id);
            const items = (await load("maintenance-items")).filter((i) => i.equipmentId === e.id);
            const plans = (await load("maintenance-plans")).filter((p) => items.some((i) => i.maintenancePlanId === p.id));
            const repairs = notifications.filter((n) => n.breakdown && n.malfunctionStart && n.malfunctionEnd)
                .map((n) => (new Date(n.malfunctionEnd) - new Date(n.malfunctionStart)) / 3600000);
            const cost = orders.filter((o) => ["completed", "closed"].indexOf(o.status) >= 0 && (o.actualEndDate || "").slice(0, 4) === today().slice(0, 4))
                .reduce((n, o) => n + (o.actualCost || 0), 0);
            return { equipmentId: e.id, equipmentNumber: e.equipmentNumber, name: e.name, status: e.status, criticality: e.criticality,
                openOrders: orders.filter((o) => ["created", "released", "inProgress"].indexOf(o.status) >= 0).length,
                openNotifications: notifications.filter((n) => ["outstanding", "inProcess", "postponed"].indexOf(n.status) >= 0).length,
                breakdowns: notifications.filter((n) => n.breakdown).length,
                mttrHours: repairs.length ? Math.round(10 * repairs.reduce((a, b) => a + b, 0) / repairs.length) / 10 : 0,
                costYtd: cost ? [{ currency: "EUR", value: cost }] : [],
                warrantyActive: !!e.warrantyEndDate && e.warrantyEndDate >= today(),
                orders: orders, notifications: notifications, spareParts: (await load("material-boms")).filter((b) => b.equipmentId === e.id),
                plans: plans.map((p) => ({ id: p.id, planNumber: p.planNumber, name: p.name, cycleLength: p.cycleLength, cycleUnit: p.cycleUnit,
                    nextDueDate: p.nextDueDate, status: p.status })) };
        }
        if (segments[1] === "maintenance-notifications" && segments[3] === "order") {
            const n = (await load("maintenance-notifications")).find((x) => x.id === segments[2]);
            const equipment = (await load("equipment")).find((x) => x.id === n.equipmentId) || {};
            const orders = await load("maintenance-orders");
            const order = Object.assign({ id: newId("MO"), orderType: n.breakdown ? "emergency" : "corrective", priority: n.priority,
                name: n.name, description: n.description || "", equipmentId: n.equipmentId || "", functionalLocationId: n.functionalLocationId || "",
                workCenterId: equipment.workCenterId || "", notificationId: n.id, plannedStartDate: n.requiredStartDate || today(),
                plannedEndDate: n.requiredEndDate || today(), plannedHours: 0, actualHours: 0, estimatedCost: 0, actualCost: 0, currency: "EUR",
                status: "created", createdAt: new Date().toISOString(), createdBy: "admin" }, body || {});
            order.orderNumber = order.orderNumber || order.id;
            orders.push(order);
            Object.assign(n, { status: "inProcess", orderId: order.id });
            return order;
        }
        if (segments[1] === "maintenance-plans" && (segments[2] === "schedule" || segments[3] === "schedule")) {
            const plans = (await load("maintenance-plans")).filter((p) => segments[2] === "schedule" ? p.status === "active" && p.nextDueDate && p.nextDueDate <= today() : p.id === segments[2]);
            const orders = await load("maintenance-orders");
            const created = [];
            for (const plan of plans) {
                (await load("maintenance-items")).filter((i) => i.maintenancePlanId === plan.id && i.status === "active").forEach((i) => {
                    const id = newId("MO");
                    const order = { id: id, orderNumber: id, name: plan.name + " \u00b7 " + i.name, orderType: i.orderType, priority: i.priority,
                        equipmentId: i.equipmentId, functionalLocationId: i.functionalLocationId, workCenterId: i.workCenterId,
                        maintenancePlanId: plan.id, plannedStartDate: plan.nextDueDate || today(), plannedHours: i.plannedHours, status: "created" };
                    orders.push(order);
                    created.push(order);
                });
                plan.lastCallDate = plan.nextDueDate;
                plan.callCount = (plan.callCount || 0) + 1;
            }
            return segments[2] === "schedule" ? { plans: plans.length, orders: created.map((o) => o.id) } : created;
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
            const created = Object.assign({ id: newId(set.split("-").map((w) => w[0]).join("").toUpperCase()), createdAt: new Date().toISOString(), createdBy: "admin" }, body);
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
