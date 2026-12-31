module uim.platform.cve.presentation.http.services;

import uim.platform.cve.infrastructure.configuration : AppConfig, MessageCatalogs;
import uim.platform.cve.ports.services : IClock;
import uim.platform.cve.ports.usecases : UseCases;

@safe:

/// Everything the presentation layer works with.
struct Services {
    AppConfig config;
    MessageCatalogs messages;
    IClock clock;
    UseCases cases;

    /// Users are managed here, not by SAP BTP.
    bool local() const { return config.auth.mode == "local"; }
}
