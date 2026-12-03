/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.services.references;

import uim.platform.defense.domain;

@safe:

alias ExistsCheck = bool delegate(TenantId tenantId, string id) @safe;

/// Resolves @Ref annotations: checks that referenced objects exist in the same tenant.
class ReferenceRegistry {
    private ExistsCheck[string] checks;

    void register(string entitySet, ExistsCheck check) {
        checks[entitySet] = check;
    }

    bool exists(string entitySet, TenantId tenantId, string id) {
        auto check = entitySet in checks;
        return check is null || (*check)(tenantId, id);
    }
}
