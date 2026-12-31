module uim.ibpconnector.domain.entities.import_transaction;

import std.datetime.systime : SysTime;
import uim.ibpconnector.domain.enumerations.data_kind;
import uim.ibpconnector.domain.enumerations.import_state;

/// Record of an import; holds no business data. The id is the IBP transaction ID.
struct ImportTransaction
{
    string id;
    DataKind kind;
    string target, versionId, scenarioId;
    long rows;
    bool deletion;
    ImportState state;
    string remoteStatus; /// exactly what IBP answered
    string error;
    SysTime createdAt, updatedAt;
}
