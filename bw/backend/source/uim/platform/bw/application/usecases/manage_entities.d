/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.application.usecases.manage_entities;

import std.algorithm : filter, sort, min;
import std.algorithm.searching : canFind, all;
import std.array : array;
import std.conv : to;
import std.string : toLower, strip;
import std.traits : FieldNameTuple, getUDAs, hasUDA;
import vibe.data.json : Json;
import uim.platform.bw.application.dtos;
import uim.platform.bw.application.services;
import uim.platform.bw.domain;
import uim.platform.bw.ports;

@safe:

/// Cross-aggregate business rule checked before an entity is saved (e.g. the completion gate).
/// `before` is T.init for new objects. Throw an BwException to reject the change.
alias EntityRule(T) = void delegate(const ref Principal actor, const ref T before, const ref T after) @safe;

/// Derivation of system-determined values before validation (e.g. the work center of a confirmation from its
/// operation, the unit of measure from the material master). `before` is T.init for new objects.
alias EntityDerivation(T) = void delegate(const ref Principal actor, const ref T before, ref T after) @safe;

/// Generic interactor for the business entities: list report, object page, create, change, delete.
/// Enforces authorization, tenant isolation, validation, referential integrity, object versions (activation
/// needs active dependencies, obsolescence and deletion need an unused object), lifecycle stamps and registered
/// cross-aggregate rules.
class ManageEntitiesUseCase(T) : IManageEntities!T if (isEntity!T) {
    private IRepository!T repo;
    private EntityRule!T[] rules;
    private EntityDerivation!T[] derivations;
    private ReferenceRegistry references;
    private IClock clock;
    private IIdGenerator ids;
    private IEventPublisher events;

    this(IRepository!T repo, ReferenceRegistry references, IClock clock, IIdGenerator ids, IEventPublisher events) {
        this.repo = repo;
        this.references = references;
        this.clock = clock;
        this.ids = ids;
        this.events = events;
    }

    /// Registers a cross-aggregate rule (composition root).
    void addRule(EntityRule!T rule) {
        rules ~= rule;
    }

    /// Registers a derivation (composition root).
    void addDerivation(EntityDerivation!T derivation) {
        derivations ~= derivation;
    }

    Page!T list(const ref Principal actor, ListQuery query) {
        requireScope(actor, Scope.Display);
        auto items = repo.findAll(actor.tenantId);

        auto needle = query.search.strip.toLower;
        auto selected = items.filter!((ref item) {
            if (needle.length && !searchText(item).canFind(needle))
                return false;
            static if (__traits(hasMember, T, "status"))
                if (query.status.length && item.status.to!string != query.status)
                    return false;
            foreach (field, expected; query.filters)
                if (hasField!T(field) && fieldText(item, field) != expected)
                    return false;
            return true;
        }).array;

        auto orderBy = query.orderBy.length && hasField!T(query.orderBy) ? query.orderBy : "createdAt";
        immutable desc = query.orderBy.length ? query.descending : true;
        selected.sort!((a, b) {
            auto c = compareField(a, b, orderBy);
            if (c == 0) c = compareField(a, b, "id");
            return desc ? c > 0 : c < 0;
        });

        Page!T page;
        page.total = selected.length;
        auto from = min(query.skip, selected.length);
        auto to_ = min(from + (query.top ? query.top : selected.length), selected.length);
        page.items = selected[from .. to_];
        return page;
    }

    T get(const ref Principal actor, string id) {
        requireScope(actor, Scope.Display);
        T item;
        if (!repo.tryFind(actor.tenantId, id, item))
            throw new NotFoundException(T.entitySet, id);
        return item;
    }

    T create(const ref Principal actor, Json payload) {
        requireScope(actor, editScopeOf!T);
        T item;
        auto errors = applyJson(item, payload);

        // Clients may supply a key (offline capture / migration); otherwise one is generated.
        string id;
        if (payload.type == Json.Type.object && "id" in payload && payload["id"].type == Json.Type.string)
            id = payload["id"].get!string.strip;
        if (id.length) {
            if (repo.exists(actor.tenantId, id))
                throw new ConflictException("error.duplicateKey", [T.entitySet, id]);
        } else {
            // Generated keys are random: draw again on the (unlikely) collision instead of overwriting.
            id = ids.next(T.entitySet);
            foreach (attempt; 0 .. 8) {
                if (!repo.exists(actor.tenantId, id)) break;
                id = ids.next(T.entitySet);
            }
            if (repo.exists(actor.tenantId, id))
                throw new ConflictException("error.duplicateKey", [T.entitySet, id]);
        }
        item.id = id;
        item.tenantId = actor.tenantId;
        item.createdBy = actor.username;
        item.createdAt = clock.nowIso();
        item.modifiedBy = item.createdBy;
        item.modifiedAt = item.createdAt;

        // Authorization of the lifecycle step first, then the data.
        StatusPolicy.checkInitial(item, actor);
        const T none = T.init;
        foreach (d; derivations) d(actor, none, item);
        verify(item, errors);
        applyLifecycleStamps(item, none, actor, item.createdAt);
        foreach (rule; rules) rule(actor, none, item);
        repo.save(item);
        publish("created", actor, item, "", Json.undefined);
        return item;
    }

