module uim.ibpconnector.ports.repositories.import_repository;

import std.typecons : Nullable;
import uim.ibpconnector.domain.entities.import_transaction;

interface ImportRepository
{
@safe:
    void save(ImportTransaction transaction);
    Nullable!ImportTransaction find(string id);
    /// Newest first.
    ImportTransaction[] recent(size_t limit);
}
