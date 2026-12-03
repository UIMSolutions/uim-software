/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.services.guard;

import uim.software.asset_performance.domain;

@safe:

/// Throws unless the principal holds the permission (enforced in every use case).
void demand(in Principal p, Permission permission) {
    if (p.isAnonymous) throw new AuthenticationException();
    if (!AccessPolicy.allows(p, permission)) throw new AuthorizationException();
}
