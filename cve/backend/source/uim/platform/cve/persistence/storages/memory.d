module uim.platform.cve.persistence.storages.memory;

import uim.platform.cve.ports.storages;

@safe:

/// Nothing survives a restart (tests, demos).
class MemoryStore : IDocumentStore {
    private string[string][string] collections;

    string kind() const { return "memory"; }

    string[] load(string collection) {
        string[] result;
        if (auto c = collection in collections) foreach (d; *c) result ~= d;
        return result;
    }

    void put(string collection, string id, string document) { collections[collection][id] = document; }

    void remove(string collection, string id) {
        if (auto c = collection in collections) (*c).remove(id);
    }

    protected void forget(string collection) { collections.remove(collection); }

    /// Not kept: the audit log holds the newest entries itself, and memory must not grow without limit.
    void append(string, string) {}

    string[] tail(string, size_t) { return null; }
}
