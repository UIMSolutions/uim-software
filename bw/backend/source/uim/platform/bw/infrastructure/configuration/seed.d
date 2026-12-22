/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.infrastructure.configuration.seed;

import std.conv : to;
import std.file : exists, readText;
import std.string : startsWith;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json, parseJsonString;
import uim.platform.bw.application.dtos.entity_json : applyJson;
import uim.platform.bw.application.usecases.warehouse_operations : WarehouseOperationsUseCase;
import uim.platform.bw.domain;
import uim.platform.bw.infrastructure.container : Container;
import uim.platform.bw.infrastructure.security.random : randomPassword;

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
        logWarn("Bootstrap administrator '%s' (tenant '%s') created with generated password: %s  (set BW_ADMIN_PASSWORD to choose one)",
            c.config.auth.adminUsername, provider, password);
    else
        logInfo("Bootstrap administrator '%s' (tenant '%s') created", c.config.auth.adminUsername, provider);
    if (c.config.auth.demoPassword.length) {
        immutable demo = c.config.auth.demoPassword;
        createUser(c, provider, "modeler", "Mara Modeler", ["Modeler"], demo);
        createUser(c, provider, "engineer", "Erik Data Engineer", ["DataEngineer"], demo);
        createUser(c, provider, "analyst", "Alex Analyst", ["Analyst"], demo);
        createUser(c, provider, "planner", "Paula Planner", ["Planner"], demo);
        createUser(c, provider, "architect", "Ben BW Architect", ["BwArchitect"], demo);
        createUser(c, provider, "viewer", "Victor Auditor (read only)", ["Viewer"], demo);
        logInfo("Demo users modeler / engineer / analyst / planner / architect / viewer created in tenant '%s'", provider);
        if (c.config.tenancy.demoTenant && provider != "acme") {
            Tenant t = c.tenants.ensure("acme", "ACME Corp Analytics");
            t.contactEmail = "bw@acme.example";
            t.maxUsers = 25;
            c.tenantRepository.save(t);
            createUser(c, "acme", "admin", "ACME Administrator", ["Administrator"], demo);
            createUser(c, "acme", "analyst", "ACME Analyst", ["Analyst"], demo);
            logInfo("Demo tenant 'acme' with users admin / analyst created");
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
/// ({"default": {"info-objects": [...], ...}, "acme": {...}}); values "now", "now-45m", "now+2h", "now-3d" are
/// resolved relative to the start time. The warehouse model is stored as it is; afterwards the active process
/// chains run once and the listed queries ("executeQueries": [{ "id": ..., "variables": {...} }]) are executed,
/// so the run monitor, the launchpad and the notifications start with real data.
void seedDemoData(Container c, string file = "data/seed/demo.json") @trusted {
    if (!c.config.seedDemoData || !exists(file))
        return;
    auto data = parseJsonString(readText(file));
    size_t total, runs;
    foreach (string tenantKey, tenantData; data) {
        immutable tenant = tenantKey == "default" ? c.config.tenancy.providerTenant : tenantKey;
        if (!c.tenantDirectory.exists(tenant)) continue;
        bool seeded;
        static foreach (T; BusinessEntities) {{
            auto repo = c.repository!T;
            if (repo.findAll(tenant).length == 0 && T.entitySet in tenantData) {
                foreach (record; tenantData[T.entitySet].byValue) {
                    T item;
                    applyJson(item, resolveTimes(record, c.clock.nowUnix(), c), true);
                    item.tenantId = tenant;
                    if (!item.createdAt.length) item.createdAt = c.clock.nowIso();
                    if (!item.createdBy.length) item.createdBy = "seed";
                    if (!item.modifiedAt.length) item.modifiedAt = item.createdAt;
                    if (!item.modifiedBy.length) item.modifiedBy = item.createdBy;
                    static if (__traits(hasMember, T, "activatedAt"))
                        if (item.status == ObjectStatus.active && !item.activatedAt.length) {
                            item.activatedAt = item.createdAt;
                            item.activatedBy = item.createdBy;
                        }
                    static if (is(T == ProcessChain))
                        if (item.schedule != ScheduleType.manual && item.status == ObjectStatus.active) {
                            immutable next = nextRunAfter(item.schedule, item.startTime, c.clock.nowUnix());
                            if (next != long.min) item.nextRunAt = c.clock.iso(next);
                        }
                    repo.save(item);
                    total++;
                    seeded = true;
                }
            }
        }}
        if (!seeded) continue;

        auto system = WarehouseOperationsUseCase.systemPrincipal(tenant);
        foreach (chain; c.repoProcessChain.findAll(tenant)) {
            if (chain.status != ObjectStatus.active) continue;
            try {
                c.operations.runChain(system, chain.id);
                runs++;
            } catch (BwException e) {
                logWarn("Seed: chain %s of tenant %s did not run: %s", chain.technicalName, tenant, e.messageKey);
            }
        }
        if (auto executions = "executeQueries" in tenantData)
            foreach (x; (*executions).byValue) {
                try {
                    c.operations.executeQuery(system, x["id"].get!string, x);
                    runs++;
                } catch (Exception e) {
                    logWarn("Seed: query %s of tenant %s not executed: %s", x["id"].toString, tenant, e.msg);
                }
            }
    }
    if (total || runs)
        logInfo("Seeded %s demo records and %s run(s) from %s", total, runs, file);
}

/// Replaces relative time expressions ("now", "now-90m", "now+4h", "now-2d") by ISO-8601 timestamps and
/// "today", "today+10d" by ISO dates.
private Json resolveTimes(Json record, long nowUnix, Container c) @trusted {
    if (record.type != Json.Type.object) return record;
    auto copy = Json.emptyObject;
    foreach (string key, value; record) {
        if (value.type == Json.Type.string && value.get!string.startsWith("today")) {
            // "today", "today+10d": dates (yyyy-mm-dd) of date fields
            auto offset = relativeSeconds("now" ~ value.get!string[5 .. $]);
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
