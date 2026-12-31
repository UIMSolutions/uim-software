module uim.ibpconnector.application.usecases.explore_data;

import std.algorithm : canFind, filter, map, min;
import std.array : array, join;
import uim.ibpconnector.domain.enumerations.data_kind;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.services.import_rules;
import uim.ibpconnector.domain.types.odata_query;
import uim.ibpconnector.domain.types.service_model;
import uim.ibpconnector.domain.types.table;
import uim.ibpconnector.ports.gateways.ibp_gateways;
import uim.ibpconnector.ports.usecases.connector_usecases;

final class ExploreData : ExploreDataUseCase
{
@safe:
    private DataServiceGateway[DataKind] services;
    private long pageSize;

    this(DataServiceGateway planning, DataServiceGateway master, long pageSize)
    {
        services = [DataKind.planning: planning, DataKind.master: master];
        this.pageSize = pageSize;
    }

    const(ServiceModel) model(DataKind kind, bool refresh = false) { return services[kind].model(refresh); }

    const(EntitySet) entity(DataKind kind, string name)
    {
        requireName(name, "Name");
        const model = model(kind);
        const found = model.entity(name);
        if (found is null) throw new NotFoundException("SAP IBP offers no entity set " ~ name);
        return *found;
    }

    Page page(DataKind kind, string name, ODataQuery query)
    {
        check(kind, name, query);
        return services[kind].read(name, query);
    }

    long all(DataKind kind, string name, ODataQuery query, scope PageSink sink, long maxRows = 0)
    {
        const set = check(kind, name, query);
        // Without a fixed order, pages may overlap or leave rows out.
        if (!query.orderBy.length)
            query.orderBy = set.properties
                .filter!(p => query.select.length ? query.select.canFind(p.name) && !p.isMeasure : p.isKey)
                .map!(p => p.name).join(",");
        return readPages(query, pageSize, maxRows, sink, q => services[kind].read(name, q));
    }

    private const(EntitySet) check(DataKind kind, string name, const ODataQuery query)
    {
        const set = entity(kind, name);
        foreach (f; query.select) requireName(f, "Field");
        if (kind == DataKind.planning && set.properties.length && !query.select.length)
            throw new ValidationException("Select the attributes and key figures to read");
        return set;
    }
}

/// $top/$skip loop shared by plain and delta reads.
package long readPages(ODataQuery query, long pageSize, long maxRows, scope PageSink sink,
    scope Page delegate(const ODataQuery) @safe read) @safe
{
    long done;
    const start = query.skip;
    while (true)
    {
        query.top = maxRows > 0 ? min(pageSize, maxRows - done) : pageSize;
        query.skip = start + done;
        const page = read(query);
        if (page.rows.length || done == 0) sink(page);
        done += page.rows.length;
        if (page.rows.length < query.top || (maxRows > 0 && done >= maxRows)) return done;
        query.count = false; // costly for IBP, needed once
    }
}
