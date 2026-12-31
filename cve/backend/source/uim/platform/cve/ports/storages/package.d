module uim.platform.cve.ports.storages;

@safe:

/// Driven port: stores JSON documents by collection and id, and append-only logs. Implemented for memory, files,
/// PostgreSQL and MongoDB. Failures are reported as CveException with ErrorKind.unavailable.
interface IDocumentStore {
    /// "memory", "file", "postgres" or "mongodb"
    string kind() const;

    /// All documents of a collection.
    string[] load(string collection);

    /// Inserts or replaces one document.
    void put(string collection, string id, string document);

    /// Removing an unknown id is not an error.
    void remove(string collection, string id);

    /// Adds an entry to a log.
    void append(string log, string document);

    /// The last entries of a log, oldest first.
    string[] tail(string log, size_t count);
}
