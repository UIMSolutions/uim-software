/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.presentation.http.files;

import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import uim.platform.asset_strategy_performance.application.usecases.manage_files : FileUpload;
import uim.platform.asset_strategy_performance.domain;

@safe:

/// HTTP helpers of the file storage shared by the REST API and the web UI: reading a multipart upload and
/// writing a download that browsers never render inline.

/// Reads the file of a multipart/form-data request (field `field`) plus the optional form fields
/// description, entitySet and entityId. Returns false when the request carries no file in that field.
bool readUpload(HTTPServerRequest req, string field, out FileUpload upload) @trusted {
    import std.file : read;

    auto part = field in req.files;
    if (part is null) return false;
    upload.name = part.filename.name;
    upload.contentType = part.headers.get("Content-Type", "application/octet-stream");
    upload.content = cast(const(ubyte)[]) read(part.tempPath.toString);
    upload.description = req.form.get("description", "");
    upload.entitySet = req.form.get("entitySet", "");
    upload.entityId = req.form.get("entityId", "");
    return true;
}

/// Sends a stored file as an attachment. The declared content type is informational only: `nosniff`, a
/// sandboxing CSP and `attachment` keep uploaded HTML / SVG from running in the application's origin.
void writeDownload(HTTPServerResponse res, const ref StoredFile file, immutable(ubyte)[] content) {
    res.headers["Content-Disposition"] = contentDisposition(file.name);
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Content-Security-Policy"] = "default-src 'none'; sandbox";
    res.headers["Cache-Control"] = "private, no-store";
    res.headers["X-File-SHA256"] = file.sha256;
    res.writeBody(content, file.contentType.length ? file.contentType : "application/octet-stream");
}

/// RFC 6266 header value with an ASCII fallback and the UTF-8 name (RFC 5987).
string contentDisposition(string name) pure {
    import std.format : format;

    string ascii;
    string encoded;
    foreach (char ch; name) {
        immutable printable = ch >= 0x20 && ch < 0x7f && ch != '"' && ch != '\\';
        ascii ~= printable ? ch : '_';
        if ((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')
                || ch == '.' || ch == '-' || ch == '_' || ch == '~')
            encoded ~= ch;
        else
            encoded ~= format("%%%02X", cast(ubyte) ch);
    }
    if (!ascii.length) ascii = "download";
    return "attachment; filename=\"" ~ ascii ~ "\"; filename*=UTF-8''" ~ encoded;
}

unittest {
    assert(contentDisposition("report.pdf") == `attachment; filename="report.pdf"; filename*=UTF-8''report.pdf`);
    assert(contentDisposition("a b\"ü.txt") == `attachment; filename="a b___.txt"; filename*=UTF-8''a%20b%22%C3%BC.txt`);
}
