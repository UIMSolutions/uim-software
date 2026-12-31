/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.services.file_policy;

@safe:

/// Pure rules of the file storage: file names and content types.

enum size_t maxFileNameLength = 200;

/// Reduces an uploaded file name to a safe display / download name: the last path segment, without control
/// characters, quotes or path separators, at most `maxFileNameLength` bytes (keeping the extension). Returns
/// an empty string when nothing usable is left.
string sanitizeFileName(string name) pure {
    import std.string : lastIndexOf, strip;

    // Browsers (old IE, some clients) send full paths; keep the last segment of either separator.
    auto slash = name.lastIndexOf('/');
    auto backslash = name.lastIndexOf('\\');
    auto cut = slash > backslash ? slash : backslash;
    if (cut >= 0) name = name[cut + 1 .. $];

    string result;
    foreach (dchar ch; name) {
        if (ch < 0x20 || ch == 0x7f || ch == '"' || ch == '<' || ch == '>' || ch == ':' || ch == '*' || ch == '?'
                || ch == '|')
            result ~= '_';
        else {
            import std.utf : encode;
            char[4] buf;
            auto n = encode(buf, ch);
            result ~= buf[0 .. n].idup;
        }
    }
    result = result.strip;
    while (result.length && result[0] == '.') result = result[1 .. $];   // no hidden / "." / ".." names
    if (result.length > maxFileNameLength) {
        auto dot = result.lastIndexOf('.');
        auto ext = dot > 0 && result.length - dot <= 16 ? result[dot .. $] : "";
        result = truncateUtf8(result[0 .. $ - ext.length], maxFileNameLength - ext.length) ~ ext;
    }
    return result;
}

/// A valid MIME type ("type/subtype", token characters only) or "application/octet-stream".
string normalizeContentType(string contentType) pure {
    import std.ascii : isAlphaNum, toLower;
    import std.string : indexOf, strip;

    auto semi = contentType.indexOf(';');
    auto t = (semi >= 0 ? contentType[0 .. semi] : contentType).strip;
    auto slash = t.indexOf('/');
    if (t.length == 0 || t.length > 127 || slash <= 0 || slash == t.length - 1)
        return "application/octet-stream";
    string result;
    foreach (ch; t) {
        if (!(ch.isAlphaNum || ch == '/' || ch == '-' || ch == '+' || ch == '.' || ch == '_'))
            return "application/octet-stream";
        result ~= ch.toLower;
    }
    return result;
}

/// Human readable size: 512 → "512 B", 1536 → "1.5 KB", 5 * 2^20 → "5.0 MB".
string formatBytes(long bytes) pure {
    import std.format : format;

    if (bytes < 1024) return format("%d B", bytes);
    immutable units = ["KB", "MB", "GB", "TB"];
    double v = bytes;
    size_t u;
    v /= 1024;
    while (v >= 1024 && u + 1 < units.length) {
        v /= 1024;
        u++;
    }
    return format("%.1f %s", v, units[u]);
}

private string truncateUtf8(string s, size_t maxBytes) pure {
    if (s.length <= maxBytes) return s;
    auto end = maxBytes;
    while (end > 0 && (s[end] & 0xC0) == 0x80) end--;   // do not split a code point
    return s[0 .. end];
}

unittest {
    assert(sanitizeFileName("report.pdf") == "report.pdf");
    assert(sanitizeFileName("C:\\Users\\x\\evidence.pcap") == "evidence.pcap");
    assert(sanitizeFileName("../../etc/passwd") == "passwd");
    assert(sanitizeFileName("..") == "" && sanitizeFileName("  ") == "" && sanitizeFileName(".bashrc") == "bashrc");
    assert(sanitizeFileName("a\"b<c>.txt") == "a_b_c_.txt");
    assert(sanitizeFileName("Bericht für Müller.docx") == "Bericht für Müller.docx");
    import std.array : replicate;
    auto longName = sanitizeFileName("x".replicate(300) ~ ".log");
    assert(longName.length == maxFileNameLength && longName[$ - 4 .. $] == ".log");
    assert(normalizeContentType("Text/HTML; charset=utf-8") == "text/html");
    assert(normalizeContentType("") == "application/octet-stream");
    assert(normalizeContentType("evil\r\nX: y") == "application/octet-stream");
    assert(formatBytes(512) == "512 B" && formatBytes(1536) == "1.5 KB" && formatBytes(5L << 20) == "5.0 MB");
}
