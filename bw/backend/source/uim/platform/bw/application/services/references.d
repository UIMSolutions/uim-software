/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.application.services.references;

import std.conv : to;
import std.traits : FieldNameTuple, getUDAs, hasUDA;
import uim.platform.bw.domain;

@safe:

alias ExistsCheck = bool delegate(TenantId tenantId, string id) @safe;
alias StatusLookup = string delegate(TenantId tenantId, string id) @safe;
alias LabelLookup = string delegate(TenantId tenantId, string id) @safe;

/// One object that references another one through a @Ref field (where-used list, lineage).
struct Usage {
    string entitySet;     /// set of the referencing object
    string id;
    string label;
    string status;
    string field;         /// @Ref field of the referencing object
}

alias UsageFinder = Usage[] delegate(TenantId tenantId, string id) @safe;

/// Outgoing references of a stored object (lineage).
alias OutgoingLookup = Reference[] delegate(TenantId tenantId, string id) @safe;

/// Resolves @Ref annotations across entity sets of one tenant: existence (integrity check), status of the referenced
/// object (activation checks), labels and the where-used index (delete guard, lineage).
class ReferenceRegistry {
    private ExistsCheck[string] checks;
    private StatusLookup[string] statuses;
    private LabelLookup[string] labels;
    private UsageFinder[][string] finders;
    private OutgoingLookup[string] outgoing;

    void register(string entitySet, ExistsCheck check) {
        checks[entitySet] = check;
    }

    /// Registers the status and label lookup of an entity set (composition root).
    void registerLookup(string entitySet, StatusLookup status, LabelLookup label) {
        statuses[entitySet] = status;
        labels[entitySet] = label;
    }

    /// Registers a where-used finder: objects of some set that reference objects of `targetSet`.
    void registerUsage(string targetSet, UsageFinder finder) {
        finders[targetSet] ~= finder;
    }

    /// Registers the outgoing references of the objects of an entity set (composition root).
    void registerOutgoing(string entitySet, OutgoingLookup lookup) {
        outgoing[entitySet] = lookup;
    }

    /// True if the entity set is registered.
    bool knows(string entitySet) const {
        return (entitySet in checks) !is null;
    }

    /// References of a stored object to other objects.
    Reference[] referencesFrom(string entitySet, TenantId tenantId, string id) {
        auto lookup = entitySet in outgoing;
        return lookup is null ? null : (*lookup)(tenantId, id);
    }

    bool exists(string entitySet, TenantId tenantId, string id) {
        auto check = entitySet in checks;
        return check is null || (*check)(tenantId, id);
    }

    /// Status of a referenced object; "" if the set has no status or the object does not exist.
    string statusOf(string entitySet, TenantId tenantId, string id) {
        auto lookup = entitySet in statuses;
        return lookup is null ? "" : (*lookup)(tenantId, id);
    }

    /// Label of a referenced object; its id if unknown.
    string labelOf(string entitySet, TenantId tenantId, string id) {
        auto lookup = entitySet in labels;
        auto label = lookup is null ? "" : (*lookup)(tenantId, id);
        return label.length ? label : id;
    }

    /// Objects that reference the given object.
    Usage[] usages(string entitySet, TenantId tenantId, string id) {
        Usage[] result;
        if (auto list = entitySet in finders)
            foreach (finder; *list)
                result ~= finder(tenantId, id);
        return result;
    }
}

/// Outgoing references of an object: (field, entity set, id) of every filled @Ref field.
struct Reference {
    string field;
    string entitySet;
    string id;
}

Reference[] referencesOf(T)(const ref T item) if (isEntity!T) {
    Reference[] refs;
    static foreach (name; FieldNameTuple!T) {{
        static if (hasUDA!(__traits(getMember, T, name), Ref)) {
            enum set = getUDAs!(__traits(getMember, T, name), Ref)[0].entitySet;
            auto value = __traits(getMember, item, name);
            if (value.length)
                refs ~= Reference(name, set, value);
        }
    }}
    return refs;
}

unittest {
    auto registry = new ReferenceRegistry;
    registry.register("adsos", (TenantId t, string id) @safe => t == "t1" && id == "A1");
    registry.registerLookup("adsos", (TenantId t, string id) @safe => id == "A1" ? "active" : "",
        (TenantId t, string id) @safe => id == "A1" ? "ZSALES" : "");
    registry.registerUsage("adsos", (TenantId t, string id) @safe =>
        id == "A1" ? [Usage("transformations", "T1", "ZTR", "draft", "targetId")] : null);
    assert(registry.exists("adsos", "t1", "A1") && !registry.exists("adsos", "t2", "A1"));
    assert(registry.exists("unknown", "t1", "x"));
    assert(registry.statusOf("adsos", "t1", "A1") == "active" && registry.statusOf("queries", "t1", "Q") == "");
    assert(registry.labelOf("adsos", "t1", "A1") == "ZSALES" && registry.labelOf("adsos", "t1", "A9") == "A9");
    assert(registry.usages("adsos", "t1", "A1").length == 1 && !registry.usages("adsos", "t1", "A2").length);

    Transformation tr;
    tr.sourceId = "DS1";
    tr.targetId = "A1";
    auto refs = referencesOf(tr);
    assert(refs.length == 2 && refs[0] == Reference("sourceId", "data-sources", "DS1"));
}
