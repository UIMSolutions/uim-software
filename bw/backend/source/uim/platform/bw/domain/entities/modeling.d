/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.bw.domain.entities.modeling;

import uim.platform.bw.domain.entities.base;
import uim.platform.bw.domain.enumerations;
import uim.platform.bw.domain.types;

@safe:

/// Folder of the modeling tree. Info areas nest; every InfoObject and provider belongs to one.
struct InfoArea {
    enum entitySet = "info-areas";
    enum collection = "bw_info_areas";
    enum icon = "sap-icon://folder-blank";

    mixin EntityKey;
    mixin WarehouseName;
    @Ref("info-areas") string parentId;
    @Column string owner;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Smallest modeling unit: characteristic (e.g. 0MATERIAL), key figure (0AMOUNT), unit (0CURRENCY) or time
/// characteristic (0CALDAY). Characteristics carry master data, texts and hierarchies; key figures aggregate.
struct InfoObject {
    enum entitySet = "info-objects";
    enum collection = "bw_info_objects";
    enum icon = "sap-icon://dimension";

    mixin EntityKey;
    mixin WarehouseName;
    @Column InfoObjectType infoObjectType = InfoObjectType.characteristic;
    @Ref("info-areas") string infoAreaId;
    @Column BwDataType dataType = BwDataType.character;
    @Range(0, 1333) long length = 10;
    @Range(0, 14) long decimals;
    Aggregation aggregation = Aggregation.sum;
    @Ref("info-objects") string unitInfoObjectId;   /// currency / unit InfoObject of a curr / quan key figure
    bool hasMasterData;
    bool hasTexts;
    bool hasHierarchies;
    bool timeDependent;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Hierarchy of a characteristic (e.g. cost center or product group tree).
struct Hierarchy {
    enum entitySet = "hierarchies";
    enum collection = "bw_hierarchies";
    enum icon = "sap-icon://tree";

    mixin EntityKey;
    mixin WarehouseName;
    @Required @Column @Ref("info-objects") string infoObjectId;
    bool versionDependent;
    bool timeDependent;
    @DateValue string validFrom;
    @DateValue string validTo;
    @Range(0, 10_000_000) long nodeCount;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Advanced DataStore object (aDSO): the persistence of the warehouse (inbound table, active data, change log).
struct DataStoreObject {
    enum entitySet = "adsos";
    enum collection = "bw_adsos";
    enum icon = "sap-icon://table-view";

    mixin EntityKey;
    mixin WarehouseName;
    @Ref("info-areas") string infoAreaId;
    @Column AdsoType adsoType = AdsoType.standard;
    string keyFields;                 /// technical names of the key InfoObjects, comma separated
    string dataFields;                /// technical names of the data InfoObjects, comma separated
    bool changeLog = true;
    string partitioning;              /// e.g. 0CALMONTH
    @System @Column long recordCount; /// rows in the active table (updated by loads)
    @System @DateTimeValue string lastLoadedAt;
    @Column string owner;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Virtual provider queries read from: union or join of aDSOs and further providers.
struct CompositeProvider {
    enum entitySet = "composite-providers";
    enum collection = "bw_composite_providers";
    enum icon = "sap-icon://combine";

    mixin EntityKey;
    mixin WarehouseName;
    @Ref("info-areas") string infoAreaId;
    @Column ProviderType providerType = ProviderType.compositeProvider;
    @Column JoinType joinType = JoinType.unionAll;
    @Ref("adsos") string primaryAdsoId;   /// main part provider
    string partProviders;                 /// further part providers (technical names, comma separated)
    @Column string owner;
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}

/// Open hub destination: distributes warehouse data to downstream systems (table, file, third party).
struct OpenHubDestination {
    enum entitySet = "open-hub-destinations";
    enum collection = "bw_open_hub_destinations";
    enum icon = "sap-icon://outbox";

    mixin EntityKey;
    mixin WarehouseName;
    @Ref("composite-providers") string sourceProviderId;
    @Ref("adsos") string sourceAdsoId;
    @Column DestinationType destinationType = DestinationType.databaseTable;
    @Column string target;                /// table name, file path or RFC destination
    @LongText string description;
    @Column ObjectStatus status = ObjectStatus.draft;
    mixin ActivationTrail;
    mixin AuditTrail;
}
