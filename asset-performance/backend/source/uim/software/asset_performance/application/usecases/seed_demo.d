/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.software.asset_performance.application.usecases.seed_demo;

import std.datetime.date : Date;
import core.time : dur;
import uim.software.asset_performance.domain;
import uim.software.asset_performance.ports;
import uim.software.asset_performance.application.dtos;
import uim.software.asset_performance.application.services;
import uim.software.asset_performance.application.usecases.manage_entity;

@safe:

/// Inserts an idempotent demo data set (pump train scenario) and demo users.
class SeedDemoUseCase {
    enum demoPassword = "Demo2026!";

    private ManageEntityUseCase!Equipment equipment;
    private ManageEntityUseCase!Model models;
    private ManageEntityUseCase!Location locations;
    private ManageEntityUseCase!FailureMode failureModes;
    private ManageEntityUseCase!Assessment assessments;
    private ManageEntityUseCase!Instruction instructions;
    private ManageEntityUseCase!Function functions;
    private ManageEntityUseCase!Indicator indicators;
    private IUserRepository users;
    private IPasswordHasher hasher;
    private IClock clock;

    this(ManageEntityUseCase!Equipment equipment, ManageEntityUseCase!Model models,
            ManageEntityUseCase!Location locations, ManageEntityUseCase!FailureMode failureModes,
            ManageEntityUseCase!Assessment assessments, ManageEntityUseCase!Instruction instructions,
            ManageEntityUseCase!Function functions, ManageEntityUseCase!Indicator indicators,
            IUserRepository users, IPasswordHasher hasher, IClock clock) {
        this.equipment = equipment;
        this.models = models;
        this.locations = locations;
        this.failureModes = failureModes;
        this.assessments = assessments;
        this.instructions = instructions;
        this.functions = functions;
        this.indicators = indicators;
        this.users = users;
        this.hasher = hasher;
        this.clock = clock;
    }

