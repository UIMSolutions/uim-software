module uim.ibpconnector.domain.types.job;

import uim.ibpconnector.domain.enumerations.job_state;

struct JobTemplate { string name, text; }

struct JobRequest
{
    string templateName, text, user;
    string parameters; /// JobParameterValues as described in SAP Note 3383044; may be empty
}

struct JobRun
{
    string name, runCount, statusCode;
    JobState state() const @safe pure { return jobState(statusCode); }
    string statusText() const @safe pure { return jobStatusText(statusCode); }
}
