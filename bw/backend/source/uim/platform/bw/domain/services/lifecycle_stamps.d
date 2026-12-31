/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.services.lifecycle_stamps;

import std.traits : FieldNameTuple, hasUDA;
import uim.platform.bw.domain.entities;
import uim.platform.bw.domain.enumerations;
import uim.platform.bw.domain.types;

@safe:

/// Facts that follow from a change and are recorded by the system, not typed by users:
///
/// * object versions: a business change of an active object makes it `revised` (the active version stays in
///   productive use until the revision is activated again);
/// * activation trail: who activated an object last and when.
///
/// `before` is T.init for new objects.
void applyLifecycleStamps(T)(ref T item, const ref T before, const ref Principal actor, string nowIso) if (isEntity!T) {
    static if (__traits(hasMember, T, "activatedAt")) {
        if (before.id.length && before.status == ObjectStatus.active && item.status == ObjectStatus.active
                && businessChange(before, item))
            item.status = ObjectStatus.revised;
        if (item.status == ObjectStatus.active && (before.status != ObjectStatus.active || !before.id.length)) {
            item.activatedBy = actor.username;
            item.activatedAt = nowIso;
        }
    }
}

/// True if a field that is not system-determined differs.
bool businessChange(T)(const ref T before, const ref T after) if (isEntity!T) {
    static foreach (name; FieldNameTuple!T) {
        static if (!hasUDA!(__traits(getMember, T, name), System) && name != "status") {
            if (__traits(getMember, before, name) != __traits(getMember, after, name))
                return true;
        }
    }
    return false;
}

unittest {
    Principal p;
    p.username = "lead";
    InfoObject before, after;
    before.id = "IO-1";
    before.technicalName = "ZCUSTOMER";
    after = before;
    after.status = ObjectStatus.active;
    applyLifecycleStamps(after, before, p, "2026-12-09T06:00:00Z");
    assert(after.activatedBy == "lead" && after.activatedAt == "2026-12-09T06:00:00Z");

    // A business change of an active object creates a revision; system stamps alone do not.
    auto touched = after;
    touched.modifiedAt = "2026-12-09T07:00:00Z";
    applyLifecycleStamps(touched, after, p, "2026-12-09T07:00:00Z");
    assert(touched.status == ObjectStatus.active);
    auto changed = after;
    changed.name = "Customer (new)";
    applyLifecycleStamps(changed, after, p, "2026-12-09T08:00:00Z");
    assert(changed.status == ObjectStatus.revised && changed.activatedAt == "2026-12-09T06:00:00Z");

    // Re-activation stamps again.
    auto reactivated = changed;
    reactivated.status = ObjectStatus.active;
    applyLifecycleStamps(reactivated, changed, p, "2026-12-09T09:00:00Z");
    assert(reactivated.activatedAt == "2026-12-09T09:00:00Z");
}
