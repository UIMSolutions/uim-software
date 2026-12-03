/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.persistence.storages.mongo;

import vibe.data.bson;
import vibe.data.json;
import vibe.db.mongo.mongo;
import uim.software.asset_performance.ports.storages;

@safe:

/// MongoDB storage: one Mongo collection per entity collection ("apm_<collection>").
/// Documents: { _id: ObjectId, tenantId, id, body: {...}, updatedAt } with a unique index on (tenantId, id).
class MongoDocumentStorage : IDocumentStorage {
    private MongoClient client;
    private MongoDatabase db;
    private bool[string] indexed;

    this(string url, string database) {
        client = connectMongoDB(url);
        db = client.getDatabase(database);
    }

    string kind() const { return "mongodb"; }

    Json[] list(string collection, string tenant) {
        Json[] r;
        foreach (doc; coll(collection).find(["tenantId": tenant])) r ~= doc["body"].toJson;
        return r;
    }

    Json[] listAll(string collection) {
        Json[] r;
        foreach (doc; coll(collection).find(Bson.emptyObject)) r ~= doc["body"].toJson;
        return r;
    }

    Json get(string collection, string tenant, string id) {
        auto doc = coll(collection).findOne(key(tenant, id));
        return doc.isNull ? Json.undefined : doc["body"].toJson;
    }

    void put(string collection, string tenant, string id, Json document) {
        import std.datetime.systime : Clock;
        Bson d = Bson.emptyObject;
        d["tenantId"] = tenant;
        d["id"] = id;
        d["body"] = Bson.fromJson(document);
        d["updatedAt"] = Bson(BsonDate(Clock.currTime()));
        ReplaceOptions o;
        o.upsert = true;
        coll(collection).replaceOne(key(tenant, id), d, o);
    }

    bool remove(string collection, string tenant, string id) {
        return coll(collection).deleteOne(key(tenant, id)).deletedCount > 0;
    }

    bool ping() {
        try {
            db.runCommand(["ping": 1]);
            return true;
        } catch (Exception) {
            return false;
        }
    }

    private MongoCollection coll(string collection) {
        import std.string : replace;
        auto c = db["apm_" ~ collection.replace("-", "_")];
        if (collection !in indexed) {
            indexed[collection] = true;
            IndexModel m;
            m.add("tenantId", 1).add("id", 1);
            m.options.unique = true;
            c.createIndex(m);
        }
        return c;
    }

    private static string[string] key(string tenant, string id) { return ["tenantId": tenant, "id": id]; }
}
