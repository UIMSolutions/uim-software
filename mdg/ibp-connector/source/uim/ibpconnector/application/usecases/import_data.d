module uim.ibpconnector.application.usecases.import_data;

import core.time : Duration, MonoTime, seconds;
import std.algorithm : min;
import std.array : replace;
import std.datetime.systime : Clock;
import std.datetime.timezone : UTC;
import std.range : chunks;
import std.uuid : randomUUID;
import uim.ibpconnector.domain.entities.import_transaction;
import uim.ibpconnector.domain.enumerations.data_kind;
import uim.ibpconnector.domain.enumerations.import_state;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.services.import_rules;
import uim.ibpconnector.domain.types.import_request;
import uim.ibpconnector.domain.types.table;
import uim.ibpconnector.ports.gateways.ibp_gateways;
import uim.ibpconnector.ports.repositories.import_repository;
import uim.ibpconnector.ports.usecases.connector_usecases;

final class ImportData : ImportDataUseCase
{
@safe:
    private DataServiceGateway[DataKind] services;
    private ImportRepository log;
    private Pause pause;
    private size_t valuesPerRequest;
    private bool readOnly;

    this(DataServiceGateway planning, DataServiceGateway master, ImportRepository log, Pause pause,
        size_t valuesPerRequest, bool readOnly)
    {
        services = [DataKind.planning: planning, DataKind.master: master];
        this.log = log;
        this.pause = pause;
        this.valuesPerRequest = valuesPerRequest;
        this.readOnly = readOnly;
    }

    ImportTransaction submit(const ImportRequest request)
    {
        if (readOnly) throw new ReadOnlyException;
        auto service = services[request.kind];
        checkImport(request, service.model);

        const size = rowsPerRequest(request, valuesPerRequest);
        const single = request.rows.length <= size;
        ImportTransaction t = {
            // One request may bring its own ID; several need one from IBP.
            id: single ? newId() : service.newTransactionId(),
            kind: request.kind, target: request.target, versionId: request.versionId,
            scenarioId: request.scenarioId, rows: request.rows.length, deletion: request.deleteEntries,
            state: ImportState.sending, createdAt: Clock.currTime(UTC()),
        };
        keep(t); // before sending, so an interrupted import stays traceable

        bool commitSent;
        try
        {
            foreach (part; request.rows.chunks(size))
            {
                commitSent = single;
                service.upload(UploadChunk(request, part, t.id, single));
            }
            if (!single)
            {
                commitSent = true;
                service.commit(t.id);
            }
            t.state = ImportState.processing;
            keep(t);
            return t;
        }
        catch (IbpException e)
        {
            const lost = commitSent && cast(IbpUnavailableException) e !is null;
            t.state = lost ? ImportState.unknown : ImportState.failed;
            t.error = e.msg;
            keep(t);
            const hint = lost
                ? " It is unclear whether SAP IBP accepted import " ~ t.id ~ "; check it before sending the data again."
                : " Nothing was saved (import " ~ t.id ~ ").";
            if (cast(IbpUnavailableException) e) throw new IbpUnavailableException(e.msg ~ hint, e.httpStatus);
            throw new IbpException(e.msg ~ hint, e.httpStatus, e.code);
        }
    }

    ImportTransaction find(string id)
    {
        auto t = log.find(id);
        if (t.isNull) throw new NotFoundException("Import " ~ id ~ " is not known to this connector");
        return t.get;
    }

    ImportTransaction refresh(string id)
    {
        auto t = find(id);
        if (t.state.isFinal) return t;
        t.remoteStatus = services[t.kind].transactionStatus(id);
        const state = classifyImportStatus(t.remoteStatus);
        t.state = state;
        if (state != ImportState.unknown) t.error = null;
        keep(t);
        return t;
    }

    ImportTransaction wait(string id, Duration timeout)
    {
        const end = MonoTime.currTime + timeout;
        auto delay = 1.seconds;
        while (true)
        {
            auto t = refresh(id);
            if (t.state.isFinal || MonoTime.currTime + delay > end) return t;
            pause.wait(delay);
            delay = min(delay * 2, 15.seconds);
        }
    }

    Page messages(string id, long top = 100) { return services[find(id).kind].messages(id, top); }

    ImportTransaction[] recent(size_t limit = 50) { return log.recent(limit); }

    private void keep(ref ImportTransaction t)
    {
        t.updatedAt = Clock.currTime(UTC());
        log.save(t);
    }

    /// 32 characters, the maximum IBP accepts.
    private static string newId() { return (() @trusted => randomUUID.toString)().replace("-", ""); }
}
