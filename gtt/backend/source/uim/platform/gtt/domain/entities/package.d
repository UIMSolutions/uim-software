/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.gtt.domain.entities;

import std.meta : AliasSeq;

public {
    import uim.platform.gtt.domain.entities.base;
    import uim.platform.gtt.domain.entities.shipment;
    import uim.platform.gtt.domain.entities.delivery;
    import uim.platform.gtt.domain.entities.purchase_order;
    import uim.platform.gtt.domain.entities.sales_order;
    import uim.platform.gtt.domain.entities.tracking_event;
    import uim.platform.gtt.domain.entities.tracked_process;
    import uim.platform.gtt.domain.entities.location;
    import uim.platform.gtt.domain.entities.tracking_model;
    import uim.platform.gtt.domain.entities.user;
    import uim.platform.gtt.domain.entities.role;
    import uim.platform.gtt.domain.entities.tenant;
    import uim.platform.gtt.domain.entities.notification;
    import uim.platform.gtt.domain.entities.stored_file;
}

/// All business entities, in launchpad order (execution → orders → tracking → master data).
alias BusinessEntities = AliasSeq!(Shipment, Delivery, PurchaseOrder, SalesOrder, TrackedProcess, TrackingEvent,
    Location, TrackingModel);

/// Documents with a planned date that are moved by tracking events.
alias TrackedDocuments = AliasSeq!(Shipment, Delivery, PurchaseOrder, SalesOrder);
