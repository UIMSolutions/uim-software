/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.presentation.web;

/// Server-side rendered web UI: tabler.io + htmx, vibe.d Diet templates from views/.
public {
    import uim.platform.siem.presentation.web.models;
    import uim.platform.siem.presentation.web.forms;
    import uim.platform.siem.presentation.web.session;
    import uim.platform.siem.presentation.web.controller;
    import uim.platform.siem.presentation.web.file_pages;
    import uim.platform.siem.presentation.web.admin_pages;
}
