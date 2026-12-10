sap.ui.define([], function () {
    "use strict";

    /**
     * Minimal in-browser mock of the REST API for standalone UI development (index.html?mock=true).
     * Data comes from localService/ (a snapshot of the demo tenant); changes live in memory until reload.
     */
    const root = sap.ui.require.toUrl("uim/siem/localService/");
    const cache = {};
    const now = () => new Date().toISOString();
    const user = {
        id: "USR-MOCK", username: "admin", displayName: "Mock Administrator", tenantId: "default", tenantName: "Provider SOC", provider: true,
        roles: ["Administrator", "PlatformOperator"], scopes: ["Display", "Edit", "Respond", "Engineer", "Approve", "Admin", "TenantAdmin"],
        expiresAt: Math.floor(Date.now() / 1000) + 3600
    };
    const roles = [
        { id: "Viewer", name: "Viewer", scopes: ["Display"], builtIn: true, userCount: 0, description: "" },
        { id: "SecurityAnalyst", name: "SecurityAnalyst", scopes: ["Display", "Edit"], builtIn: true, userCount: 0, description: "" },
        { id: "IncidentResponder", name: "IncidentResponder", scopes: ["Display", "Edit", "Respond"], builtIn: true, userCount: 0, description: "" },
        { id: "DetectionEngineer", name: "DetectionEngineer", scopes: ["Display", "Edit", "Engineer"], builtIn: true, userCount: 0, description: "" },
        { id: "SocManager", name: "SocManager", scopes: ["Display", "Edit", "Respond", "Engineer", "Approve"], builtIn: true, userCount: 0, description: "" },
        { id: "Administrator", name: "Administrator", scopes: ["Display", "Edit", "Respond", "Engineer", "Approve", "Admin"], builtIn: true, userCount: 1, description: "" },
        { id: "PlatformOperator", name: "PlatformOperator", scopes: ["Display", "TenantAdmin"], builtIn: true, userCount: 1, description: "" }
    ];
    const scopes = ["Display", "Edit", "Respond", "Engineer", "Approve", "Admin"].map((s) => ({ name: s, grantable: true }))
        .concat([{ name: "TenantAdmin", grantable: false }]);
    const tenants = [
        { id: "default", name: "Provider SOC", status: "active", provider: true, userCount: 1, documentCount: 40, maxUsers: 0, retentionDays: 90, contactEmail: "", description: "" },
        { id: "acme", name: "ACME Corp SOC", status: "active", provider: false, userCount: 2, documentCount: 6, maxUsers: 25, retentionDays: 90, contactEmail: "soc@acme.example", description: "" }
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
        return [i.incidentNumber || i.alertNumber || i.ruleCode || i.assetTag || i.value || "", i.title || i.name || i.message || ""]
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
        if (segments[1] === "incidents" && segments[3] === "timeline") {
            const incident = (await load("incidents")).find((i) => i.id === segments[2]) || {};
            const alerts = (await load("alerts")).filter((a) => a.incidentId === incident.id);
            const entries = [{ time: incident.detectedAt || incident.createdAt, kind: "incidentDetected", title: incident.title, severity: incident.severity, entitySet: "incidents", id: incident.id, actor: incident.createdBy }]
                .concat(alerts.map((a) => ({ time: a.firstSeenAt, kind: "alertRaised", title: a.alertNumber + " · " + a.title, severity: a.severity, entitySet: "alerts", id: a.id, actor: "system" })));
            return { incident: incident, alerts: alerts, eventCount: 0, entries: entries };
        }
        if (segments[1] === "assets" && segments[3] === "risk") {
            const alerts = (await load("alerts")).filter((a) => a.assetId === segments[2] && ["open", "acknowledged", "investigating", "escalated"].indexOf(a.status) >= 0);
            return { assetId: segments[2], riskScore: alerts.reduce((m, a) => Math.max(m, a.riskScore || 0), 0), openAlerts: alerts.length,
                activeIncidents: 0, eventsLast24h: (await load("security-events")).filter((e) => e.assetId === segments[2]).length, lastSeenAt: now(), alerts: alerts };
        }
        if (segments[1] === "threat-indicators" && segments[3] === "sightings") {
            const indicator = (await load("threat-indicators")).find((i) => i.id === segments[2]) || {};
            const events = (await load("security-events")).filter((e) => indicator.value && (e.matchedIndicators || "").indexOf(indicator.value) >= 0);
            return { indicatorId: indicator.id, events: events };
        }
        if (segments[1] === "correlation-rules" && segments[3] === "test") {
            const rule = (await load("correlation-rules")).find((r) => r.id === segments[2]) || {};
            const events = (await load("security-events")).filter((e) => rule.ruleCode && (e.matchedRules || "").indexOf(rule.ruleCode) >= 0);
            return { ruleId: segments[2], lookbackMinutes: 1440, evaluated: (await load("security-events")).length, matched: events.length, alerts: events.length ? 1 : 0,
                groups: [], samples: events.slice(0, 20).map((e) => ({ id: e.id, timestamp: e.timestamp, message: e.message, groupKey: e.sourceIp })) };
        }
        if (segments[1] === "alerts" && segments[3] === "assign") {
            const alert = (await load("alerts")).find((a) => a.id === segments[2]);
            return Object.assign(alert, { assignedTo: (body && body.assignee) || user.username, status: alert.status === "open" ? "acknowledged" : alert.status });
        }
        if (segments[1] === "alerts" && segments[2] === "escalate") {
            const incidents = await load("incidents");
            const alerts = (await load("alerts")).filter((a) => body.alertIds.indexOf(a.id) >= 0);
            const incident = body.incidentId ? incidents.find((i) => i.id === body.incidentId) : {
                id: "INC-MOCK" + (incidents.length + 1), incidentNumber: "INC-" + String(incidents.length + 1).padStart(4, "0"),
                title: body.title || alerts[0].title, category: body.category || "other", summary: body.summary || "",
                severity: alerts[0].severity, status: "open", detectedAt: now(), createdAt: now(), createdBy: user.username
            };
            if (!body.incidentId) incidents.push(incident);
            alerts.forEach((a) => Object.assign(a, { status: "escalated", incidentId: incident.id }));
            return incident;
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
