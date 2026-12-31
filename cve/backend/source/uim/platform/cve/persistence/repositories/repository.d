module uim.platform.cve.persistence.repositories.repository;

import vibe.core.sync : TaskMutex;
import uim.platform.cve.persistence.mappers;
import uim.platform.cve.ports.repositories;
import uim.platform.cve.ports.storages;

@safe:

/// Serves the records of a collection from memory and writes every change through to the store.
///
/// Memory changes first and without yielding, so checks and changes in a use case are atomic, although a store
/// may yield to other requests while it writes. Writes are serialized and always store the current record, so
/// they cannot overtake each other. When the store fails, the change is taken back and the error reported.
class Repository(T) : IRepository!T {
    private IDocumentStore store;
    private T[string] records;
    private TaskMutex writing;

    this(IDocumentStore store) {
        this.store = store;
        writing = new TaskMutex;
        foreach (document; store.load(T.collection)) {
            auto r = fromDocument!T(document);
            records[r.id] = r;
        }
    }

    T[] all() {
        T[] result;
        result.reserve(records.length);
        foreach (r; records) result ~= r;
        return result;
    }

    bool tryGet(string id, out T record) {
        if (auto r = id in records) {
            record = *r;
            return true;
        }
        return false;
    }

    void save(T record) {
        T previous;
        immutable existed = tryGet(record.id, previous);
        records[record.id] = record;
        try write(record.id);
        catch (Exception e) {
            // Unless another request has changed the record in the meantime.
            if (auto now = record.id in records) if (*now == record) {
                if (existed) records[record.id] = previous;
                else records.remove(record.id);
            }
            throw e;
        }
    }

    void remove(string id) {
        T previous;
        if (!tryGet(id, previous)) return;
        records.remove(id);
        try write(id);
        catch (Exception e) {
            if (id !in records) records[id] = previous;
            throw e;
        }
    }

    private void write(string id) {
        () @trusted { writing.lock(); }();
        scope (exit) () @trusted { writing.unlock(); }();
        if (auto r = id in records) store.put(T.collection, id, toDocument(*r));
        else store.remove(T.collection, id);
    }
}

unittest {
    import uim.platform.cve.domain : Asset, CveException, unavailable;
    import uim.platform.cve.persistence.storages.memory : MemoryStore;

    static class Failing : MemoryStore {
        bool broken;
        override void put(string c, string id, string d) {
            if (broken) throw unavailable("test");
            super.put(c, id, d);
        }
        override void remove(string c, string id) {
            if (broken) throw unavailable("test");
            super.remove(c, id);
        }
    }
    auto store = new Failing;
    auto repo = new Repository!Asset(store);
    Asset a;
    a.id = "1";
    a.name = "old";
    repo.save(a);
    assert(new Repository!Asset(store).all == [a]);

    // a failed write leaves no trace
    store.broken = true;
    auto changed = a;
    changed.name = "new";
    Asset b;
    b.id = "2";
    int errors;
    foreach (work; [() { repo.save(changed); }, () { repo.save(b); }, () { repo.remove("1"); }])
        try work(); catch (CveException) errors++;
    assert(errors == 3 && repo.all == [a]);
}
