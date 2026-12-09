sap.ui.define([], function () {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/; changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/siem/localService/");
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
            if (segments[1] === "config") return { mode: "local", localLogin: true, languages: ["en", "de"], storage: "mock" };
            if (segments[1] === "login" || segments[1] === "refresh") {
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
            if (segments[1] === "roles") return { resources: [{ name: "Viewer", scopes: ["Display"] }, { name: "WarehouseClerk", scopes: ["Display", "Edit"] }, { name: "Buyer", scopes: ["Display", "Edit"] }, { name: "PurchasingManager", scopes: ["Display", "Edit", "Approve"] }, { name: "Administrator", scopes: ["Display", "Edit", "Approve", "Admin"] }] };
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
            // exceptions, procurement figures, deliveries due and reorder list: snapshot of the demo data
            const snapshot = await (await fetch(root + "mockdata/overview.json")).json();
            return Object.assign({ tiles: tiles, generatedAt: new Date().toISOString() }, snapshot);
        }
        if (segments[1] === "notifications") {
            const snapshot = await (await fetch(root + "mockdata/overview.json")).json();
            const catalog = await new Promise((resolve) => sap.ui.require(["uim/siem/model/attention"], resolve));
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
                        title: [i.orderNumber || i.requisitionNumber || i.documentNumber || i.materialNumber || i.vendorNumber || i.plantCode || i.storageLocationCode || i.id, i.name].filter(Boolean).join(" \u00b7 ") })) });
                }
            }
            return { query: q, total: groups.reduce((n, g) => n + g.total, 0), groups: groups };
        }
        if (segments[1] === "materials" && segments[3] === "stock") {
            const material = (await load("materials")).find((m) => m.id === segments[2]) || {};
            const stock = (await load("stock-items")).filter((s) => s.materialId === material.id);
            const sum = (f) => stock.reduce((n, s) => n + (s[f] || 0), 0);
            const open = (await load("purchase-orders")).filter((o) => o.materialId === material.id && ["created", "released", "partiallyReceived"].indexOf(o.status) >= 0)
                .reduce((n, o) => n + Math.max(0, o.quantity - (o.receivedQuantity || 0)), 0);
            const unrestricted = sum("unrestrictedQuantity");
            const total = unrestricted + sum("qualityInspectionQuantity") + sum("blockedQuantity");
            return { materialId: material.id, materialNumber: material.materialNumber, name: material.name, unit: material.baseUnit,
                unrestrictedQuantity: unrestricted, qualityInspectionQuantity: sum("qualityInspectionQuantity"), blockedQuantity: sum("blockedQuantity"),
                totalQuantity: total, openOrderQuantity: open, reorderPoint: material.reorderPoint, safetyStock: material.safetyStock,
                belowReorderPoint: material.reorderPoint > 0 && unrestricted < material.reorderPoint,
                stockValue: total * (material.standardPrice || 0), currency: material.currency,
                locations: stock.map((s) => ({ stockItemId: s.id, plantId: s.plantId, storageLocationId: s.storageLocationId, storageLocation: s.storageLocationId,
                    unrestrictedQuantity: s.unrestrictedQuantity, qualityInspectionQuantity: s.qualityInspectionQuantity, blockedQuantity: s.blockedQuantity,
                    lastMovementAt: s.lastMovementAt })) };
        }
        if (segments[1] === "purchase-requisitions" && segments[3] === "convert") {
            const requisition = (await load("purchase-requisitions")).find((r) => r.id === segments[2]);
            const orders = await load("purchase-orders");
            const order = { id: "PO-MOCK" + (orders.length + 1), orderNumber: String(4500000100 + orders.length), status: "created",
                vendorId: (body && body.vendorId) || requisition.desiredVendorId, materialId: requisition.materialId, plantId: requisition.plantId,
                storageLocationId: requisition.storageLocationId, quantity: requisition.quantity, unit: requisition.unit, receivedQuantity: 0,
                netPrice: 0, netValue: 0, currency: "EUR", deliveryDate: requisition.requiredDate, requisitionId: requisition.id };
            orders.push(order);
            Object.assign(requisition, { status: "converted", purchaseOrderId: order.id });
            return order;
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
