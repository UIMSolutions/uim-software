/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.application.services.references;

import std.traits : FieldNameTuple, getUDAs, hasUDA;
import uim.platform.asset_strategy_performance.domain;
import uim.platform.asset_strategy_performance.ports;

@safe:

alias ExistsCheck = bool delegate(TenantId tenantId, string id) @safe;

/// Resolves @Ref annotations: checks that referenced objects exist in the same tenant and that objects which
/// are still referenced are not deleted.
class ReferenceRegistry {
    private ExistsCheck[string] checks;

    private struct Usage {
        string entitySet;            /// referencing entity set
        ExistsCheck uses;
    }

    private Usage[][string] usages;  /// by referenced entity set

    /// Registers an entity set as target and all its @Ref fields as usages (composition root).
    void register(T)(IRepository!T repo) if (isEntity!T) {
        checks[T.entitySet] = (TenantId tenant, string id) @safe => repo.exists(tenant, id);
        static foreach (name; FieldNameTuple!T) {
            static if (hasUDA!(__traits(getMember, T, name), Ref))
                addUsage!(T, name)(repo);
        }
    }

    private void addUsage(T, string field)(IRepository!T repo) {
        enum target = getUDAs!(__traits(getMember, T, field), Ref)[0].entitySet;
        usages[target] ~= Usage(T.entitySet, (TenantId tenant, string id) @safe {
            foreach (item; repo.findAll(tenant))
                if (__traits(getMember, item, field) == id) return true;
            return false;
        });
    }

    /// Registers a usage that is not a @Ref field, e.g. a list of keys.
    void registerUsage(string target, string entitySet, ExistsCheck uses) {
        usages[target] ~= Usage(entitySet, uses);
    }

    bool exists(string entitySet, TenantId tenantId, string id) {
        auto check = entitySet in checks;
        return check is null || (*check)(tenantId, id);
    }

    /// First entity set that references the object, or null.
    string usedBy(string entitySet, TenantId tenantId, string id) {
        if (auto list = entitySet in usages)
            foreach (u; *list)
                if (u.uses(tenantId, id)) return u.entitySet;
        return null;
    }
}
