/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.mes.domain.entities.quality_inspection;

import neko.services.mes.domain.entities.base;
import neko.services.mes.domain.enumerations;
import neko.services.mes.domain.types;

@safe:

/// Quality inspection (inspection lot with one characteristic): result recording against the tolerance and
/// the usage decision of a supervisor. `withinTolerance` is determined by the system; a rejection raises a
/// nonconformance.
struct QualityInspection {
    enum entitySet = "quality-inspections";
    enum collection = "mes_inspections";
    enum icon = "sap-icon://inspection";

    mixin EntityKey;
    @Required @Column string characteristic;
    @Column @Ref("production-orders") string productionOrderId;
    @Ref("operations") string operationId;
    @Ref("batches") string batchId;
    @Column @Ref("materials") string materialId;                  /// from the order or batch (system)
    @Column InspectionType inspectionType = InspectionType.inProcess;
    string unitOfMeasure;
    double targetValue = 0;
    double lowerLimit = 0;
    double upperLimit = 0;                                          /// lower = upper = 0: attributive (defects only)
    @Range(1, 1e9) long sampleSize = 1;
    double measuredValue = 0;
    @Range(0, 1e9) long defectCount = 0;
    @Column bool withinTolerance;                                   /// system
    string deviationReason;                                         /// required to accept a result out of tolerance
    @System UserId inspectedBy;
    @System @DateTimeValue string inspectedAt;
    @System UserId decisionBy;
    @System @DateTimeValue string decisionAt;
    @Column InspectionStatus status = InspectionStatus.planned;
    mixin AuditTrail;
}
