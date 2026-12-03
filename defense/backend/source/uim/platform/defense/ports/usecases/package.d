module uim.platform.defense.ports.usecases;

import vibe.data.json : Json;
import uim.platform.defense.domain;

@safe:

/// Query options of list reports (search, filter, sort, paging).
struct ListQuery {
    string search;
    string status;
    string orderBy;
    bool descending;
    size_t skip;
    size_t top = 100;
    string[string] filters;
}

/// One page of results.
struct Page(T) {
    T[] items;
    size_t total;
}

/// Driving port: CRUD use case of a business entity.
interface IManageEntities(T) if (isEntity!T) {
    Page!T list(const ref Principal actor, ListQuery query);
    T get(const ref Principal actor, string id);
    T create(const ref Principal actor, Json payload);
    T update(const ref Principal actor, string id, Json payload);
    void remove(const ref Principal actor, string id);
    /// Status distribution for the launchpad KPIs.
    size_t[string] statusCounts(const ref Principal actor);
}
