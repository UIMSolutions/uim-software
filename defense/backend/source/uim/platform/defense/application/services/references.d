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
