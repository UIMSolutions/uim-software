/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module tests.runner;

// Unit tests run before main when built with `dub test` (configuration "unittest").
void main() {
    import std.stdio : writeln;
    writeln("All asset-performance unit tests passed.");
}
