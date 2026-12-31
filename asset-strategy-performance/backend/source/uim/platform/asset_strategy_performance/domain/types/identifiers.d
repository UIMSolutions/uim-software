/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.asset_strategy_performance.domain.types.identifiers;

@safe:

alias LocationId = string;
alias ModelId = string;
alias EquipmentId = string;
alias FunctionId = string;
alias FailureModeId = string;
alias AssessmentId = string;
alias InstructionId = string;
alias IndicatorId = string;
alias NotificationId = string;
alias RoleId = string;
alias FileId = string;
alias TenantId = string;
alias UserId = string;

/// Tenant used for local development and bootstrap data; also the provider tenant that operates the platform
/// (tenant administration) unless configured otherwise.
enum TenantId defaultTenant = "default";

/// Username of system postings (derived equipment values, housekeeping).
enum string systemActor = "system";

/// Keys supplied by clients: 1..64 letters, digits, '.', '_', '-' or ':' (usable in URLs and key lists).
bool isValidKey(string key) pure nothrow {
    import std.ascii : isAlphaNum;

    if (!key.length || key.length > 64) return false;
    foreach (char c; key)
        if (!(c.isAlphaNum || c == '.' || c == '_' || c == '-' || c == ':')) return false;
    return key != "new";
}

unittest {
    assert(isValidKey("EQ-1001") && isValidKey("urn:asset:pump:P-101"));
    assert(!isValidKey("") && !isValidKey("a/b") && !isValidKey("a,b") && !isValidKey("new"));
}
