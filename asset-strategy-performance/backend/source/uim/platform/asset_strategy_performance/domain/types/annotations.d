/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.types.annotations;

/// Field annotations (UDAs) that describe the business meaning of entity fields.
/// They drive validation, the generated $metadata / OpenAPI document and the Fiori UI.

@safe:

/// Mandatory business field.
struct Required {}

/// Shown as a column in list reports.
struct Column {}

/// Managed by the system (identity, tenant, audit trail); never accepted from clients.
struct System {}

/// Long text (rendered as TextArea).
struct LongText {}

/// ISO-8601 date (yyyy-mm-dd).
struct DateValue {}

/// ISO-8601 date-time.
struct DateTimeValue {}

/// Free JSON payload.
struct JsonText {}

/// Reference to another entity set of the same tenant (value help in the UI, integrity check in the backend).
struct Ref {
    string entitySet;
}

/// Inclusive numeric range.
struct Range {
    double min;
    double max;
}

/// Fixed-length uppercase code, e.g. ISO 4217 currency.
struct Code {
    size_t length;
}
