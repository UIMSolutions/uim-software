module uim.ibpconnector.domain.exceptions.business_exception;

/// Base of all errors a user may see; adapters map subclasses to a status or exit code.
class BusinessException : Exception
{
    this(string message) @safe pure nothrow { super(message); }
}

/// The request is wrong and was not sent to SAP IBP.
final class ValidationException : BusinessException
{
    this(string message) @safe pure nothrow { super(message); }
}

final class NotFoundException : BusinessException
{
    this(string message) @safe pure nothrow { super(message); }
}

/// The connector is configured to never change data in SAP IBP.
final class ReadOnlyException : BusinessException
{
    this() @safe pure nothrow { super("The connector is in read-only mode; nothing was sent to SAP IBP"); }
}

/// SAP IBP answered with an error.
class IbpException : BusinessException
{
    int httpStatus; /// 0 if there was no HTTP answer
    string code;    /// SAP message code such as /IBP/EXTRACT_MSG/064

    this(string message, int httpStatus = 0, string code = null) @safe pure nothrow
    {
        super(message);
        this.httpStatus = httpStatus;
        this.code = code;
    }
}

/// SAP IBP could not be reached or gave no usable answer.
/// For a request that changes data this means: it may or may not have been carried out.
final class IbpUnavailableException : IbpException
{
    this(string message, int httpStatus = 0) @safe pure nothrow { super(message, httpStatus); }
}
