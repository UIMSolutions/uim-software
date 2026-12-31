module uim.platform.cve.persistence.storages.mongo;

import std.algorithm.mutation : reverse;
import std.string : startsWith;
import vibe.data.bson : Bson;
import vibe.data.json : parseJsonString;
import vibe.db.mongo.collection : FindOptions;
import vibe.db.mongo.database : MongoDatabase;
import vibe.db.mongo.mongo : connectMongoDB;
import uim.platform.cve.domain.exceptions : CveException, unavailable;
import uim.platform.cve.ports.storages;

@safe:

/// One MongoDB collection per kind of record with the record id as _id; logs are collections in insertion order.
/// Uses the driver of vibe.d, which yields to other requests while it waits.
class MongoStore : IDocumentStore {
    private MongoDatabase db;

    /// url: mongodb://user:password@host:27017/?authSource=admin
    this(string url, string database) {
        guard({
            db = connectMongoDB(url).getDatabase(database);
            db.runCommandChecked(Bson(["ping": Bson(1)]));
        });
    }

    string kind() const { return "mongodb"; }

    string[] load(string collection) {
        string[] result;
        guard({
            foreach (doc; db[collection].find(Bson.emptyObject, withoutId)) result ~= doc.toJson.toString;
        });
        return result;
    }

    void put(string collection, string id, string document) {
        guard({
            auto doc = Bson.fromJson(parseJsonString(document));
            doc["_id"] = Bson(id);
            // The update command itself: replaceOne of vibe.d 0.10.7 expects the ids of new documents to be ObjectIDs.
            run(Bson(["update": Bson(collection), "updates": Bson([Bson(["q": Bson(["_id": Bson(id)]), "u": doc,
                "upsert": Bson(true)])])]));
        });
    }

    void remove(string collection, string id) {
        guard({
            run(Bson(["delete": Bson(collection), "deletes": Bson([Bson(["q": Bson(["_id": Bson(id)]),
                "limit": Bson(1)])])]));
        });
    }

    void append(string log, string document) {
        guard({ db[log].insertOne(Bson.fromJson(parseJsonString(document))); });
    }

    string[] tail(string log, size_t count) {
        string[] result;
        guard({
            auto options = withoutId;
            options.sort = Bson(["_id": Bson(-1)]);
            options.limit = cast(long) count;
            foreach (doc; db[log].find(Bson.emptyObject, options)) result ~= doc.toJson.toString;
        });
        return result.reverse;
    }

    /// Runs a write command. MongoDB reports failed writes inside of a successful reply.
    private void run(Bson command) {
        auto errors = db.runCommandChecked(command)["writeErrors"];
        if (!errors.isNull && errors.length > 0) throw new Exception(errors[0]["errmsg"].get!string);
    }

    private static FindOptions withoutId() {
        FindOptions o;
        o.projection = Bson(["_id": Bson(0)]);
        return o;
    }

    private static void guard(scope void delegate() @safe work) {
        try work();
        catch (Exception e) throw unavailable("MongoDB: " ~ e.msg);
    }
}
