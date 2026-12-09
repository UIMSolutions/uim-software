/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.purchasing_info_record;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Purchasing info record: price and conditions agreed for a material from a vendor (optionally per plant).
/// The source of default prices when requisitions are converted into purchase orders.
struct PurchasingInfoRecord {
    enum entitySet = "purchasing-info-records";
    enum collection = "siem_info_records";
    enum icon = "sap-icon://sales-quote";

    mixin EntityKey;
    @Required @Column @Ref("materials") string materialId;
    @Required @Column @Ref("vendors") string vendorId;
    @Column @Ref("plants") string plantId;      /// empty: valid for all plants
    string purchasingOrg;
    @Column @Range(0, 1e12) double netPrice = 0;   /// per order unit
    @Code(3) string currency = "EUR";
    string orderUnit = "EA";
    @Range(0, 3650) long leadTimeDays;
    @Range(0, 1e12) double minimumOrderQuantity = 0;
    @Column @DateValue string validTo;
    @LongText string note;
    @Column InfoRecordStatus status = InfoRecordStatus.active;
    mixin AuditTrail;
}
