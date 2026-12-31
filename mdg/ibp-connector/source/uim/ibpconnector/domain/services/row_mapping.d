module uim.ibpconnector.domain.services.row_mapping;

import std.conv : ConvException, to;
import std.traits : FieldNameTuple, getUDAs, hasUDA;
import std.typecons : Nullable;
import uim.ibpconnector.domain.exceptions.business_exception;
import uim.ibpconnector.domain.types.table;

/// Names the IBP field of a struct member; without it the member name is used.
struct ibpField { string name; }

/// The IBP fields of a struct, usable as `$select`.
string[] fieldsOf(T)() @safe
{
    string[] names;
    static foreach (member; FieldNameTuple!T) names ~= nameOf!(T, member);
    return names;
}

/// Rows as structs, for typed vibe.d REST interfaces. NULL needs a Nullable member.
T[] rowsAs(T)(const Row[] rows) @safe
{
    T[] result;
    foreach (row; rows)
    {
        T item;
        static foreach (member; FieldNameTuple!T)
        {{
            enum name = nameOf!(T, member);
            alias F = typeof(__traits(getMember, item, member));
            const value = name in row;
            if (value is null) throw new ValidationException("Field " ~ name ~ " is missing in the result");
            try
            {
                static if (is(F == Nullable!U, U))
                {
                    if (!value.isNull) __traits(getMember, item, member) = value.get.to!U;
                }
                else
                {
                    if (value.isNull) throw new ValidationException("Field " ~ name ~ " is NULL");
                    __traits(getMember, item, member) = value.get.to!F;
                }
            }
            catch (ConvException e)
                throw new ValidationException("Field " ~ name ~ ": '" ~ value.get ~ "' is not a " ~ F.stringof);
        }}
        result ~= item;
    }
    return result;
}

/// Structs as rows for an import.
Row[] toRows(T)(const T[] items) @safe
{
    Row[] rows;
    foreach (item; items)
    {
        Row row;
        static foreach (member; FieldNameTuple!T)
        {{
            const value = __traits(getMember, item, member);
            static if (is(typeof(__traits(getMember, T.init, member)) == Nullable!U, U))
                row[nameOf!(T, member)] = value.isNull ? Cell.init : cell(plain(value.get));
            else
                row[nameOf!(T, member)] = cell(plain(value));
        }}
        rows ~= row;
    }
    return rows;
}

private string plain(V)(const V value) @safe
{
    import std.format : format;
    import std.traits : isFloatingPoint;
    import std.string : stripRight;

    // no exponents: IBP decimals are plain digits
    static if (isFloatingPoint!V) return format!"%.6f"(value).stripRight("0").stripRight(".");
    else return value.to!string;
}

private template nameOf(T, string member)
{
    static if (hasUDA!(__traits(getMember, T, member), ibpField))
        enum nameOf = getUDAs!(__traits(getMember, T, member), ibpField)[0].name;
    else
        enum nameOf = member;
}

@safe unittest
{
    import std.exception : assertThrown;

    struct Demand
    {
        @ibpField("PRDID") string product;
        @ibpField("CONSENSUSDEMAND") Nullable!double quantity;
    }

    assert(fieldsOf!Demand == ["PRDID", "CONSENSUSDEMAND"]);
    auto items = rowsAs!Demand([["PRDID": cell("A"), "CONSENSUSDEMAND": cell("12.5")],
        ["PRDID": cell("B"), "CONSENSUSDEMAND": Cell.init]]);
    assert(items[0].quantity.get == 12.5 && items[1].quantity.isNull);
    const back = toRows(items);
    assert(back[0]["CONSENSUSDEMAND"].get == "12.5" && back[1]["CONSENSUSDEMAND"].isNull);
    assertThrown!ValidationException(rowsAs!Demand([["PRDID": cell("A")]]));
    assertThrown!ValidationException(rowsAs!Demand([["PRDID": Cell.init, "CONSENSUSDEMAND": Cell.init]]));
}