    /// Seeds into the tenant of `p` (requires APM.Admin).
    SeedResult seed(in Principal p, bool withUsers = true) {
        demand(p, Permission.administer);
        SeedResult r;
        immutable today = clock.today();
        string day(int offset) { return shift(today, offset); }

        // Models
        { Model m; m.id = "mdl-pump-001"; m.name = "Centrifugal Pump Class"; m.description = "Class-level definition for centrifugal process pumps.";
          m.manufacturer = "UIM Industrial"; m.category = ModelCategory.rotating; m.version_ = "1.0.0"; m.modelNumber = "CP-100";
          m.templateId = "tmpl-risk-criticality-01"; m.isoStandard = "ISO 14224"; m.isPublished = true;
          m.supportedIndicators = ["vibration", "temperature", "pressure"]; add(models, p, m, r); }
        { Model m; m.id = "mdl-comp-001"; m.name = "Screw Compressor Class"; m.description = "Oil-injected rotary screw compressors.";
          m.manufacturer = "UIM Industrial"; m.category = ModelCategory.rotating; m.version_ = "2.1.0"; m.modelNumber = "SC-75";
          m.isoStandard = "ISO 14224"; m.isPublished = true; m.supportedIndicators = ["temperature", "oilAnalysis"]; add(models, p, m, r); }

        // Locations
        { Location l; l.id = "loc-plant-a"; l.name = "Plant A"; l.description = "Main production site.";
          l.locationType = LocationType.spatial; l.address = "Industrial Zone 7"; add(locations, p, l, r); }
        { Location l; l.id = "loc-plant-a-unit-1"; l.name = "Plant A - Unit 1"; l.description = "Primary process unit.";
          l.parentLocationId = "loc-plant-a"; l.address = "Industrial Zone 7"; l.building = "A"; l.floor = "1"; l.room = "Pump Gallery"; add(locations, p, l, r); }

        // Equipment
        { Equipment e; e.id = "eq-pump-1001"; e.modelId = "mdl-pump-001"; e.locationId = "loc-plant-a-unit-1";
          e.serialNumber = "SN-CP-1001"; e.name = "Feed Pump P-1001"; e.description = "Critical feed pump for line 1.";
          e.manufacturer = "UIM Industrial"; e.operatorId = "ops-team-a"; e.installationDate = "2026-01-15";
          e.commissioningDate = "2026-02-01"; e.warrantyEndDate = "2028-02-01"; e.criticality = Criticality.high;
          e.maintenanceStrategy = "Risk-based + condition monitoring"; e.lastMaintenanceDate = day(-95);
          e.nextMaintenanceDate = day(-5); e.firmwareVersion = "3.2.4"; add(equipment, p, e, r); }
        { Equipment e; e.id = "eq-pump-1002"; e.modelId = "mdl-pump-001"; e.locationId = "loc-plant-a-unit-1";
          e.serialNumber = "SN-CP-1002"; e.name = "Standby Pump P-1002"; e.description = "N+1 standby for P-1001.";
          e.manufacturer = "UIM Industrial"; e.installationDate = "2026-01-15"; e.criticality = Criticality.medium;
          e.status = EquipmentStatus.reserved; e.maintenanceStrategy = "Time-based"; e.lastMaintenanceDate = day(-80);
          e.nextMaintenanceDate = day(10); add(equipment, p, e, r); }
        { Equipment e; e.id = "eq-comp-2001"; e.modelId = "mdl-comp-001"; e.locationId = "loc-plant-a";
          e.serialNumber = "SN-SC-2001"; e.name = "Air Compressor C-2001"; e.description = "Instrument air supply.";
          e.manufacturer = "UIM Industrial"; e.installationDate = "2025-06-01"; e.criticality = Criticality.veryHigh;
          e.maintenanceStrategy = "Condition-based"; e.lastMaintenanceDate = day(-30); e.nextMaintenanceDate = day(25);
          add(equipment, p, e, r); }

        // Failure modes (RPN derived automatically)
        { FailureMode f; f.id = "fm-seal-leak"; f.modelId = "mdl-pump-001"; f.equipmentId = "eq-pump-1001";
          f.name = "Mechanical Seal Leak"; f.description = "Leakage due to worn seal faces."; f.severity = FailureSeverity.major;
          f.category = FailureCategory.wear; f.cause = "Abrasive particles and thermal cycling";
          f.effect = "Loss of containment and pump shutdown risk"; f.detection = "Pressure and vibration deviation";
          f.mitigation = "Planned seal replacement and filtration"; f.occurrenceProbability = 4; f.detectability = 7; add(failureModes, p, f, r); }
        { FailureMode f; f.id = "fm-bearing-wear"; f.modelId = "mdl-pump-001"; f.name = "Bearing Wear";
          f.severity = FailureSeverity.critical; f.category = FailureCategory.fatigue; f.cause = "Lubrication degradation";
          f.effect = "Seizure, unplanned downtime"; f.detection = "Vibration trend"; f.mitigation = "Oil analysis, vibration monitoring";
          f.occurrenceProbability = 5; f.detectability = 5; add(failureModes, p, f, r); }
        { FailureMode f; f.id = "fm-overheat"; f.modelId = "mdl-comp-001"; f.equipmentId = "eq-comp-2001"; f.name = "Compressor Overheating";
          f.severity = FailureSeverity.moderate; f.category = FailureCategory.processRelated; f.cause = "Fouled cooler";
          f.effect = "Trip on high temperature"; f.occurrenceProbability = 3; f.detectability = 3; add(failureModes, p, f, r); }

        // Assessments
        { Assessment a; a.id = "asm-risk-1001"; a.equipmentId = "eq-pump-1001"; a.modelId = "mdl-pump-001"; a.locationId = "loc-plant-a-unit-1";
          a.name = "Pump P-1001 Risk Criticality"; a.description = "Risk/criticality segmentation for maintenance prioritization.";
          a.status = AssessmentStatus.completed; a.templateId = "tmpl-risk-criticality-01"; a.score = 82; a.riskLevel = "High";
          a.likelihood = "Medium"; a.consequence = "High"; a.assessedBy = "reliability.engineer"; a.assessmentDate = day(-60);
          a.nextReviewDate = day(14); add(assessments, p, a, r); }
        { Assessment a; a.id = "asm-fmea-2001"; a.equipmentId = "eq-comp-2001"; a.name = "Compressor C-2001 FMEA";
          a.assessmentType = AssessmentType.fmea; a.status = AssessmentStatus.inProgress; a.score = 55; a.riskLevel = "Medium";
          a.assessedBy = "reliability.engineer"; a.assessmentDate = day(-3); a.nextReviewDate = day(90); add(assessments, p, a, r); }

        // Instructions
        { Instruction i; i.id = "ins-maint-1001"; i.modelId = "mdl-pump-001"; i.equipmentId = "eq-pump-1001";
          i.name = "Quarterly Pump Seal Inspection"; i.description = "Inspection and preventive replacement workflow.";
          i.instructionType = InstructionType.inspection; i.priority = InstructionPriority.high; i.version_ = "1.0";
          i.steps = "Isolate, inspect seal, measure wear, replace if threshold exceeded"; i.safetyNotes = "Use lockout-tagout and PPE";
          i.requiredTools = "Torque wrench, laser alignment kit"; i.estimatedDuration = "90m"; i.publishedBy = "maintenance.manager";
          i.effectiveDate = "2026-07-05"; add(instructions, p, i, r); }
        { Instruction i; i.id = "ins-lube-2001"; i.modelId = "mdl-comp-001"; i.name = "Compressor Oil Change";
          i.instructionType = InstructionType.lubrication; i.priority = InstructionPriority.medium; i.version_ = "2.0";
          i.steps = "Drain oil, replace filter, refill, run-in"; i.estimatedDuration = "60m"; add(instructions, p, i, r); }

        // Functions
        { Function f; f.id = "fn-feed-transfer"; f.equipmentId = "eq-pump-1001"; f.modelId = "mdl-pump-001"; f.locationId = "loc-plant-a-unit-1";
          f.name = "Feed Transfer Function"; f.description = "Transfer feedstock at rated flow and pressure.";
          f.operatingContext = "24x7 process duty"; f.performanceStandard = "Flow >= 500 m3/h at 6 bar";
          f.failureDefinition = "Flow < 460 m3/h for 10 min"; f.redundancy = "N+1 standby pump"; add(functions, p, f, r); }
        { Function f; f.id = "fn-instrument-air"; f.equipmentId = "eq-comp-2001"; f.name = "Instrument Air Supply";
          f.status = FunctionStatus.degraded; f.performanceStandard = "7 bar dry air"; f.redundancy = "None"; add(functions, p, f, r); }

        // Indicators (status derived from thresholds)
        indicator(p, r, "ind-vibration-1001", "eq-pump-1001", "Bearing Vibration", IndicatorType.vibration, "3.2", "mm/s", "4.5", "6.0");
        indicator(p, r, "ind-temp-1001", "eq-pump-1001", "Bearing Temperature", IndicatorType.temperature, "82", "°C", "75", "90");
        indicator(p, r, "ind-temp-2001", "eq-comp-2001", "Discharge Temperature", IndicatorType.temperature, "104", "°C", "95", "100");
        indicator(p, r, "ind-flow-1001", "eq-pump-1001", "Feed Flow", IndicatorType.flowRate, "510", "m3/h", "480", "460");

        if (withUsers) {
            user(p, r, "demo.viewer", "Demo Viewer", [cast(string) Role.display]);
            user(p, r, "demo.editor", "Demo Editor", [cast(string) Role.display, Role.edit]);
        }
        return r;
    }

