module uim.platform.cve.presentation.web.pages;

import vibe.http.router : URLRouter;
import uim.platform.cve.domain;
import uim.platform.cve.presentation.http.guard : Guard;
import uim.platform.cve.presentation.http.services;
import uim.platform.cve.presentation.web.account_pages;
import uim.platform.cve.presentation.web.admin_pages;
import uim.platform.cve.presentation.web.models;
import uim.platform.cve.presentation.web.pipeline;
import uim.platform.cve.presentation.web.record_pages;

@safe:

/// The server-rendered user interface.
class WebPages {
    this(Services s, URLRouter router, Guard guard) {
        auto pipeline = new WebPipeline(s, guard);
        new AccountPages(s, router, pipeline);
        new RecordPages(s, router, pipeline);
        new AdminPages(s, router, pipeline);
    }
}
