/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.domain.services.plm_engine;

import std.algorithm.searching : canFind;
import std.ascii : isDigit, isUpper, isLower;
import std.conv : ConvException, to;
import std.math : isFinite;
import std.string : strip, indexOf;
import uim.platform.plm.domain.entities;
import uim.platform.plm.domain.enumerations;
import uim.platform.plm.domain.services.validator : isoToUnix;
import uim.platform.plm.domain.types;

@safe:

/// Component line of a BOM or ingredient line of a recipe.
struct ItemLine {
    string productId;
    double quantity = 1;
    string unit;
}

/// Line of a multi-level BOM explosion.
struct ExplosionLine {
    long level;               /// 1 = direct component
    string productId;
    string parentId;
    double quantity;          /// per base quantity of the parent BOM
    double totalQuantity;     /// cumulated over all levels, per one piece of the exploded product
    string bomId;             /// BOM the line comes from
    bool cycle;               /// the product already appears above (structure is cut here)
}

/// Product lifecycle rules that need no repositories (pure functions).
struct PlmEngine {
    /// Parses "<key>[:<quantity>[ <unit>]]" entries separated by ',', ';' or line breaks.
    /// Entries with an invalid quantity are returned in `invalid`.
    static ItemLine[] parseLines(string text, out string[] invalid) {
        ItemLine[] lines;
        foreach (entry; splitList(text)) {
            ItemLine line;
            immutable colon = entry.indexOf(':');
            line.productId = (colon < 0 ? entry : entry[0 .. colon]).strip;
            if (colon >= 0) {
                auto rest = entry[colon + 1 .. $].strip;
                immutable space = rest.indexOf(' ');
                auto amount = space < 0 ? rest : rest[0 .. space];
                line.unit = space < 0 ? "" : rest[space + 1 .. $].strip;
                try {
                    line.quantity = amount.to!double;
                } catch (ConvException) {
                    line.quantity = double.nan;
                }
                if (!line.quantity.isFinite || line.quantity <= 0) {
                    invalid ~= entry;
                    continue;
                }
            }
            if (!line.productId.length) {
                invalid ~= entry;
                continue;
            }
            lines ~= line;
        }
        return lines;
    }

    /// Lines without the invalid ones.
    static ItemLine[] parseLines(string text) {
        string[] ignored;
        return parseLines(text, ignored);
    }

    /// Canonical text of lines: "PRD-1:2,PRD-2:0.5 kg".
    static string formatLines(const ItemLine[] lines) {
        import std.format : format;

        string[] parts;
        foreach (l; lines)
            parts ~= l.productId ~ ":" ~ format("%g", l.quantity) ~ (l.unit.length ? " " ~ l.unit : "");
        return joinList(parts);
    }

    /// Next revision: "A" → "B", "Z" → "AA", "01" → "02", "1.9" → "1.10", "" → "A".
    static string nextRevision(string revision) pure {
        auto r = revision.strip;
        if (!r.length) return "A";
        size_t i = r.length;
        if (r[$ - 1].isDigit) {
            while (i > 0 && r[i - 1].isDigit) i--;
            auto digits = r[i .. $];
            auto next = (digits.to!ulong + 1).to!string;
            while (next.length < digits.length) next = "0" ~ next;
            return r[0 .. i] ~ next;
        }
        if (r[$ - 1].isUpper || r[$ - 1].isLower) {
            immutable upper = r[$ - 1].isUpper;
            immutable first = upper ? 'A' : 'a', last = upper ? 'Z' : 'z';
            char[] s = r.dup;
            long k = cast(long) s.length - 1;
            while (k >= 0 && s[k] == last) s[k--] = first;
            if (k >= 0 && ((upper && s[k].isUpper) || (!upper && s[k].isLower)))
                s[k]++;
            else
                s = s[0 .. k + 1] ~ first ~ s[k + 1 .. $];
            return s.idup;
        }
        return r ~ ".1";
    }

    /// True if `product` (directly or indirectly) contains itself when it gets the given components.
    /// `componentsOf` returns the component products of the other products' BOMs.
    static bool createsCycle(string product, const string[] components,
            scope string[] delegate(string) @safe componentsOf) {
        bool[string] visited;
        string[] stack = components.dup;
        while (stack.length) {
            auto current = stack[$ - 1];
            stack = stack[0 .. $ - 1];
            if (current == product) return true;
            if (current in visited) continue;
            visited[current] = true;
            stack ~= componentsOf(current);
        }
        return false;
    }

    /// Multi-level explosion of a product along the given BOM per product (depth-first, BOM order).
    /// `bomOf` returns false for products without a BOM (purchased parts, raw materials).
    static ExplosionLine[] explode(string product,
            scope bool delegate(string, out BillOfMaterial) @safe bomOf, long maxDepth = 25) {
        ExplosionLine[] result;
        void walk(string parent, double factor, long level, string[] path) @safe {
            BillOfMaterial bom;
            if (level > maxDepth || !bomOf(parent, bom)) return;
            immutable base = bom.baseQuantity > 0 ? bom.baseQuantity : 1;
            foreach (line; parseLines(bom.components)) {
                ExplosionLine x;
                x.level = level;
                x.productId = line.productId;
                x.parentId = parent;
                x.quantity = line.quantity;
                x.totalQuantity = factor * line.quantity / base;
                x.bomId = bom.id;
                x.cycle = path.canFind(line.productId);
                result ~= x;
                if (!x.cycle) walk(line.productId, x.totalQuantity, level + 1, path ~ line.productId);
            }
        }
        walk(product, 1, 1, [product]);
        return result;
    }

