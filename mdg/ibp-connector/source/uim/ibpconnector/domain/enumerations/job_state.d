module uim.ibpconnector.domain.enumerations.job_state;

enum JobState { active, succeeded, failed, unknown }

/// Status codes of BC_EXT_APPJOB_MANAGEMENT.
JobState jobState(string code) @safe pure nothrow
{
    switch (code)
    {
        case "R", "Y", "S": return JobState.active;
        case "F": return JobState.succeeded;
        case "A", "C", "U": return JobState.failed;
        default: return JobState.unknown;
    }
}

string jobStatusText(string code) @safe pure nothrow
{
    switch (code)
    {
        case "R": return "In process";
        case "Y": return "Ready";
        case "S": return "Scheduled";
        case "F": return "Finished";
        case "A": return "Failed";
        case "C": return "Canceled";
        case "U": return "User error";
        default: return code.length ? "Unknown (" ~ code ~ ")" : "Unknown";
    }
}
