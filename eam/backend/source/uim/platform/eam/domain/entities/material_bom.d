/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.eam.domain.entities.material_bom;

import uim.platform.eam.domain.entities.base;
import uim.platform.eam.domain.enumerations;
import uim.platform.eam.domain.types;

@safe:

/// Item of an equipment bill of material: a spare part or component needed to maintain the equipment.
struct MaterialBOM {
    enum entitySet = "material-boms";
    enum collection = "eam_material_boms";
    enum icon = "sap-icon://tree";

    mixin EntityKey;
    @Required @Column @Ref("equipment") string equipmentId;
    @Column string itemNumber;                            /// defaults to the next "0010" step of the equipment
    @Required @Column string materialNumber;
    @Required @Column string name;                        /// material description
    @LongText string description;
    @Column @Range(0, 1e9) double quantity = 1;
    string unit = "EA";
    @Column bool critical;                                /// critical spare: keep on stock
    string storageLocation;
    string supplier;
    @Range(0, 1e12) double unitPrice = 0;
    @Code(3) string currency = "EUR";
    @Column BomItemStatus status = BomItemStatus.active;
    mixin AuditTrail;
}