    T update(const ref Principal actor, string id, Json payload) {
        if (!actor.authenticated)
            throw new AuthenticationException();
        auto changed = writableFieldsIn!T(payload);
        // Principals with Approve but without the edit scope of the entity may change the status only (approve / reject).
        if (!actor.has(editScopeOf!T)) {
            if (!(actor.has(Scope.Approve) && changed.all!(f => f == "status")))
                throw new AccessDeniedException(editScopeOf!T.to!string);
        }

        T before;
        if (!repo.tryFind(actor.tenantId, id, before))
            throw new NotFoundException(T.entitySet, id);

        T item = before;
        auto errors = applyJson(item, payload);
        item.modifiedBy = actor.username;
        item.modifiedAt = clock.nowIso();
        StatusPolicy.check(before, item, actor);
        // Sealed objects (terminal status) stay exactly as they are: no derived value is re-computed.
        static if (isSealable!T)
            immutable sealed = StatusPolicy.isTerminal(before.status);
        else
            enum sealed = false;
        if (!sealed)
            foreach (d; derivations) d(actor, before, item);
        applyLifecycleStamps(item, before, actor, item.modifiedAt);
        verify(item, errors);
        checkObsolescence(before, item);
        foreach (rule; rules) rule(actor, before, item);
        repo.save(item);
        static if (__traits(hasMember, T, "status"))
            publish("updated", actor, item, before.status.to!string, toJson(before));
        else
            publish("updated", actor, item, "", toJson(before));
        return item;
    }

    void remove(const ref Principal actor, string id) {
        requireScope(actor, editScopeOf!T);
        T item;
        if (!repo.tryFind(actor.tenantId, id, item))
            throw new NotFoundException(T.entitySet, id);
        // Delete guard: objects still referenced elsewhere (lineage, queries, chains) cannot be deleted.
        auto usedBy = references.usages(T.entitySet, actor.tenantId, id);
        if (usedBy.length)
            throw new ConflictException("error.inUse", [T.entitySet, id, usedBy.length.to!string, usedBy[0].label]);
        repo.remove(actor.tenantId, id);
        static if (__traits(hasMember, T, "status"))
            publish("deleted", actor, item, item.status.to!string, toJson(item));
        else
            publish("deleted", actor, item, "", toJson(item));
    }

    size_t[string] statusCounts(const ref Principal actor) {
        requireScope(actor, Scope.Display);
        size_t[string] counts;
        static if (__traits(hasMember, T, "status"))
            foreach (item; repo.findAll(actor.tenantId))
                counts[item.status.to!string]++;
        return counts;
    }

    private void verify(ref T item, FieldError[] typeErrors) {
        auto errors = typeErrors ~ validateEntity(item);
        static if (__traits(hasMember, T, "activatedAt"))
            immutable usable = StatusPolicy.isUsable(item.status);
        else
            enum usable = false;
        static foreach (name; FieldNameTuple!T) {{
            static if (hasUDA!(__traits(getMember, T, name), Ref)) {
                enum set = getUDAs!(__traits(getMember, T, name), Ref)[0].entitySet;
                auto refId = __traits(getMember, item, name);
                if (refId.length && !references.exists(set, item.tenantId, refId))
                    errors ~= FieldError(name, "validation.reference", [set, refId]);
                // Objects in productive use only build on objects in productive use.
                else if (refId.length && usable) {
                    immutable status = references.statusOf(set, item.tenantId, refId);
                    if (status == "draft" || status == "obsolete")
                        errors ~= FieldError(name, "validation.dependencyInactive",
                            [references.labelOf(set, item.tenantId, refId), status]);
                }
            }
        }}
        if (errors.length)
            throw new ValidationException(errors);
    }

    /// Obsolescence guard: an object cannot be obsolete while objects in productive use still build on it.
    private void checkObsolescence(const ref T before, const ref T item) {
        static if (__traits(hasMember, T, "activatedAt")) {
            if (item.status != ObjectStatus.obsolete || before.status == ObjectStatus.obsolete)
                return;
            foreach (u; references.usages(T.entitySet, item.tenantId, item.id))
                if (u.status == "active" || u.status == "revised")
                    throw new ConflictException("error.usedByActive", [item.id, u.label]);
        }
    }

    private void publish(string action, const ref Principal actor, const ref T item, string previousStatus, Json previous) {
        if (events is null) return;
        events.publish(DomainEvent(T.entitySet ~ "." ~ action, item.tenantId, item.id, actor.username,
            clock.nowIso(), toJson(item), previousStatus, previous));
    }
}
