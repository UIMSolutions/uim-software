/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.infrastructure.configuration.seed;

import std.conv : to;
import std.file : exists, readText;
import std.string : startsWith;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json, parseJsonString;
import uim.platform.gtt.application.dtos.entity_json : applyJson;
import uim.platform.gtt.domain;
import uim.platform.gtt.infrastructure.container : Container;
import uim.platform.gtt.infrastructure.security.random : randomPassword;

@safe:

/// Registers the provider tenant and creates its bootstrap administrator (and optional demo users) when the
/// IAM is empty. The administrator also operates the platform (PlatformOperator).
void bootstrapIdentities(Container c) {
    immutable provider = c.config.tenancy.providerTenant;
    c.tenants.ensure(provider, c.config.tenancy.providerName);
    if (c.config.auth.mode != "local" || c.users.countAll() > 0)
        return;
    auto password = c.config.auth.adminPassword;
    bool generated;
    if (!password.length) {
        password = randomPassword(16);
        generated = true;
    }
    createUser(c, provider, c.config.auth.adminUsername, "Administrator", ["Administrator", "PlatformOperator"], password);
    if (generated)
        logWarn("Bootstrap administrator '%s' (tenant '%s') created with generated password: %s  (set GTT_ADMIN_PASSWORD to choose one)",
            c.config.auth.adminUsername, provider, password);
    else
        logInfo("Bootstrap administrator '%s' (tenant '%s') created", c.config.auth.adminUsername, provider);
    if (c.config.auth.demoPassword.length) {
        immutable demo = c.config.auth.demoPassword;
        createUser(c, provider, "carrier", "Carla Carrier (events)", ["EventReporter"], demo);
        createUser(c, provider, "specialist", "Tom Tracking Specialist", ["TrackingSpecialist"], demo);
        createUser(c, provider, "designer", "Dana Model Designer", ["ModelDesigner"], demo);
        createUser(c, provider, "manager", "Max Control Tower Manager", ["ControlTowerManager"], demo);
        createUser(c, provider, "viewer", "Vera Viewer (read only)", ["Viewer"], demo);
        logInfo("Demo users carrier / specialist / designer / manager / viewer created in tenant '%s'", provider);
        if (c.config.tenancy.demoTenant && provider != "acme") {
            Tenant t = c.tenants.ensure("acme", "ACME Logistics");
            t.contactEmail = "logistics@acme.example";
            t.maxUsers = 25;
            c.tenantRepository.save(t);
            createUser(c, "acme", "admin", "ACME Administrator", ["Administrator"], demo);
            createUser(c, "acme", "specialist", "ACME Tracking Specialist", ["TrackingSpecialist"], demo);
            logInfo("Demo tenant 'acme' with users admin / specialist created");
        }
    }
}

private void createUser(Container c, TenantId tenant, string username, string displayName, string[] roles, string password) {
    User u;
    u.id = c.ids.next("users");
    u.tenantId = tenant;
    u.username = username;
    u.displayName = displayName;
    u.roles = roles;
    u.passwordHash = c.hasher.hash(password);
    u.createdBy = systemActor;
    u.createdAt = c.clock.nowIso();
    u.modifiedBy = u.createdBy;
    u.modifiedAt = u.createdAt;
    u.passwordChangedAt = u.createdAt;
    c.users.save(u);
}

