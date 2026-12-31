module uim.ibpconnector.application.usecases.manage_deltas;

import core.time : Duration, MonoTime, seconds;
import std.algorithm : canFind;
import std.conv : to;
import uim.ibpconnector.application.usecases.explore_data : readPages;
import uim.ibpconnector.domain.enumerations.delta_state;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.services.import_rules : requireName;
import uim.ibpconnector.domain.types.delta;
import uim.ibpconnector.domain.types.odata_query;
import uim.ibpconnector.domain.types.table;
import uim.ibpconnector.ports.gateways.ibp_gateways;
import uim.ibpconnector.ports.usecases.connector_usecases;

/// Delta loads do not change planning data, so they are allowed in read-only mode.
final class ManageDeltas : ManageDeltasUseCase
{
@safe:
    private DeltaGateway deltas;
    private DataServiceGateway planning;
    private Pause pause;
    private long pageSize;

    this(DeltaGateway deltas, DataServiceGateway planning, Pause pause, long pageSize)
    {
        this.deltas = deltas;
        this.planning = planning;
        this.pause = pause;
        this.pageSize = pageSize;
    }

    DeltaDefinition[] list() { return deltas.definitions; }

    void create(const DeltaDefinition d)
    {
        requireName(d.id, "Delta query ID");
        requireName(d.planningArea, "Planning area");
        foreach (f; d.select) requireName(f, "Field");
        if (!d.select.length) throw new ValidationException("Select the attributes and key figures of the delta query");
        if (!d.filter.canFind("PERIODID"))
            throw new ValidationException("The filter needs a time interval or time bucket, e.g. "
                ~ "( PERIODID4_TSTAMP ge datetime'2026-01-01T00:00:00' )");
        deltas.create(d);
    }

    void remove(string id) { deltas.remove(requireName(id, "Delta query ID")); }
    void execute(string id) { deltas.execute(requireName(id, "Delta query ID")); }
    DeltaState status(string id) { return parseDeltaState(deltas.status(requireName(id, "Delta query ID"))); }
    void confirm(string id) { deltas.confirm(requireName(id, "Delta query ID")); }
    void cancel(string id) { deltas.cancel(requireName(id, "Delta query ID")); }
    void reset(string id) { deltas.reset(requireName(id, "Delta query ID")); }

    Page page(string id, long top, long skip, bool count = false)
    {
        const d = deltas.definition(requireName(id, "Delta query ID"));
        ODataQuery query = {select: d.select.dup, top: top, skip: skip, count: count, deltaId: id};
        return planning.read(requireName(d.planningArea, "Planning area"), query);
    }

    long extract(string id, scope PageSink sink, Duration timeout)
    {
        const d = deltas.definition(requireName(id, "Delta query ID"));
        requireName(d.planningArea, "Planning area");
        deltas.execute(id);
        const end = MonoTime.currTime + timeout;
        while (true)
        {
            const state = status(id);
            if (state == DeltaState.extractable) break;
            if (state == DeltaState.confirmed) return 0; // set by IBP when nothing changed
            if (state == DeltaState.error || state == DeltaState.cancelled)
                throw new IbpException("Delta load " ~ id ~ " ended with status " ~ state.to!string
                    ~ "; see the Application Log app in SAP IBP");
            if (MonoTime.currTime + 2.seconds > end)
                throw new IbpUnavailableException("Delta load " ~ id ~ " is still " ~ state.to!string
                    ~ " after " ~ timeout.toString ~ "; it keeps running in SAP IBP");
            pause.wait(2.seconds);
        }

        long rows;
        try
        {
            ODataQuery query = {select: d.select.dup, deltaId: id};
            rows = readPages(query, pageSize, 0, sink, q => planning.read(d.planningArea, q));
        }
        catch (Exception e)
        {
            try deltas.cancel(id);
            catch (Exception) {} // the first error is the one to report
            throw e;
        }
        deltas.confirm(id);
        return rows;
    }
}
