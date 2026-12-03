/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.domain.exceptions;

@safe:

/// Base class for all business exceptions. `code` is a stable, translatable message key.
class DomainException : Exception {
    string code;

    this(string code, string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(msg, file, line);
        this.code = code;
    }
}

class ValidationException : DomainException {
    string[] details;

    this(string[] details, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super("validation", "Validation failed", file, line);
        this.details = details;
    }
}

class NotFoundException : DomainException {
    this(string what, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super("notFound", what ~ " not found", file, line);
    }
}

class ConflictException : DomainException {
    this(string msg, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super("conflict", msg, file, line);
    }
}

class AuthenticationException : DomainException {
    this(string code = "unauthorized", string msg = "Authentication required", string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(code, msg, file, line);
    }
}

class AuthorizationException : DomainException {
    this(string msg = "Insufficient permissions", string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super("forbidden", msg, file, line);
    }
}
