/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.usecases.manage_entity;

import std.algorithm.searching : all;
import std.ascii : isAlphaNum;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.application.services;

@safe:

/// Generic interactor for all business entities: authorization, tenancy, audit fields,
/// derived values (RPN, indicator status), validation and domain events.
class ManageEntityUseCase(T) : IManageEntity!T {
    private IRepository!T repo;
    private IClock clock;
    private IIdGenerator ids;
    private IEventPublisher events;

    this(IRepository!T repo, IClock clock, IIdGenerator ids, IEventPublisher events) {
        this.repo = repo;
        this.clock = clock;
        this.ids = ids;
        this.events = events;
    }

    PagedResult!T query(in Principal p, in QueryOptions options) {
        demand(p, Permission.read);
        return applyQuery(repo.findAll(p.tenant), options);
    }

    T get(in Principal p, string id) {
        demand(p, Permission.read);
        T e;
        if (!repo.tryFind(p.tenant, id, e)) throw new NotFoundException(T.stringof);
        return e;
    }

    T create(in Principal p, T e) {
        demand(p, Permission.write);
        e.tenantId = p.tenant;
        if (e.id.length == 0) {
            e.id = ids.next(T.idPrefix);
        } else {
            if (!isValidId(e.id)) throw new ValidationException(["id:invalid"]);
            T existing;
            if (repo.tryFind(p.tenant, e.id, existing)) throw new ConflictException(T.stringof ~ " '" ~ e.id ~ "' already exists");
        }
        e.createdBy = p.username;
        e.createdAt = clock.nowIso();
        e.modifiedBy = p.username;
        e.modifiedAt = e.createdAt;
        derive(e);
        check(e);
        repo.save(e);
        emit("created", p, e.id);
        return e;
    }

    T update(in Principal p, T e) {
        demand(p, Permission.write);
        T existing;
        if (!repo.tryFind(p.tenant, e.id, existing)) throw new NotFoundException(T.stringof);
        // Immutable / server-managed fields.
        e.tenantId = existing.tenantId;
        e.createdBy = existing.createdBy;
        e.createdAt = existing.createdAt;
        e.modifiedBy = p.username;
        e.modifiedAt = clock.nowIso();
        derive(e);
        check(e);
        repo.save(e);
        emit("updated", p, e.id);
        return e;
    }

    void remove(in Principal p, string id) {
        demand(p, Permission.write);
        if (!repo.remove(p.tenant, id)) throw new NotFoundException(T.stringof);
        emit("deleted", p, id);
    }

    private void derive(ref T e) {
        static if (is(T == FailureMode)) RiskCalculator.apply(e);
        static if (is(T == Indicator)) IndicatorEvaluator.apply(e);
    }

    private void check(in T e) {
        auto errors = EntityValidator.validate(e);
        if (errors.length) throw new ValidationException(errors);
    }

    private void emit(string action, in Principal p, string id) {
        if (events is null) return;
        events.publish(DomainEvent(T.collection ~ "." ~ action, p.tenant, id, p.username, clock.nowIso()));
    }
}

bool isValidId(string id) pure {
    return id.length > 0 && id.length <= 64 && id.all!(c => isAlphaNum(c) || c == '-' || c == '_' || c == '.');
}
