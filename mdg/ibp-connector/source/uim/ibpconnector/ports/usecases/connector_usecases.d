module uim.ibpconnector.ports.usecases.connector_usecases;

import std.datetime : Duration;
import uim.ibpconnector.domain.entities.import_transaction;
import uim.ibpconnector.domain.enumerations.data_kind;
import uim.ibpconnector.domain.enumerations.delta_state;
import uim.ibpconnector.domain.types.delta;
import uim.ibpconnector.domain.types.import_request;
import uim.ibpconnector.domain.types.job;
import uim.ibpconnector.domain.types.odata_query;
import uim.ibpconnector.domain.types.service_model;
import uim.ibpconnector.domain.types.table;

/// Receives one page at a time, so large results never sit in memory as a whole.
alias PageSink = void delegate(const Page page) @safe;

interface ExploreDataUseCase
{
@safe:
    const(ServiceModel) model(DataKind kind, bool refresh = false);
    const(EntitySet) entity(DataKind kind, string name);
    Page page(DataKind kind, string name, ODataQuery query);
    /// Reads all pages; returns the number of rows. `maxRows` 0: no limit.
    long all(DataKind kind, string name, ODataQuery query, scope PageSink sink, long maxRows = 0);
}

interface ImportDataUseCase
{
@safe:
    /// Sends the data; IBP writes it asynchronously. See `refresh`, `wait` and `messages` for the outcome.
    ImportTransaction submit(const ImportRequest request);
    ImportTransaction find(string id);
    ImportTransaction refresh(string id);
    /// Polls until the import is finished or the time is up.
    ImportTransaction wait(string id, Duration timeout);
    Page messages(string id, long top = 100);
    ImportTransaction[] recent(size_t limit = 50);
}

interface ManageDeltasUseCase
{
@safe:
    DeltaDefinition[] list();
    void create(const DeltaDefinition definition);
    void remove(string id);
    void execute(string id);
    DeltaState status(string id);
    Page page(string id, long top, long skip, bool count = false);
    void confirm(string id);
    void cancel(string id);
    void reset(string id);
    /// Calculate, read, then confirm. If reading or `sink` fails the load is cancelled,
    /// so the same changes come again next time.
    long extract(string id, scope PageSink sink, Duration timeout);
}

interface ManageJobsUseCase
{
@safe:
    JobTemplate[] templates();
    JobRun schedule(const JobRequest request);
    JobRun status(string name, string runCount);
    JobRun wait(string name, string runCount, Duration timeout);
    void cancel(string name, string runCount);
}
