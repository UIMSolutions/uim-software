module uim.platform.cve.ports.repositories;

@safe:

/// Driven port for the records of one collection.
interface IRepository(T) {
    T[] all();
    bool tryGet(string id, out T record);
    void save(T record);
    void remove(string id);
}