    /// Open change requests: not yet implemented, closed, rejected or cancelled.
    static bool isOpen(ChangeStatus s) pure nothrow {
        with (ChangeStatus) return s == draft || s == submitted || s == inReview || s == approved;
    }

    static bool isOpen(CollaborationStatus s) pure nothrow {
        with (CollaborationStatus) return s == open || s == inProgress;
    }

    /// Due date passed and the work item is still open. A date is due at the end of the day (UTC).
    static bool isOverdue(T)(const ref T item, long nowUnix) if (__traits(hasMember, T, "dueDate")) {
        if (!isOpen(item.status)) return false;
        immutable due = isoToUnix(item.dueDate);
        return due != long.min && due + 86_399 < nowUnix;
    }

    /// Product statuses in which it may be used as a component of a released BOM.
    static bool usable(ProductStatus s) pure nothrow {
        return s == ProductStatus.released || s == ProductStatus.phaseOut;
    }

    /// Days between two ISO timestamps (fractional), or NaN.
    static double daysBetween(string from, string to) pure nothrow {
        immutable a = isoToUnix(from), b = isoToUnix(to);
        return a == long.min || b == long.min ? double.nan : (b - a) / 86_400.0;
    }
}

/// Entries of a list field: separated by ',', ';' or a line break; a JSON array of strings is accepted as well.
string[] splitList(string text) pure {
    string[] result;
    string current;
    void add() {
        auto s = current.strip;
        if (s.length && !result.canFind(s)) result ~= s;
        current = null;
    }
    foreach (char c; text) {
        if (c == ',' || c == ';' || c == '\n') add();
        else if (c != '[' && c != ']' && c != '"') current ~= c;
    }
    add();
    return result;
}

string joinList(const string[] items) pure {
    import std.array : join;
    return items.join(",");
}

unittest {
    assert(splitList(" a, b;c\nb") == ["a", "b", "c"]);
    assert(splitList(`["S-1","S-2"]`) == ["S-1", "S-2"]);
    assert(splitList("").length == 0);

    string[] invalid;
    auto lines = PlmEngine.parseLines("PRD-1:2, PRD-2:0.5 kg; PRD-3, PRD-4:-1, PRD-5:x", invalid);
    assert(lines.length == 3 && lines[1].quantity == 0.5 && lines[1].unit == "kg" && lines[2].quantity == 1);
    assert(invalid == ["PRD-4:-1", "PRD-5:x"]);
    assert(PlmEngine.formatLines(lines) == "PRD-1:2,PRD-2:0.5 kg,PRD-3:1");

    assert(PlmEngine.nextRevision("A") == "B" && PlmEngine.nextRevision("Z") == "AA");
    assert(PlmEngine.nextRevision("AZ") == "BA" && PlmEngine.nextRevision("b") == "c");
    assert(PlmEngine.nextRevision("01") == "02" && PlmEngine.nextRevision("9") == "10");
    assert(PlmEngine.nextRevision("1.9") == "1.10" && PlmEngine.nextRevision("") == "A");
    assert(PlmEngine.nextRevision("REV-") == "REV-.1");

    // A ← B ← C: giving C the component A closes a cycle.
    string[][string] graph = ["A": ["B"], "B": ["C"]];
    auto componentsOf = (string p) @safe => graph.get(p, null);
    assert(PlmEngine.createsCycle("C", ["A"], componentsOf));
    assert(!PlmEngine.createsCycle("D", ["A"], componentsOf));
    assert(PlmEngine.createsCycle("A", ["A"], componentsOf));

    BillOfMaterial[string] boms;
    BillOfMaterial b1, b2;
    b1.id = "BOM-1"; b1.productId = "BIKE"; b1.components = "FRAME:1, WHEEL:2";
    b2.id = "BOM-2"; b2.productId = "WHEEL"; b2.baseQuantity = 2; b2.components = "SPOKE:64, RIM:2";
    boms["BIKE"] = b1;
    boms["WHEEL"] = b2;
    auto bomOf = (string p, out BillOfMaterial b) @safe {
        if (auto x = p in boms) { b = *x; return true; }
        return false;
    };
    auto x = PlmEngine.explode("BIKE", bomOf);
    assert(x.length == 4);
    assert(x[1].productId == "WHEEL" && x[2].productId == "SPOKE" && x[2].level == 2 && x[2].totalQuantity == 64);
    assert(x[3].totalQuantity == 2);

    ChangeRequest cr;
    cr.dueDate = "2026-12-05";
    assert(!PlmEngine.isOverdue(cr, isoToUnix("2026-12-05T20:00:00Z")));
    assert(PlmEngine.isOverdue(cr, isoToUnix("2026-12-06T00:00:00Z")));
    cr.status = ChangeStatus.implemented;
    assert(!PlmEngine.isOverdue(cr, isoToUnix("2026-12-06T00:00:00Z")));
    assert(PlmEngine.daysBetween("2026-12-01T00:00:00Z", "2026-12-03T12:00:00Z") == 2.5);
}
