/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.defense.application.usecases.manage_profile;

import std.string : strip;
import vibe.data.json : Json;
import uim.platform.defense.application.dtos;
import uim.platform.defense.application.services;
import uim.platform.defense.domain;
import uim.platform.defense.ports;

@safe:

/// The own profile of a signed-in user. Only personal data can be changed here; user name, roles and
/// state belong to the administration, the password to the authentication use case.
class ManageProfileUseCase : IManageProfile {
    private IUserRepository users;
    private IAuditLog audit;
    private IClock clock;

    this(IUserRepository users, IAuditLog audit, IClock clock) {
        this.users = users;
        this.audit = audit;
        this.clock = clock;
    }

    User get(const ref Principal actor) {
        if (!actor.authenticated) throw new AuthenticationException();
        User user;
        // With XSUAA the identities live in the SAP identity provider.
        if (!users.tryFindById(actor.userId, user))
            throw new DefenseException(ErrorKind.forbidden, "error.localLoginDisabled");
        return user;
    }

    User update(const ref Principal actor, Json payload) {
        auto user = get(actor);
        user.displayName = textOf(payload, "displayName", user.displayName).strip;
        user.email = textOf(payload, "email", user.email).strip;
        user.language = textOf(payload, "language", user.language);
        auto errors = checkProfile(user);
        if (errors.length) throw new ValidationException(errors);
        user.modifiedBy = user.username;
        user.modifiedAt = clock.nowIso();
        users.save(user);
        audit.record(AuditEvent(clock.nowIso(), user.tenantId, user.username, "iam.profile.update", user.username, true, ""));
        return user;
    }
}
