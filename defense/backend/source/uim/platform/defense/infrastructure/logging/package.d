module uim.platform.defense.infrastructure.logging;

import std.string : toLower;
import vibe.core.log : LogLevel, setLogLevel, setLogFormat, FileLogger;

@safe:

/// Applies the configured log level (trace, debug, info, warn, error).
void configureLogging(string level) @trusted {
    LogLevel l;
    switch (level.toLower) {
    case "trace": l = LogLevel.trace; break;
    case "debug": l = LogLevel.debug_; break;
    case "warn", "warning": l = LogLevel.warn; break;
    case "error": l = LogLevel.error; break;
    default: l = LogLevel.info;
    }
    setLogLevel(l);
    setLogFormat(FileLogger.Format.threadTime, FileLogger.Format.threadTime);
}
