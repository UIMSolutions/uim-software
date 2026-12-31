/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.persistence.storages.mongo;

import vibe.data.bson : Bson;
import vibe.data.json : Json;
import vibe.db.mongo.collection : FindOptions, IndexOptions;
import vibe.db.mongo.database : MongoDatabase;
import vibe.db.mongo.mongo : connectMongoDB;
import uim.platform.siem.domain.entities.user : User;
import uim.platform.siem.domain.exceptions : StorageUnavailableException;
import uim.platform.siem.persistence.records : mongoTenantIndexedCollections;
import uim.platform.siem.ports.storages;

@safe:

/// MongoDB store on the native vibe.d driver (connection pool, no process per call).
/// One collection per entity, _id = business key; the _id is not returned to the domain.
/// Driver errors are reported as StorageUnavailableException (HTTP 503).
class MongoDocumentStore : IDocumentStore {
    private MongoDatabase db;

    /// url: mongodb://user:password@host:27017/?authSource=admin (credentials stay in the URL, never logged)
    this(string url, string database, bool createIndexes = true) {
        guard("connect", () {
            db = connectMongoDB(url).getDatabase(database);
            if (!createIndexes) return;
            foreach (c; mongoTenantIndexedCollections)
                db[c].createIndex(["tenantId": 1]);
            IndexOptions unique;
            unique.unique = true;
            // Earlier versions made user names unique across all tenants; that index is absent in new databases.
            try db[User.collection].dropIndex("username_1");
            catch (Exception) {}
            db[User.collection].createIndex(["tenantId": 1, "username": 1], unique);
        });
    }

    string kind() const { return "mongodb"; }

    Json[] list(string collection, string tenantId = null) {
        Json[] docs;
        guard("list", () {
            auto filter = tenantId.length ? Bson(["tenantId": Bson(tenantId)]) : Bson.emptyObject;
            foreach (doc; db[collection].find(filter, options(true)))
                docs ~= doc.toJson;
        });
        return docs;
    }

    Json find(string collection, string id) {
        Json result = Json.undefined;
        guard("find", () {
            auto doc = db[collection].findOne(Bson(["_id": Bson(id)]), options(false));
            if (!doc.isNull) result = doc.toJson;
        });
        return result;
    }

    void upsert(string collection, string id, Json document) {
        guard("upsert", () {
            auto doc = Bson.fromJson(document);
            doc["_id"] = Bson(id);
            // Raw "update" command: MongoCollection.replaceOne(upsert) in vibe.d 0.10.7 expects upserted
            // ids to be ObjectIDs, but the business keys used here are strings.
            auto statement = Bson.emptyObject;
            statement["q"] = Bson(["_id": Bson(id)]);
            statement["u"] = doc;
            statement["upsert"] = Bson(true);
            auto cmd = Bson.emptyObject;
            cmd["update"] = Bson(collection);
            cmd["updates"] = Bson([statement]);
            auto reply = db.runCommandChecked(cmd);
            auto writeErrors = reply["writeErrors"];
            if (!writeErrors.isNull && writeErrors.length > 0)
                throw new StorageUnavailableException("mongodb upsert: " ~ writeErrors[0]["errmsg"].get!string);
        });
    }

    bool remove(string collection, string id) {
        bool removed;
        guard("remove", () {
            removed = db[collection].deleteOne(Bson(["_id": Bson(id)])).deletedCount > 0;
        });
        return removed;
    }

    size_t count(string collection) {
        size_t n;
        guard("count", () { n = cast(size_t) db[collection].countDocuments(Bson.emptyObject); });
        return n;
    }

    void batch(scope void delegate() @safe work) { work(); }

    bool healthy() {
        try {
            auto reply = db.runCommandChecked(Bson(["ping": Bson(1)]));
            return reply["ok"].to!double == 1;
        } catch (Exception) {
            return false;
        }
    }

    private static FindOptions options(bool sorted) {
        FindOptions o;
        o.projection = Bson(["_id": Bson(0)]);
        if (sorted) o.sort = Bson(["id": Bson(1)]);
        return o;
    }

    private static void guard(string operation, scope void delegate() @safe action) {
        try action();
        catch (StorageUnavailableException e) throw e;
        catch (Exception e) throw new StorageUnavailableException("mongodb " ~ operation ~ ": " ~ e.msg);
    }
}
