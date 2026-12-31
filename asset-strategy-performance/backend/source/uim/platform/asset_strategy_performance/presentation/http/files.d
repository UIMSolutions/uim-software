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

/// HTTP helpers of the file storage shared by the REST API and the web UI: reading a multipart upload,
/// writing a download that browsers never render inline, and an inline preview restricted to formats that
/// cannot carry active content (raster images, plain text).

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

/// Shows a stored file inline in the browser when its content is a raster image (PNG, JPEG, GIF, WebP) or
/// UTF-8 plain text. The type is taken from the content itself (magic bytes), never from the declared content
/// type, and the response keeps `nosniff` and the sandboxing CSP. Anything else is sent as a download.
void writePreview(HTTPServerResponse res, const ref StoredFile file, immutable(ubyte)[] content) {
    auto type = previewType(file.name, content);
    if (!type.length) {
        writeDownload(res, file, content);
        return;
    }
    res.headers["Content-Disposition"] = contentDisposition(file.name, true);
    res.headers["X-Content-Type-Options"] = "nosniff";
    res.headers["Content-Security-Policy"] = "default-src 'none'; img-src 'self'; style-src 'unsafe-inline'; sandbox";
    res.headers["Cache-Control"] = "private, no-store";
    res.headers["X-File-SHA256"] = file.sha256;
    res.writeBody(content, type);
}

/// True if the file name suggests a previewable format (decides whether the UI offers a preview; the
/// content is checked again by `previewType` when the preview is requested).
bool mayPreview(string name) pure nothrow {
    switch (extensionOf(name)) {
    case "png", "jpg", "jpeg", "gif", "webp", "txt", "log", "csv", "md", "json", "xml", "yaml", "yml":
        return true;
    default:
        return false;
    }
}

/// Safe content type for an inline preview, or "" when the content is not a recognised raster image or valid
/// UTF-8 text. SVG and HTML are never previewed: they can carry scripts.
string previewType(string name, const(ubyte)[] content) pure nothrow {
    static bool startsWith(const(ubyte)[] data, const(ubyte)[] magic) pure nothrow {
        return data.length >= magic.length && data[0 .. magic.length] == magic;
    }

    if (!mayPreview(name) || !content.length) return "";
    if (startsWith(content, [0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A])) return "image/png";
    if (startsWith(content, [0xFF, 0xD8, 0xFF])) return "image/jpeg";
    if (startsWith(content, cast(const(ubyte)[]) "GIF87a") || startsWith(content, cast(const(ubyte)[]) "GIF89a"))
        return "image/gif";
    if (content.length >= 12 && content[0 .. 4] == cast(const(ubyte)[]) "RIFF" && content[8 .. 12] == cast(const(ubyte)[]) "WEBP")
        return "image/webp";
    switch (extensionOf(name)) {
    case "png", "jpg", "jpeg", "gif", "webp":
        return ""; // image extension, but not image content
    default:
        break;
    }
    foreach (b; content)
        if (b == 0) return "";
    try {
        import std.utf : validate;

        validate(cast(const(char)[]) content);
    } catch (Exception) {
        return "";
    }
    return "text/plain; charset=utf-8";
}

private string extensionOf(string name) pure nothrow {
    import std.ascii : toLower;

    foreach_reverse (i, ch; name)
        if (ch == '.') {
            string ext;
            foreach (c; name[i + 1 .. $]) ext ~= toLower(c);
            return ext;
        } else if (ch == '/' || ch == '\\')
            break;
    return "";
}

/// RFC 6266 header value with an ASCII fallback and the UTF-8 name (RFC 5987).
string contentDisposition(string name, bool inline = false) pure {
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
    return (inline ? "inline" : "attachment") ~ "; filename=\"" ~ ascii ~ "\"; filename*=UTF-8''" ~ encoded;
}

unittest {
    assert(contentDisposition("report.pdf") == `attachment; filename="report.pdf"; filename*=UTF-8''report.pdf`);
    assert(contentDisposition("photo.png", true) == `inline; filename="photo.png"; filename*=UTF-8''photo.png`);
    assert(contentDisposition("a b\"ü.txt") == `attachment; filename="a b___.txt"; filename*=UTF-8''a%20b%22%C3%BC.txt`);
}

unittest {
    immutable(ubyte)[] png = [0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A, 0, 0];
    assert(previewType("pump.PNG", png) == "image/png");
    assert(previewType("pump.jpg", [0xFF, 0xD8, 0xFF, 0xE0]) == "image/jpeg");
    assert(previewType("readings.csv", cast(const(ubyte)[]) "a;b\n1;2") == "text/plain; charset=utf-8");
    // the extension decides nothing on its own
    assert(previewType("fake.png", cast(const(ubyte)[]) "<script>alert(1)</script>") == "");
    assert(previewType("page.html", cast(const(ubyte)[]) "<p>hi</p>") == "");
    assert(previewType("drawing.svg", cast(const(ubyte)[]) "<svg/>") == "");
    assert(previewType("binary.txt", [0x41, 0x00, 0x42]) == "");
    assert(previewType("latin1.txt", [0x41, 0xE4, 0x42]) == "");
    assert(mayPreview("a.jpeg") && !mayPreview("a.pdf") && !mayPreview("noext"));
}
