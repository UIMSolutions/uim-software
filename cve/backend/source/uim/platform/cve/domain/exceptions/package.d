module uim.platform.cve.domain.exceptions;

@safe:

enum ErrorKind { validation, unauthenticated, forbidden, notFound, conflict, tooManyRequests, unavailable }

struct FieldError {
    string field;
    string messageKey;
}

/// Business error: carries a message key that the presentation layer localizes.
class CveException : Exception {
    ErrorKind kind;
    string messageKey;
    FieldError[] fields;

    /// `detail` is for the log only.
    this(ErrorKind kind, string messageKey, FieldError[] fields = null, string detail = null) {
        super(detail.length ? detail : messageKey);
        this.kind = kind;
        this.messageKey = messageKey;
        this.fields = fields;
    }
}

CveException invalid(FieldError[] fields...) {
    return new CveException(ErrorKind.validation, "errorValidation", fields.dup);
}

CveException unauthenticated(string key = "errorSession") {
    return new CveException(ErrorKind.unauthenticated, key);
}

CveException forbidden() { return new CveException(ErrorKind.forbidden, "errorForbidden"); }
CveException notFound() { return new CveException(ErrorKind.notFound, "errorNotFound"); }
CveException conflict(string key) { return new CveException(ErrorKind.conflict, key); }
CveException tooManyRequests() { return new CveException(ErrorKind.tooManyRequests, "errorTooMany"); }
CveException unavailable(string detail) {
    return new CveException(ErrorKind.unavailable, "errorStorage", null, detail);
}
