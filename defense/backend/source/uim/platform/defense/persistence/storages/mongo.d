/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.persistence.storages.mongo;

import std.algorithm.searching : canFind;
import vibe.data.bson : Bson;
import vibe.data.json : Json;
import vibe.db.mongo.mongo;
import uim.platform.defense.domain.exceptions : ConflictException, StorageUnavailableException;
import uim.platform.defense.persistence.records : mongoTenantIndexedCollections;
import uim.platform.defense.ports.storages;

@safe:

/// MongoDB store: one collection per entity, _id = business key, accessed with the driver of vibe.d
/// (connection pool, only the calling fiber waits).
class MongoDocumentStore : IDocumentStore {
    private MongoDatabase db;

    /// url: mongodb://user:password@host:27017/?ssl=true
    this(string url, string database, bool createIndexes = true) {
        guarded({
            db = connectMongoDB(url).getDatabase(database);
            if (!createIndexes) return;
            foreach (c; mongoTenantIndexedCollections)
                db[c].createIndex(["tenantId": 1]);
            IndexOptions unique;
            unique.unique = true;
            db["defense_users"].createIndex(["username": 1], unique);
        });
    }

    string kind() const { return "mongodb"; }

    Json[] list(string collection, string tenantId = null) {
        Json[] docs;
        guarded({
            Bson filter = Bson.emptyObject;
            if (tenantId.length) filter["tenantId"] = Bson(tenantId);
            FindOptions options;
            options.sort = Bson(["_id": Bson(1)]);
            foreach (doc; db[collection].find(filter, options)) docs ~= fromBson(doc);
        });
        return docs;
    }

    Json find(string collection, string id) {
        Json result = Json.undefined;
        guarded({
            auto doc = db[collection].findOne(["_id": id]);
            if (!doc.isNull) result = fromBson(doc);
        });
        return result;
    }

    void upsert(string collection, string id, Json document) {
        guarded({
            auto doc = Bson.fromJson(document);
            doc["_id"] = Bson(id);
            UpdateOptions options;
            options.upsert = true;
            db[collection].replaceOne(["_id": id], doc, options);
        }, collection, id);
    }

    bool remove(string collection, string id) {
        bool removed;
        guarded({ removed = db[collection].deleteOne(["_id": id]).deletedCount > 0; });
        return removed;
    }

    size_t count(string collection) {
        size_t n;
        guarded({ n = cast(size_t) db[collection].countDocuments(Bson.emptyObject); });
        return n;
    }

    bool healthy() {
        try {
            guarded({ db.runCommandChecked(["ping": 1]); });
            return true;
        } catch (Exception) return false;
    }

    /// The technical key is not part of the document.
    private static Json fromBson(Bson doc) {
        auto j = doc.toJson();
        j.remove("_id");
        return j;
    }

    /// Translates driver errors into business exceptions.
    private static void guarded(scope void delegate() @safe action, string collection = "", string id = "") {
        try action();
        catch (Exception e) {
            if (collection.length && (e.msg.canFind("E11000") || e.msg.canFind("duplicate key")))
                throw new ConflictException("error.duplicateKey", [collection, id]);
            throw new StorageUnavailableException("mongodb: " ~ e.msg);
        }
    }
}
