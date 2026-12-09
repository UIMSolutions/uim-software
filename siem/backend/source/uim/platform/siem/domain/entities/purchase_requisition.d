/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.siem.domain.entities.purchase_requisition;

import uim.platform.siem.domain.entities.base;
import uim.platform.siem.domain.enumerations;
import uim.platform.siem.domain.types;

@safe:

/// Purchase requisition: internal request to procure a quantity of a material by a date.
/// Released by a purchasing manager and converted into a purchase order.
struct PurchaseRequisition {
    enum entitySet = "purchase-requisitions";
    enum collection = "siem_purchase_requisitions";
    enum icon = "sap-icon://request";

    mixin EntityKey;
    @Column string requisitionNumber;                     /// defaults to the key
    @Required @Column @Ref("materials") string materialId;
    @Required @Column @Ref("plants") string plantId;
    @Ref("storage-locations") string storageLocationId;
    @Column @Range(0, 1e12) double quantity = 0;
    string unit = "EA";
    @Column @DateValue string requiredDate;
    @Ref("vendors") string desiredVendorId;
    string requestedBy;                                   /// defaults to the requesting user
    string accountAssignment;                             /// e.g. cost center
    @Column Priority priority = Priority.medium;
    @System @Ref("purchase-orders") string purchaseOrderId;   /// set by the conversion (system)
    @System UserId releasedBy;
    @System @DateTimeValue string releasedAt;
    @LongText string notes;
    @Column RequisitionStatus status = RequisitionStatus.open;
    mixin AuditTrail;
}
