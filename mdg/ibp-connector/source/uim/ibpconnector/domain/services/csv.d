module uim.ibpconnector.domain.services.csv;

import std.algorithm : canFind, map;
import std.array : appender, join;
import std.conv : text;
import std.string : strip;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.types.table;

/// Reads CSV with a header line; `;` or tab are detected as separators.
/// An empty cell would clear a value in IBP, so it is refused unless `emptyIsNull` says that this is meant.
Table parseCsv(string source, bool emptyIsNull = false) @safe pure
{
    if (source.length >= 3 && source[0 .. 3] == "\xEF\xBB\xBF") source = source[3 .. $];
    const separator = detectSeparator(source);
    Table table;
    string[] record;
    auto field = appender!string;
    bool quoted, wasQuoted;
    size_t line = 1, recordLine = 1;

    void endField() { record ~= wasQuoted ? field.data : field.data.strip; field = appender!string; wasQuoted = false; }
    void endRecord()
    {
        endField();
        scope (exit) { record = null; recordLine = line; }
        if (record.length == 1 && !record[0].length) return; // blank line
        if (!table.fields.length) { table.fields = record; return; }
        if (record.length != table.fields.length)
            throw new ValidationException(text("Line ", recordLine, " has ", record.length,
                " fields, the header has ", table.fields.length));
        Row row;
        foreach (i, name; table.fields)
        {
            if (record[i].length) row[name] = cell(record[i]);
            else if (emptyIsNull) row[name] = Cell.init;
            else throw new ValidationException(text("Line ", recordLine, ": ", name, " is empty. Empty cells clear "
                ~ "the value in SAP IBP; allow that explicitly or fill the cell"));
        }
        table.rows ~= row;
    }

    for (size_t i = 0; i < source.length; ++i)
    {
        const c = source[i];
        if (c == '\n') ++line;
        if (quoted)
        {
            if (c != '"') field.put(c);
            else if (i + 1 < source.length && source[i + 1] == '"') { field.put('"'); ++i; }
            else quoted = false;
        }
        else if (c == '"' && !field.data.strip.length) { quoted = wasQuoted = true; field = appender!string; }
        else if (c == separator) endField();
        else if (c == '\n') endRecord();
        else if (c != '\r') field.put(c);
    }
    if (quoted) throw new ValidationException(text("Line ", recordLine, ": quote is not closed"));
    if (field.data.length || record.length || wasQuoted) endRecord();
    if (!table.fields.length) throw new ValidationException("The CSV data has no header line");
    return table;
}

private char detectSeparator(string source) @safe pure
{
    size_t[3] counts;
    foreach (c; source)
    {
        if (c == '\n') break;
        if (c == ',') ++counts[0];
        else if (c == ';') ++counts[1];
        else if (c == '\t') ++counts[2];
    }
    if (counts[1] > counts[0] && counts[1] >= counts[2]) return ';';
    return counts[2] > counts[0] ? '\t' : ',';
}

string csvLine(const string[] values) @safe pure
{
    return values.map!(v => v.canFind(',') || v.canFind('"') || v.canFind('\n') || v.canFind('\r') || v.canFind(';')
        ? `"` ~ escaped(v) ~ `"` : v).join(",") ~ "\n";
}

string csvLine(const string[] fields, const Row row) @safe pure
{
    string[] values;
    foreach (f; fields)
    {
        const c = f in row;
        values ~= c is null || c.isNull ? "" : c.get;
    }
    return csvLine(values);
}

private string escaped(string v) @safe pure
{
    import std.array : replace;
    return v.replace(`"`, `""`);
}

@safe unittest
{
    import std.exception : assertThrown;

    const t = parseCsv("PRDID;QTY\r\n\"A;\"\"1\"\"\";5\r\n\r\nB;6");
    assert(t.fields == ["PRDID", "QTY"] && t.rows.length == 2);
    assert(t.rows[0]["PRDID"].get == `A;"1"` && t.rows[1]["QTY"].get == "6");
    assertThrown!ValidationException(parseCsv("A,B\n1,"));
    assert(parseCsv("A,B\n1,", true).rows[0]["B"].isNull);
    assertThrown!ValidationException(parseCsv("A,B\n1"));
    assertThrown!ValidationException(parseCsv("A\n\"1"));
    assertThrown!ValidationException(parseCsv(""));
    const back = parseCsv(csvLine(t.fields) ~ csvLine(t.fields, t.rows[0]));
    assert(back.rows[0] == t.rows[0]);
}
