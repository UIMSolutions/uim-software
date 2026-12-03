/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.usecases.manage_entities;

import std.algorithm : filter, sort, min;
import std.algorithm.searching : canFind, all;
import std.array : array;
import std.conv : to;
import std.string : toLower, strip;
import std.traits : FieldNameTuple, getUDAs, hasUDA;
import vibe.data.json : Json;
import uim.platform.defense.application.dtos;
import uim.platform.defense.application.services;
import uim.platform.defense.domain;
import uim.platform.defense.ports;

@safe:

/// Generic interactor for the business entities: list report, object page, create, change, delete.
/// Enforces authorization, tenant isolation, validation, referential integrity and lifecycle rules.
class ManageEntitiesUseCase(T) : IManageEntities!T if (isEntity!T) {
    private IRepository!T repo;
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
        requireScope(actor, Scope.Edit);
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
            id = ids.next(T.entitySet);
        }
        item.id = id;
        item.tenantId = actor.tenantId;
        item.createdBy = actor.username;
        item.createdAt = clock.nowIso();
        item.modifiedBy = item.createdBy;
        item.modifiedAt = item.createdAt;

        static if (is(T == ReadinessProfile))
            if (!writableFieldsIn!T(payload).canFind("status"))
                item.status = ReadinessEvaluator.evaluate(item);

        verify(item, errors);
        StatusPolicy.checkInitial(item, actor);
        stampApproval(item, actor, T.init);
        repo.save(item);
        publish("created", actor, item);
        return item;
    }

    T update(const ref Principal actor, string id, Json payload) {
        if (!actor.authenticated)
            throw new AuthenticationException();
        auto changed = writableFieldsIn!T(payload);
        // Approvers without Edit may change the status only (approve / reject).
        if (!actor.has(Scope.Edit)) {
            if (!(actor.has(Scope.Approve) && changed.all!(f => f == "status")))
                throw new AccessDeniedException(Scope.Edit.to!string);
        }

        T before;
        if (!repo.tryFind(actor.tenantId, id, before))
            throw new NotFoundException(T.entitySet, id);

        T item = before;
        auto errors = applyJson(item, payload);
        static if (is(T == ReadinessProfile))
            if (!changed.canFind("status"))
                item.status = ReadinessEvaluator.evaluate(item);

        item.modifiedBy = actor.username;
        item.modifiedAt = clock.nowIso();
        verify(item, errors);
        StatusPolicy.check(before, item, actor);
        stampApproval(item, actor, before);
        repo.save(item);
        publish("updated", actor, item);
        return item;
    }

    void remove(const ref Principal actor, string id) {
        requireScope(actor, Scope.Edit);
        T item;
        if (!repo.tryFind(actor.tenantId, id, item))
            throw new NotFoundException(T.entitySet, id);
        repo.remove(actor.tenantId, id);
        publish("deleted", actor, item);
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
        static foreach (name; FieldNameTuple!T) {{
            static if (hasUDA!(__traits(getMember, T, name), Ref)) {
                enum set = getUDAs!(__traits(getMember, T, name), Ref)[0].entitySet;
                auto refId = __traits(getMember, item, name);
                if (refId.length && !references.exists(set, item.tenantId, refId))
                    errors ~= FieldError(name, "validation.reference", [set, refId]);
            }
        }}
        if (errors.length)
            throw new ValidationException(errors);
    }

    private void stampApproval(ref T item, const ref Principal actor, const T before) {
        static if (__traits(hasMember, T, "approvedBy"))
            if (item.status != before.status && StatusPolicy.needsApproval(item.status))
                item.approvedBy = actor.username;
    }

    private void publish(string action, const ref Principal actor, const ref T item) {
        if (events is null) return;
        events.publish(DomainEvent(T.entitySet ~ "." ~ action, item.tenantId, item.id, actor.username,
            clock.nowIso(), toJson(item)));
    }
}
