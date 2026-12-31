module uim.ibpconnector.domain.enumerations.import_state;

import std.algorithm : any, canFind;
import std.array : replace;
import std.uni : toUpper;

enum ImportState
{
    sending,             /// upload running, or the connector stopped during it
    processing,          /// accepted; IBP writes asynchronously
    processed,
    processedWithErrors, /// some records were rejected, see the messages
    failed,
    unknown,             /// no clear answer: check in IBP before sending the data again
}

bool isFinal(ImportState s) @safe pure nothrow
{
    with (ImportState) return s == processed || s == processedWithErrors || s == failed;
}

/// SAP does not publish the list of texts GetExportResult returns, so this reads their meaning
/// and answers `unknown` instead of guessing success.
ImportState classifyImportStatus(string text) @safe pure
{
    const t = text.toUpper.replace("_", " ").replace("-", " ");
    bool has(string[] words...) { return words.any!(w => t.canFind(w)); }

    if (has("WITH ERROR", "WITH WARNING", "PARTIAL")) return ImportState.processedWithErrors;
    if (has("ERROR", "FAIL", "ABORT", "CANCEL", "REJECT")) return ImportState.failed;
    if (has("PROCESSING", "IN PROCESS", "IN PROGRESS", "RUNNING", "SCHEDULED", "PENDING", "WAITING",
            "NOT ", "BEING ", "UNPROCESSED", "STARTED", "INITIAL"))
        return ImportState.processing;
    if (has("PROCESSED", "FINISHED", "COMPLETED", "SUCCESS")) return ImportState.processed;
    return ImportState.unknown;
}

@safe unittest
{
    assert(classifyImportStatus("PROCESSED") == ImportState.processed);
    assert(classifyImportStatus("Processed with Errors") == ImportState.processedWithErrors);
    assert(classifyImportStatus("PROCESSED_WITH_ERRORS") == ImportState.processedWithErrors);
    assert(classifyImportStatus("Not yet processed") == ImportState.processing);
    assert(classifyImportStatus("In Process") == ImportState.processing);
    assert(classifyImportStatus("Error") == ImportState.failed);
    assert(classifyImportStatus("") == ImportState.unknown);
    assert(classifyImportStatus("X7") == ImportState.unknown);
}
