/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.etd.domain.exceptions;

@safe:

/// Business error categories. The presentation layer maps them to transport codes.
enum ErrorKind {
    validation,
    notFound,
    conflict,
    unauthenticated,
    forbidden,
    locked,
    unavailable,
    tooManyRequests,
    unsupportedMediaType
}

/// A single field-level violation. `messageKey` is an i18n key, `args` its placeholders.
struct FieldError {
    string field;
    string messageKey;
    string[] args;
}

/// Base class of all business exceptions. `messageKey` is resolved through the i18n catalog.
class EtdException : Exception {
    ErrorKind kind;
    string messageKey;
    string[] args;
    FieldError[] fieldErrors;

    this(ErrorKind kind, string messageKey, string[] args = null, FieldError[] fieldErrors = null,
        string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(messageKey, file, line);
        this.kind = kind;
        this.messageKey = messageKey;
        this.args = args;
        this.fieldErrors = fieldErrors;
    }
}

class ValidationException : EtdException {
    this(FieldError[] errors, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.validation, "error.validation", null, errors, file, line);
    }
}

class NotFoundException : EtdException {
    this(string entitySet, string id, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.notFound, "error.notFound", [entitySet, id], null, file, line);
    }
}

class ConflictException : EtdException {
    this(string messageKey, string[] args = null, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.conflict, messageKey, args, null, file, line);
    }
}

class AuthenticationException : EtdException {
    this(string messageKey = "error.unauthenticated", string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.unauthenticated, messageKey, null, null, file, line);
    }
}

class AccessDeniedException : EtdException {
    this(string scope_, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.forbidden, "error.forbidden", [scope_], null, file, line);
    }
}

class AccountLockedException : EtdException {
    this(string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.locked, "error.accountLocked", null, null, file, line);
    }
}

class PasswordChangeRequiredException : EtdException {
    this(string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.forbidden, "error.passwordChangeRequired", null, null, file, line);
    }
}

class TooManyRequestsException : EtdException {
    long retryAfterSeconds;

    this(long retryAfterSeconds, string file = __FILE__, size_t line = __LINE__) pure {
        import std.conv : to;
        super(ErrorKind.tooManyRequests, "error.tooManyRequests", [retryAfterSeconds.to!string], null, file, line);
        this.retryAfterSeconds = retryAfterSeconds;
    }
}

class StorageUnavailableException : EtdException {
    this(string detail, string file = __FILE__, size_t line = __LINE__) pure nothrow {
        super(ErrorKind.unavailable, "error.storageUnavailable", [detail], null, file, line);
    }
}
