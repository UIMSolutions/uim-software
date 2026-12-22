/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.persistence.storages.shell;

import std.array : join;
import std.file : remove, tempDir, write;
import std.path : buildPath;
import std.process : Config, pipeProcess, Redirect, wait, environment;
import std.string : lineSplitter, strip;
import uim.platform.asset_strategy_performance.domain.exceptions : StorageUnavailableException;

@safe:

/// Runs a database CLI (psql, mongosh) with the script on stdin or in a private temp file.
/// Credentials are passed through environment variables / the script, never on the command line.
struct CliRunner {
    string[] command;
    string[string] env;

    /// Executes and returns the non-empty output lines. Throws StorageUnavailableException on failure.
    string[] run(string script, bool viaFile = false) const @trusted {
        import std.conv : to;
        import std.random : uniform;

        string[] args = command.dup;
        string scriptFile;
        if (viaFile) {
            scriptFile = buildPath(tempDir, "asp-" ~ uniform(100_000_000UL, 999_999_999UL).to!string ~ ".js");
            write(scriptFile, script);
            import std.file : setAttributes;
            setAttributes(scriptFile, octal600);
            args ~= ["--file", scriptFile];
        }
        scope (exit) if (scriptFile.length) removeQuietly(scriptFile);

        try {
            auto pipes = pipeProcess(args, Redirect.all, cast(const(string[string])) env);
            if (!viaFile) pipes.stdin.write(script);
            pipes.stdin.close();
            string output;
            foreach (line; pipes.stdout.byLine) output ~= line.idup ~ "\n";
            string errors;
            foreach (line; pipes.stderr.byLine) errors ~= line.idup ~ "\n";
            auto status = wait(pipes.pid);
            if (status != 0)
                throw new StorageUnavailableException(command[0] ~ " failed: " ~ errors.strip);
            string[] lines;
            foreach (line; output.lineSplitter)
                if (line.strip.length) lines ~= line.strip;
            return lines;
        } catch (StorageUnavailableException e) {
            throw e;
        } catch (Exception e) {
            throw new StorageUnavailableException(command[0] ~ ": " ~ e.msg);
        }
    }
}

private enum octal600 = 0x180; // rw-------

private void removeQuietly(string path) @trusted nothrow {
    try remove(path);
    catch (Exception) {}
}
