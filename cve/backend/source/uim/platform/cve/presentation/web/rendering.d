/// Lists and forms in the same way for all kinds of objects.
module uim.platform.cve.presentation.web.rendering;

import std.algorithm.comparison : min;
import std.conv : to;
import vibe.http.server : render;
import vibe.textfilter.urlencode : urlEncode;
import uim.platform.cve.domain;
import uim.platform.cve.presentation.http.guard : statusOf;
import uim.platform.cve.presentation.web.form_mapper;
import uim.platform.cve.presentation.web.models;
import uim.platform.cve.presentation.web.pipeline;

@safe:

private enum pageSize = 50;

/// Shows one page of the records, as a full page or only the rows.
void sendList(T)(ref WebContext ctx, string title, ListView view, T[] records, scope Row delegate(T) @safe toRow) {
    size_t skip;
    try skip = ctx.query("skip").length ? ctx.query("skip").to!uint : 0;
    catch (Exception) throw invalid(FieldError("skip", "errorValue"));
    skip = min(skip, records.length);
    immutable end = min(skip + pageSize, records.length);
    foreach (r; records[skip .. end]) view.rows ~= toRow(r);
    view.total = records.length;
    view.from = records.length ? skip + 1 : 0;
    view.to = end;
    view.search = ctx.query("search");

    string link(size_t target) {
        auto href = view.path ~ "?skip=" ~ target.to!string;
        foreach (name; ["search", "severity", "status"])
            if (ctx.query(name).length) href ~= "&" ~ name ~ "=" ~ urlEncode(ctx.query(name));
        return href;
    }
    if (skip) view.previousHref = link(skip > pageSize ? skip - pageSize : 0);
    if (end < records.length) view.nextHref = link(end);

    auto page = ctx.page;
    page.title = title;
    if (ctx.partial) () @trusted { ctx.res.render!("rows.dt", page, view); }();
    else () @trusted { ctx.res.render!("list.dt", page, view); }();
}

void sendForm(ref WebContext ctx, string title, FormView view) {
    auto page = ctx.page;
    page.title = title;
    if (!view.submit.length) view.submit = page.t(view.isNew ? "create" : "save");
    if (ctx.partial) () @trusted { ctx.res.render!("form_body.dt", page, view); }();
    else () @trusted { ctx.res.render!("form.dt", page, view); }();
}

/// Runs the change of a sent form. On errors the form is shown again with the input.
void submitForm(ref WebContext ctx, FormView view, scope void delegate() @safe work) {
    try work();
    catch (CveException e) {
        if (e.kind == ErrorKind.unauthenticated && e.messageKey == "errorSession") throw e;
        if (e.kind == ErrorKind.notFound || e.kind == ErrorKind.unavailable) throw e;
        ctx.res.statusCode = statusOf(e.kind);
        showInput(view.fields, ctx.req.form, e, ctx.page);
        view.error = ctx.page.t(e.messageKey);
        view.version_ = versionOf(ctx, 0);
        sendForm(ctx, "", view);
    }
}

/// The version that was shown in the form (optimistic locking).
long versionOf(ref WebContext ctx, long fallback = -1) {
    try return ctx.req.form.get("version", "").to!long;
    catch (Exception) {
        if (fallback >= 0) return fallback;
        throw invalid(FieldError("version", "errorRequired"));
    }
}

/// Options for all values of an enumeration.
Option[] optionsOf(E)(const Page page, bool delegate(E) @safe allowed = null) {
    import std.traits : EnumMembers;
    Option[] result;
    foreach (e; [EnumMembers!E]) if (allowed is null || allowed(e)) result ~= Option(code(e), page.codeText(e));
    return result;
}

Option[] selected(Option[] options, string value) {
    foreach (ref o; options) o.selected = o.value == value;
    return options;
}