    private void indicator(in Principal p, ref SeedResult r, string id, string eq, string name, IndicatorType type,
            string value, string unit, string warn, string crit) {
        Indicator i;
        i.id = id; i.equipmentId = eq; i.name = name; i.indicatorType = type; i.value_ = value; i.unit = unit;
        i.thresholdWarning = warn; i.thresholdCritical = crit; i.measuredAt = clock.nowIso();
        add(indicators, p, i, r);
    }

    private void user(in Principal p, ref SeedResult r, string username, string name, string[] roles) {
        User existing;
        if (users.tryFindByUsername(username, existing)) { r.skipped++; return; }
        User u;
        u.id = "usr-" ~ username; u.tenantId = p.tenant; u.username = username; u.displayName = name;
        u.roles = roles; u.passwordHash = hasher.hash(demoPassword);
        u.createdBy = p.username; u.createdAt = clock.nowIso(); u.modifiedAt = u.createdAt;
        users.save(u);
        r.inserted++;
    }

    private static void add(T)(ManageEntityUseCase!T uc, in Principal p, T e, ref SeedResult r) {
        try {
            uc.get(p, e.id);
            r.skipped++;
        } catch (NotFoundException) {
            uc.create(p, e);
            r.inserted++;
        }
    }

    private static string shift(string isoDate, int days) {
        try return (Date.fromISOExtString(isoDate) + dur!"days"(days)).toISOExtString();
        catch (Exception) return isoDate;
    }
}
