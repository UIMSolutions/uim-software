module uim.ibpconnector.ports.gateways.ibp_gateways;

import std.datetime : Duration;
import uim.ibpconnector.domain.types.delta;
import uim.ibpconnector.domain.types.import_request;
import uim.ibpconnector.domain.types.job;
import uim.ibpconnector.domain.types.odata_query;
import uim.ibpconnector.domain.types.service_model;
import uim.ibpconnector.domain.types.table;

/// PLANNING_DATA_API_SRV or MASTER_DATA_API_SRV; both follow the same protocol.
interface DataServiceGateway
{
@safe:
    const(ServiceModel) model(bool refresh = false);
    Page read(string entitySet, const ODataQuery query);
    string newTransactionId();
    void upload(const UploadChunk chunk);
    void commit(string transactionId);
    /// The answer of GetExportResult as text.
    string transactionStatus(string transactionId);
    Page messages(string transactionId, long top);
}

/// Key figure delta load of PLANNING_DATA_API_SRV.
interface DeltaGateway
{
@safe:
    DeltaDefinition[] definitions();
    DeltaDefinition definition(string id);
    void create(const DeltaDefinition definition);
    void remove(string id);
    void execute(string id);
    string status(string id);
    void confirm(string id);
    void cancel(string id);
    void reset(string id);
}

/// BC_EXT_APPJOB_MANAGEMENT.
interface JobGateway
{
@safe:
    JobTemplate[] templates();
    JobRun schedule(const JobRequest request);
    JobRun status(string name, string runCount);
    void cancel(string name, string runCount);
}

interface Pause
{
    void wait(Duration time) @safe;
}
