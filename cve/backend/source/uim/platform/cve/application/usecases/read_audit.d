module uim.platform.cve.application.usecases.read_audit;

import uim.platform.cve.application.usecases.access;
import uim.platform.cve.domain;
import uim.platform.cve.ports;

@safe:

class ReadAuditUseCase : IReadAudit {
    private IAuditLog audit;

    this(IAuditLog audit) { this.audit = audit; }

    AuditEntry[] recent(const Principal p) {
        require(p, Scope.Audit);
        return audit.recent;
    }
}