/// Loads demo data (data/seed/demo.json) into empty collections. Every top-level key is a tenant
/// ({"default": {"locations": [...], ...}, "acme": {...}}); values "now", "now-45m", "now+2h", "now-3d" are
/// resolved relative to the start time ("today-3d" gives a plain date). Documents are stored as they are; the
/// tracking events run through the correlation, so they move the documents and processes and raise notifications.
void seedDemoData(Container c, string file = "data/seed/demo.json") @trusted {
    if (!c.config.seedDemoData || !exists(file))
        return;
    auto data = parseJsonString(readText(file));
    immutable now = c.clock.nowUnix();
    size_t total, events;
    foreach (string tenantKey, tenantData; data) {
        immutable tenant = tenantKey == "default" ? c.config.tenancy.providerTenant : tenantKey;
        if (!c.tenantDirectory.exists(tenant)) continue;
        static foreach (T; BusinessEntities) {{
            static if (!is(T == TrackingEvent)) {
                auto repo = c.repository!T;
                if (repo.findAll(tenant).length == 0 && T.entitySet in tenantData) {
                    foreach (record; tenantData[T.entitySet].byValue) {
                        T item;
                        foreach (e; applyJson(item, resolveTimes(record, now, c), true))
                            logWarn("Seed: %s %s of tenant %s: %s", T.entitySet, record["id"], tenant, e.field);
                        item.tenantId = tenant;
                        if (!item.createdAt.length) item.createdAt = c.clock.nowIso();
                        if (!item.createdBy.length) item.createdBy = "seed";
                        if (!item.modifiedAt.length) item.modifiedAt = item.createdAt;
                        if (!item.modifiedBy.length) item.modifiedBy = item.createdBy;
                        repo.save(item);
                        total++;
                    }
                }
            }
        }}
        if (c.repoTrackingEvent.findAll(tenant).length == 0 && TrackingEvent.entitySet in tenantData) {
            auto batch = Json.emptyArray;
            foreach (record; tenantData[TrackingEvent.entitySet].byValue)
                batch ~= resolveTimes(record, now, c);
            const actor = systemPrincipal(tenant);
            auto result = c.operations.ingest(actor, batch);
            events += result["accepted"].get!long;
            if (result["rejected"].get!long > 0)
                logWarn("Seed: %s demo event(s) of tenant %s rejected: %s", result["rejected"], tenant, result["errors"].toString);
        }
    }
    if (total || events)
        logInfo("Seeded %s demo records and %s tracking events from %s", total, events, file);
}

/// Principal of system postings.
Principal systemPrincipal(TenantId tenant) {
    Principal p;
    p.userId = systemActor;
    p.username = systemActor;
    p.displayName = "System";
    p.tenantId = tenant;
    p.scopes = [Scope.Display, Scope.Report, Scope.Edit, Scope.Model, Scope.Approve];
    return p;
}

/// Replaces relative time expressions ("now", "now-90m", "now+4h", "now-2d") by ISO-8601 timestamps.
private Json resolveTimes(Json record, long nowUnix, Container c) @trusted {
    if (record.type != Json.Type.object) return record;
    auto copy = Json.emptyObject;
    foreach (string key, value; record) {
        if (value.type == Json.Type.string && value.get!string.startsWith("today")) {
            immutable offset = relativeSeconds("now" ~ value.get!string[5 .. $]);
            copy[key] = offset == long.min ? value : Json(c.clock.iso(nowUnix + offset)[0 .. 10]);
        } else if (value.type == Json.Type.string && value.get!string.startsWith("now")) {
            auto offset = relativeSeconds(value.get!string);
            copy[key] = offset == long.min ? value : Json(c.clock.iso(nowUnix + offset));
        } else {
            copy[key] = value;
        }
    }
    return copy;
}

/// Seconds of "now", "now-90m", "now+4h", "now-2d", "now-30s"; long.min if the text is not such an expression.
long relativeSeconds(string s) pure {
    if (s == "now") return 0;
    if (s.length < 5 || (s[3] != '-' && s[3] != '+')) return long.min;
    long value;
    foreach (ch; s[4 .. $ - 1]) {
        if (ch < '0' || ch > '9') return long.min;
        value = value * 10 + (ch - '0');
    }
    long unit;
    switch (s[$ - 1]) {
    case 's': unit = 1; break;
    case 'm': unit = 60; break;
    case 'h': unit = 3600; break;
    case 'd': unit = 86_400; break;
    default: return long.min;
    }
    return (s[3] == '-' ? -1 : 1) * value * unit;
}

unittest {
    assert(relativeSeconds("now") == 0);
    assert(relativeSeconds("now-90m") == -5400);
    assert(relativeSeconds("now+2h") == 7200);
    assert(relativeSeconds("now-3d") == -259_200);
    assert(relativeSeconds("nowhere") == long.min);
    assert(relativeSeconds("now-5x") == long.min);
}
