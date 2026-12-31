module uim.ibpconnector.domain.types.service_model;

import std.algorithm : any, canFind, endsWith, filter, map;
import std.array : array;
import std.uni : sicmp;

struct Property
{
    string name, type, label;
    bool isKey, nullable = true;
    bool isMeasure; /// numeric value rather than an attribute
}

struct EntitySet
{
    string name;
    Property[] properties;

    bool has(string property) const @safe { return properties.any!(p => p.name == property); }
    string[] keys() const @safe { return properties.filter!(p => p.isKey).map!(p => p.name).array; }
}

struct FunctionImport
{
    string name, httpMethod;
    string[] parameters;
}

/// What a tenant's $metadata says. Planning areas and master data types differ per tenant,
/// and SAP spells function names differently per service, so both are looked up, never assumed.
struct ServiceModel
{
    EntitySet[] entitySets;
    FunctionImport[] functions;

    inout(EntitySet)* entity(string name) inout @safe return
    {
        foreach (i, ref e; entitySets) if (e.name == name) return &entitySets[i];
        return null;
    }

    const(FunctionImport)* func(string name) const @safe return
    {
        foreach (i, ref f; functions) if (f.name.sicmp(name) == 0) return &functions[i];
        return null;
    }

    /// Data can be written if the service offers <name>Trans.
    bool importable(string name) const @safe { return entity(name ~ "Trans") !is null; }

    /// Planning areas or master data types, without the sets that only serve imports.
    const(EntitySet)[] dataSets() const @safe
    {
        return entitySets.filter!(e => !(e.name == "Message"
            || (e.name.endsWith("Trans") && entity(e.name[0 .. $ - 5]) !is null)
            || (e.name.endsWith("Message") && entity(e.name[0 .. $ - 7]) !is null))).array;
    }
}

@safe unittest
{
    const m = ServiceModel([EntitySet("SAPIBP1"), EntitySet("SAPIBP1Trans"), EntitySet("SAPIBP1Message"),
        EntitySet("Message"), EntitySet("LOCTrans")], [FunctionImport("getTransactionID", "GET")]);
    assert(m.dataSets.map!(e => e.name).array == ["SAPIBP1", "LOCTrans"]);
    assert(m.importable("SAPIBP1") && !m.importable("SAPIBP2"));
    assert(m.func("GetTransactionID").name == "getTransactionID" && m.func("x") is null);
}
