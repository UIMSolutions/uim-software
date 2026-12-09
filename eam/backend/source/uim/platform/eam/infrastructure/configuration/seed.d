/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.infrastructure.configuration.seed;

import std.file : exists, readText;
import vibe.core.log : logInfo, logWarn;
import vibe.data.json : Json, parseJsonString;
import uim.platform.eam.application.dtos.entity_json : applyJson;
import uim.platform.eam.domain;
import uim.platform.eam.infrastructure.container : Container;
import uim.platform.eam.infrastructure.security.random : randomPassword;

@safe:

/// Registers the provider tenant and creates its bootstrap platform administrator (and optional demo users)
/// when the IAM is empty.
void bootstrapIdentities(Container c) {
    c.tenants.bootstrap(c.config.tenancy.providerName);
    if (c.config.auth.mode != "local" || c.users.countAll() > 0)
        return;

    auto password = c.config.auth.adminPassword;
    bool generated;
    if (!password.length) {
        password = randomPassword(16);
        generated = true;
    }
    createUser(c, c.config.auth.adminUsername, "Platform Administrator", ["PlatformAdministrator"], password);
    if (generated)
        logWarn("Bootstrap administrator '%s' created with generated password: %s  (set EAM_ADMIN_PASSWORD to choose one)",
            c.config.auth.adminUsername, password);
    else
        logInfo("Bootstrap administrator '%s' created", c.config.auth.adminUsername);

    if (c.config.auth.demoPassword.length) {
        createUser(c, "technician", "Field Technician", ["Technician"], c.config.auth.demoPassword);
        createUser(c, "planner", "Maintenance Planner", ["MaintenancePlanner"], c.config.auth.demoPassword);
        createUser(c, "supervisor", "Maintenance Supervisor", ["MaintenanceSupervisor"], c.config.auth.demoPassword);
        createUser(c, "viewer", "Asset Controller (read only)", ["Viewer"], c.config.auth.demoPassword);
        logInfo("Demo users technician / planner / supervisor / viewer created");
    }
}

private void createUser(Container c, string username, string displayName, string[] roles, string password) {
    User u;
    u.id = c.ids.next("users");
    u.tenantId = c.config.tenancy.providerTenant;
    u.username = username;
    u.displayName = displayName;
    u.roles = roles;
    u.passwordHash = c.hasher.hash(password);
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
                item.tenantId = c.config.tenancy.providerTenant;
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
