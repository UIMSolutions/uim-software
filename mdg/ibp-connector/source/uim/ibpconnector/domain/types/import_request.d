module uim.ibpconnector.domain.types.import_request;

import uim.ibpconnector.domain.enumerations.data_kind;
import uim.ibpconnector.domain.types.table;

/// Everything one import transaction writes. All rows go to one version and one planning level.
struct ImportRequest
{
    DataKind kind;
    string target;          /// planning area or master data type
    string[] attributes;    /// for key figures including a PERIODIDn_TSTAMP
    string[] keyFigures;    /// empty for master data
    Row[] rows;             /// every row needs every field; null clears the value in IBP
    string versionId;       /// empty: base version
    string scenarioId;      /// key figures only
    string planningAreaId;  /// version-specific master data only, together with versionId
    string transactionName; /// shown in the Data Integration Jobs app
    bool deleteEntries;     /// master data only: delete the given records
}

/// One POST of an import transaction.
struct UploadChunk
{
    const(ImportRequest) request;
    const(Row)[] rows;
    string transactionId;
    bool commit; /// DoCommit: import right away, no further request in this transaction
}
