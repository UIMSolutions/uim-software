/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.infrastructure.configuration.seed;

import std.file : exists, readText;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json, parseJsonString;
import uim.platform.defense.application.dtos.entity_json : applyJson;
import uim.platform.defense.domain;
import uim.platform.defense.infrastructure.container : Container;
import uim.platform.defense.infrastructure.security.random : randomPassword;

@safe:

/// Creates the bootstrap administrator (and optional demo users) when the IAM is empty.
void bootstrapIdentities(Container c) {
    if (c.config.auth.mode != "local" || c.users.countAll() > 0)
        return;

    auto password = c.config.auth.adminPassword;
    bool generated;
    if (!password.length) {
        password = randomPassword(16);
        generated = true;
    }
    createUser(c, c.config.auth.adminUsername, "Administrator", ["Administrator"], password, generated);
    if (generated)
        logWarn("Bootstrap administrator '%s' created with generated password: %s  (set DEFENSE_ADMIN_PASSWORD to choose one)",
            c.config.auth.adminUsername, password);
    else
        logInfo("Bootstrap administrator '%s' created", c.config.auth.adminUsername);

    if (c.config.auth.demoPassword.length) {
        createUser(c, "planner", "Mission Planner", ["Planner"], c.config.auth.demoPassword);
        createUser(c, "approver", "Logistics Approver", ["Approver"], c.config.auth.demoPassword);
        createUser(c, "viewer", "Operations Viewer", ["Viewer"], c.config.auth.demoPassword);
        logInfo("Demo users planner / approver / viewer created");
    }
}

private void createUser(Container c, string username, string displayName, string[] roles, string password,
        bool mustChangePassword = false) {
    User u;
    u.id = c.ids.next("users");
    u.tenantId = defaultTenant;
    u.username = username;
    u.displayName = displayName;
    u.roles = roles;
    u.passwordHash = c.hasher.hash(password);
    u.mustChangePassword = mustChangePassword;
    u.createdBy = "system";
    u.createdAt = c.clock.nowIso();
    u.modifiedBy = u.createdBy;
    u.modifiedAt = u.createdAt;
    u.passwordChangedAt = u.createdAt;
    c.users.save(u);
}

/// Loads demo business data (data/seed/demo.json) into empty collections of the default tenant.
void seedDemoData(Container c, string file = "data/seed/demo.json") @trusted {
    if (!c.config.seedDemoData || !exists(file))
        return;
    auto data = parseJsonString(readText(file));
    size_t total;
    static foreach (T; BusinessEntities) {{
        auto repo = c.repository!T;
        if (repo.countAll() == 0 && T.entitySet in data) {
            foreach (record; data[T.entitySet].byValue) {
                T item;
                applyJson(item, record, true);
                item.tenantId = defaultTenant;
                if (!item.createdAt.length) item.createdAt = c.clock.nowIso();
                if (!item.createdBy.length) item.createdBy = "seed";
                item.modifiedAt = item.createdAt;
                item.modifiedBy = item.createdBy;
                repo.save(item);
                total++;
            }
        }
    }}
    if (total)
        logInfo("Seeded %s demo records from %s", total, file);
}
