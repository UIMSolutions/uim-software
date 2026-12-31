module uim.ibpconnector.domain.services.import_rules;

import std.algorithm : all, any, canFind, endsWith, max, startsWith;
import std.ascii : isAlpha, isAlphaNum, isDigit;
import std.conv : text;
import std.datetime.date : DateTime, TimeException;
import std.range : chunks;
import uim.ibpconnector.domain.enumerations.data_kind;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.types.import_request;
import uim.ibpconnector.domain.types.service_model;
import uim.ibpconnector.domain.types.table;

/// Names become part of URLs and JSON keys, so only identifiers are accepted.
string requireName(string name, string what) @safe pure
{
    if (!name.length || !(name[0].isAlpha || name[0] == '_') || !name.all!(c => c.isAlphaNum || c == '_'))
        throw new ValidationException(what ~ " '" ~ name ~ "' is not a valid name");
    return name;
}

bool isTimestampField(string name) @safe pure
{
    return name.startsWith("PERIODID") && name.endsWith("_TSTAMP");
}

/// Everything that can be checked before data leaves the connector.
void checkImport(const ImportRequest r, const ServiceModel model) @safe
{
    static void refuse(T...)(T parts) { throw new ValidationException(text(parts)); }

    requireName(r.target, "Target");
    if (!model.importable(r.target))
        throw new NotFoundException(text("SAP IBP offers no import for ", r.target, ". ",
            r.kind == DataKind.planning ? "Check the planning area and the global parameter PLANNINGAREA"
                : "Virtual and reference master data types cannot be imported"));
    if (!r.rows.length) refuse("There are no rows to import");
    if (r.transactionName.length > 60) refuse("The transaction name is longer than 60 characters");

    const fields = r.attributes ~ r.keyFigures;
    bool[string] seen;
    foreach (f; fields)
    {
        requireName(f, "Field");
        if (f in seen) refuse("Field ", f, " is listed twice");
        seen[f] = true;
    }
    const known = model.entity(r.target);
    if (known !is null && known.properties.length)
        foreach (f; fields)
            if (!known.has(f)) refuse(r.target, " has no field ", f);

    const(string)[] required;
    if (r.kind == DataKind.planning)
    {
        if (!r.keyFigures.length) refuse("Name at least one key figure");
        if (!r.attributes.any!(a => isTimestampField(a)))
            refuse("A period field such as PERIODID4_TSTAMP is required");
        if (r.planningAreaId.length || r.deleteEntries)
            refuse("Deleting entries and a separate planning area apply to master data only");
        required = r.attributes;
    }
    else
    {
        if (r.keyFigures.length || r.scenarioId.length) refuse("Key figures and scenarios do not apply to master data");
        if ((r.planningAreaId.length > 0) != (r.versionId.length > 0))
            refuse("Version-specific master data needs both planning area and version");
        if (known !is null) required = known.keys;
        foreach (k; required) if (!r.attributes.canFind(k)) refuse("Key field ", k, " is missing");
    }

    foreach (i, row; r.rows)
    {
        if (row.length != fields.length)
            foreach (name; row.byKey) if (name !in seen) refuse("Row ", i + 1, ": unexpected field ", name);
        foreach (f; fields)
        {
            const value = f in row;
            if (value is null)
                refuse("Row ", i + 1, ": ", f, " is missing. Send null to clear a value on purpose");
            if (value.isNull)
            {
                if (required.canFind(f)) refuse("Row ", i + 1, ": ", f, " must not be empty");
                continue;
            }
            if (isTimestampField(f) && !isTimestamp(value.get))
                refuse("Row ", i + 1, ": ", f, " must look like 2026-01-31T00:00:00, got '", value.get, "'");
            if (r.keyFigures.canFind(f) && !isDecimal(value.get))
                refuse("Row ", i + 1, ": ", f, " must be a number such as 1234.5, got '", value.get, "'");
        }
    }
}

/// SAP recommends at most 5000 key figure values or master data records per request.
size_t rowsPerRequest(const ImportRequest r, size_t valuesPerRequest) @safe pure
{
    return max(1, valuesPerRequest / max(1, r.keyFigures.length));
}

private bool isTimestamp(string s) @safe
{
    if (s.length != 19) return false;
    try { DateTime.fromISOExtString(s); return true; }
    catch (TimeException) return false;
}

private bool isDecimal(string s) @safe pure
{
    if (s.length && s[0] == '-') s = s[1 .. $];
    size_t digits, points;
    foreach (c; s)
        if (c.isDigit) ++digits;
        else if (c == '.') ++points;
        else return false;
    return digits > 0 && points <= 1 && s[$ - 1] != '.';
}

@safe unittest
{
    import std.exception : assertThrown, collectExceptionMsg;

    const model = ServiceModel([
        EntitySet("PA", [Property("PRDID"), Property("PERIODID4_TSTAMP"), Property("QTY")]), EntitySet("PATrans"),
        EntitySet("LOC", [Property("LOCID", "", "", true), Property("LOCDESCR")]), EntitySet("LOCTrans")]);
    ImportRequest r = {kind: DataKind.planning, target: "PA", attributes: ["PRDID", "PERIODID4_TSTAMP"],
        keyFigures: ["QTY"], rows: [["PRDID": cell("A"), "PERIODID4_TSTAMP": cell("2026-01-01T00:00:00"),
        "QTY": cell("-1.50")]]};
    checkImport(r, model);
    assert(rowsPerRequest(r, 5000) == 5000);

    void bad(string field, Cell value)
    {
        auto copy = r;
        copy.rows = [r.rows[0].dup];
        copy.rows[0][field] = value;
        assertThrown!ValidationException(checkImport(copy, model), field);
    }
    bad("QTY", cell("1,5"));
    bad("QTY", cell("1."));
    bad("PERIODID4_TSTAMP", cell("2026-02-30T00:00:00"));
    bad("PRDID", Cell.init);
    bad("TYPO", cell("1"));

    // a missing attribute would silently delete the value in IBP
    ImportRequest m = {kind: DataKind.master, target: "LOC", attributes: ["LOCID", "LOCDESCR"],
        rows: [["LOCID": cell("1")]]};
    assertThrown!ValidationException(checkImport(m, model));
    m.rows[0]["LOCDESCR"] = Cell.init;
    checkImport(m, model);
    m.versionId = "V";
    assertThrown!ValidationException(checkImport(m, model));
    m.target = "NOPE";
    assertThrown!NotFoundException(checkImport(m, model));
    assertThrown!ValidationException(requireName("A/../B", "Target"));
}
