/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.tenant;

import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Tenant (customer) of the service. Every business object and every user belongs to exactly one tenant;
/// the tenant registry itself belongs to the provider. The key is the zone id of XSUAA (zid) or a subdomain.
struct Tenant {
    enum collection = "eam_tenants";

    TenantId id;
    string name;
    string subdomain;
    string contactEmail;
    TenantStatus status = TenantStatus.active;
    string source = "manual";     /// manual | subscription (SAP BTP SaaS provisioning) | bootstrap
    UserId createdBy;
    UserId modifiedBy;
    string createdAt;
    string modifiedAt;
}
