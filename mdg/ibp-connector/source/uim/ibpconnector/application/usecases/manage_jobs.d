module uim.ibpconnector.application.usecases.manage_jobs;

import core.time : Duration, MonoTime, seconds;
import std.string : strip;
import uim.ibpconnector.domain.enumerations.job_state;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.types.job;
import uim.ibpconnector.ports.gateways.ibp_gateways;
import uim.ibpconnector.ports.usecases.connector_usecases;

final class ManageJobs : ManageJobsUseCase
{
@safe:
    private JobGateway jobs;
    private Pause pause;
    private bool readOnly;

    this(JobGateway jobs, Pause pause, bool readOnly)
    {
        this.jobs = jobs;
        this.pause = pause;
        this.readOnly = readOnly;
    }

    JobTemplate[] templates() { return jobs.templates; }

    JobRun schedule(const JobRequest r)
    {
        if (readOnly) throw new ReadOnlyException;
        if (!r.templateName.strip.length) throw new ValidationException("Job template is required");
        if (!r.text.strip.length) throw new ValidationException("Job text is required");
        if (!r.user.strip.length) throw new ValidationException("The IBP business user that runs the job is required");
        return jobs.schedule(r);
    }

    JobRun status(string name, string runCount)
    {
        check(name, runCount);
        return jobs.status(name, runCount);
    }

    JobRun wait(string name, string runCount, Duration timeout)
    {
        const end = MonoTime.currTime + timeout;
        while (true)
        {
            auto run = status(name, runCount);
            if (run.state != JobState.active || MonoTime.currTime + 5.seconds > end) return run;
            pause.wait(5.seconds);
        }
    }

    void cancel(string name, string runCount)
    {
        if (readOnly) throw new ReadOnlyException;
        check(name, runCount);
        jobs.cancel(name, runCount);
    }

    private static void check(string name, string runCount)
    {
        if (!name.length || !runCount.length) throw new ValidationException("Job name and run count are required");
    }
}
