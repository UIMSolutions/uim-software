module uim.platform.cve.application.usecases.access;

import uim.platform.cve.domain;
import uim.platform.cve.ports.services;

@safe:

/// Every use case starts with this check, independent of the way it is called.
void require(const Principal p, Scope s) {
    if (!p.userId.length) throw unauthenticated();
    if (!p.has(s)) throw forbidden();
}

/// Handing out rights, or taking over an account or role that has them, needs the same rights.
void requireRights(const Principal p, const Scope[] rights, string field = "rights") {
    if (!covers(p.scopes, rights))
        throw new CveException(ErrorKind.forbidden, "errorRights", [FieldError(field, "errorRights")]);
}

void stampCreated(T)(ref T r, IRandom random, IClock clock, string by) {
    r.id = random.token[0 .. 32];
    r.version_ = 1;
    r.createdAt = r.modifiedAt = clock.iso;
    r.createdBy = r.modifiedBy = by;
}

void stampChanged(T)(ref T r, IClock clock, string by) {
    r.version_++;
    r.modifiedAt = clock.iso;
    r.modifiedBy = by;
}
