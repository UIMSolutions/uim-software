module uim.ibpconnector.domain.types.table;

import std.typecons : Nullable, nullable;

/// One value as text, so decimals keep every digit; null is NULL in SAP IBP.
alias Cell = Nullable!string;
/// Field name -> value.
alias Row = Cell[string];

Cell cell(string value) @safe pure nothrow { return nullable(value); }

struct Table
{
    string[] fields;
    Row[] rows;
}

/// Part of a result; `total` is -1 unless a count was requested.
struct Page
{
    Table table;
    long total = -1;
    alias table this;
}
