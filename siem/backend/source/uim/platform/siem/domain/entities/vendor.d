/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.vendor;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Vendor (supplier) master: who materials are purchased from.
struct Vendor {
    enum entitySet = "vendors";
    enum collection = "siem_vendors";
    enum icon = "sap-icon://supplier";

    mixin EntityKey;
    @Required @Column string vendorNumber;
    @Required @Column string name;
    @Column @Code(2) string country;
    @Column string city;
    string email;
    string phone;
    string purchasingOrg;
    @Code(3) string currency = "EUR";
    string paymentTerms;                    /// e.g. NT30
    string incoterms;                       /// e.g. FCA, DAP
    @LongText string notes;
    @Column VendorStatus status = VendorStatus.active;
    mixin AuditTrail;
}
