/****************************************************************************************************************
* Copyright: (c) 2018-2026 Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Suel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.plm.application.usecases.plm_operations;

import std.algorithm : canFind, count, filter, sort;
import std.array : array;
import std.conv : to;
import std.meta : AliasSeq;
import std.string : strip;
import vibe.data.json : Json;
import uim.platform.plm.application.dtos;
import uim.platform.plm.application.services;
import uim.platform.plm.domain;
import uim.platform.plm.ports;

@safe:

/// Repositories the product lifecycle operations read from and post to.
struct PlmSources {
    IRepository!Product products;
    IRepository!ProductStructure structures;
    IRepository!BillOfMaterial boms;
    IRepository!Specification specifications;
    IRepository!Recipe recipes;
    IRepository!Document documents;
    IRepository!ChangeRequest changes;
    IRepository!Collaboration collaborations;

    /// Repository of an entity.
    auto of(T)() {
        static if (is(T == Product)) return products;
        else static if (is(T == ProductStructure)) return structures;
        else static if (is(T == BillOfMaterial)) return boms;
        else static if (is(T == Specification)) return specifications;
        else static if (is(T == Recipe)) return recipes;
        else static if (is(T == Document)) return documents;
        else static if (is(T == ChangeRequest)) return changes;
        else static if (is(T == Collaboration)) return collaborations;
        else static assert(0, T.stringof ~ " is not a business entity");
    }
}

/// Document number field of a numbered object.
template numberFieldOf(T) {
    static if (is(T == Product)) enum numberFieldOf = "productNumber";
    else static if (is(T == BillOfMaterial)) enum numberFieldOf = "bomNumber";
    else static if (is(T == Specification)) enum numberFieldOf = "specificationNumber";
    else static if (is(T == Recipe)) enum numberFieldOf = "recipeNumber";
    else static if (is(T == Document)) enum numberFieldOf = "documentNumber";
    else static if (is(T == ChangeRequest)) enum numberFieldOf = "changeNumber";
    else enum numberFieldOf = "id";
}

/// Document number of an object (its key if it has none).
string numberOf(T)(const ref T item) {
    return __traits(getMember, item, numberFieldOf!T);
}

/// List field of a change request that names the affected objects of an entity set.
template affectedFieldOf(T) {
    static if (is(T == BillOfMaterial)) enum affectedFieldOf = "affectedBomIds";
    else static if (is(T == Specification)) enum affectedFieldOf = "affectedSpecificationIds";
    else static if (is(T == Recipe)) enum affectedFieldOf = "affectedRecipeIds";
    else static if (is(T == Document)) enum affectedFieldOf = "affectedDocumentIds";
    else static assert(0, T.stringof ~ " cannot be affected by a change request");
}

/// Objects a change request can name.
alias ChangeableObjects = AliasSeq!(BillOfMaterial, Specification, Recipe, Document);

/// Called for a work item that became overdue.
alias OverdueHandler = void delegate(TenantId tenant, string entitySet, string id, string number, string name,
    string assignee) @safe;

/// Result of the housekeeping of one tenant.
struct HousekeepingResult {
    size_t overdue;
    size_t purged;
}

/// Product lifecycle management across the objects:
///
/// * derivations and rules checked before a change is saved: unique document numbers, canonical component lists,
///   existing and released components, no cyclic BOMs or structures, release prerequisites, where-used checks;
/// * change control: an approved change request opens its released objects for revision, the implementation
///   releases them again; products count their open changes;
/// * queries: multi-level BOM explosion, where-used list, impact of a change request;
/// * housekeeping: overdue change requests and collaborations, retention of closed collaborations.
class PlmOperationsUseCase {
    private PlmSources src;
    private IClock clock;
    private IEventPublisher publisher;

    this(PlmSources src, IClock clock, IEventPublisher publisher) {
        this.src = src;
        this.clock = clock;
        this.publisher = publisher;
    }

    // --- Derivations and rules --------------------------------------------------------------------------------

    /// The document number defaults to the key.
    void numberDerivation(T)(const ref Principal actor, const ref T before, ref T item) {
        enum field = numberFieldOf!T;
        auto value = __traits(getMember, item, field).strip;
        __traits(getMember, item, field) = value.length ? value : item.id;
    }

    /// Document numbers are unique per tenant and entity set.
    void numberRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        immutable number = numberOf(item);
        if (before.id.length && numberOf(before) == number) return;
        foreach (other; src.of!T.findAll(item.tenantId))
            if (other.id != item.id && numberOf(other) == number)
                throw new ConflictException("error.duplicateKey", [T.entitySet, number]);
    }

    /// Objects cannot be added to an obsolete product.
    void productAliveRule(T)(const ref Principal actor, const ref T before, const ref T item) {
        static if (__traits(hasMember, T, "productId")) {
            if (!item.productId.length || item.productId == before.productId) return;
            Product p;
            if (src.products.tryFind(item.tenantId, item.productId, p) && p.status == ProductStatus.obsolete)
                throw new ValidationException([FieldError("productId", "validation.productObsolete", [numberOf(p)])]);
        }
    }

    /// Canonical component list (invalid entries are kept for the validation) and the number of lines.
    void bomDerivation(const ref Principal actor, const ref BillOfMaterial before, ref BillOfMaterial b) {
        string[] invalid;
        auto lines = PlmEngine.parseLines(b.components, invalid);
        if (!invalid.length) b.components = PlmEngine.formatLines(lines);
        b.componentCount = cast(long) lines.length;
    }

    /// Components exist, the BOM does not contain its own product (also not indirectly), and a released BOM only
    /// consists of released components.
    void bomRule(const ref Principal actor, const ref BillOfMaterial before, const ref BillOfMaterial b) {
        FieldError[] errors;
        auto lines = PlmEngine.parseLines(b.components);
        string[] ids;
        foreach (l; lines) ids ~= l.productId;
        if (b.components != before.components || b.productId != before.productId) {
            foreach (id; ids)
                if (!src.products.exists(b.tenantId, id))
                    errors ~= FieldError("components", "validation.reference", [Product.entitySet, id]);
            if (!errors.length && PlmEngine.createsCycle(b.productId, ids, (string p) => componentsOf(b.tenantId, p, b.id)))
                errors ~= FieldError("components", "validation.cycle");
        }
        if (b.status == ReleaseStatus.released && before.status != ReleaseStatus.released) {
            if (!lines.length)
                errors ~= FieldError("components", "validation.emptyBom");
            foreach (id; ids) {
                Product p;
                if (src.products.tryFind(b.tenantId, id, p) && !PlmEngine.usable(p.status))
                    errors ~= FieldError("components", "validation.componentNotReleased", [numberOf(p), p.status.to!string]);
            }
        }
        if (errors.length) throw new ValidationException(errors);
    }

    /// Components of the BOMs of a product that are in use (not obsolete), optionally without one BOM.
    private string[] componentsOf(TenantId tenant, string product, string exceptBom = "") {
        string[] result;
        foreach (bom; src.boms.findAll(tenant))
            if (bom.productId == product && bom.id != exceptBom && bom.status != ReleaseStatus.obsolete)
                foreach (l; PlmEngine.parseLines(bom.components))
                    result ~= l.productId;
        return result;
    }

    void recipeDerivation(const ref Principal actor, const ref Recipe before, ref Recipe r) {
        string[] invalid;
        auto lines = PlmEngine.parseLines(r.ingredients, invalid);
        if (!invalid.length) r.ingredients = PlmEngine.formatLines(lines);
        r.ingredientCount = cast(long) lines.length;
    }

    void recipeRule(const ref Principal actor, const ref Recipe before, const ref Recipe r) {
        FieldError[] errors;
        auto lines = PlmEngine.parseLines(r.ingredients);
        if (r.ingredients != before.ingredients)
            foreach (l; lines) {
                if (!src.products.exists(r.tenantId, l.productId))
                    errors ~= FieldError("ingredients", "validation.reference", [Product.entitySet, l.productId]);
                else if (l.productId == r.productId)
                    errors ~= FieldError("ingredients", "validation.cycle");
            }
        if (r.status == ReleaseStatus.released && before.status != ReleaseStatus.released && !lines.length)
            errors ~= FieldError("ingredients", "validation.emptyRecipe");
        if (errors.length) throw new ValidationException(errors);
    }

    /// Level of a node below the root of its structure.
    void structureDerivation(const ref Principal actor, const ref ProductStructure before, ref ProductStructure n) {
        long level;
        bool[string] seen;
        auto parent = n.parentNodeId;
        while (parent.length && parent !in seen && level < 100) {
            seen[parent] = true;
            ProductStructure p;
            if (!src.structures.tryFind(n.tenantId, parent, p)) break;
            level++;
            parent = p.parentNodeId;
        }
        n.level = level;
    }

    /// The parent belongs to the same product, and a node is never its own ancestor.
    void structureRule(const ref Principal actor, const ref ProductStructure before, const ref ProductStructure n) {
        if (!n.parentNodeId.length || (n.parentNodeId == before.parentNodeId && n.productId == before.productId)) return;
        ProductStructure parent;
        if (!src.structures.tryFind(n.tenantId, n.parentNodeId, parent)) return;    // reported by the reference check
        if (parent.productId != n.productId)
            throw new ValidationException([FieldError("parentNodeId", "validation.parentProduct", [parent.name])]);
        bool[string] seen;
        string current = n.parentNodeId;
        while (current.length && current !in seen) {
            if (current == n.id)
                throw new ValidationException([FieldError("parentNodeId", "validation.cycle")]);
            seen[current] = true;
            ProductStructure p;
            if (!src.structures.tryFind(n.tenantId, current, p)) break;
            current = p.parentNodeId;
        }
    }

    /// Releasing an assembled product needs a released BOM; an obsolete product may no longer be used by released
    /// BOMs of products that are still alive.
    void productRule(const ref Principal actor, const ref Product before, const ref Product p) {
        if (p.status == before.status) return;
        if (p.status == ProductStatus.released && before.status == ProductStatus.inReview
                && (p.productType == ProductType.finishedGood || p.productType == ProductType.semiFinished)) {
            immutable hasBom = src.boms.findAll(p.tenantId).canFind!((ref b) => b.productId == p.id
                && b.status == ReleaseStatus.released);
            if (!hasBom)
                throw new ValidationException([FieldError("status", "validation.releaseNeedsBom")]);
        }
        if (p.status == ProductStatus.obsolete)
            foreach (b; src.boms.findAll(p.tenantId)) {
                if (b.status != ReleaseStatus.released || !PlmEngine.parseLines(b.components).canFind!(l => l.productId == p.id))
                    continue;
                Product parent;
                if (src.products.tryFind(p.tenantId, b.productId, parent) && parent.status != ProductStatus.obsolete)
                    throw new ConflictException("error.stillUsed", [numberOf(p), numberOf(b)]);
            }
    }

    void documentDerivation(const ref Principal actor, const ref Document before, ref Document d) {
        if (!d.author.strip.length) d.author = actor.displayName.length ? actor.displayName : actor.username;
    }

    /// Defaults of a change request, canonical lists of the affected objects, overdue flag.
    void changeDerivation(const ref Principal actor, const ref ChangeRequest before, ref ChangeRequest c) {
        if (!c.requestedBy.strip.length) c.requestedBy = actor.username;
        static foreach (T; ChangeableObjects)
            __traits(getMember, c, affectedFieldOf!T) = joinList(splitList(__traits(getMember, c, affectedFieldOf!T)));
        c.overdue = PlmEngine.isOverdue(c, clock.nowUnix());
    }

    /// Affected objects exist; a change request is submitted with a reason.
    void changeRule(const ref Principal actor, const ref ChangeRequest before, const ref ChangeRequest c) {
        FieldError[] errors;
        static foreach (T; ChangeableObjects) {{
            enum field = affectedFieldOf!T;
            immutable ids = __traits(getMember, c, field);
            if (ids != __traits(getMember, before, field))
                foreach (id; splitList(ids))
                    if (!src.of!T.exists(c.tenantId, id))
                        errors ~= FieldError(field, "validation.reference", [T.entitySet, id]);
        }}
        if (c.status == ChangeStatus.submitted && before.status != ChangeStatus.submitted && !c.reason.strip.length)
            errors ~= FieldError("reason", "validation.required");
        if (errors.length) throw new ValidationException(errors);
    }

    void collaborationDerivation(const ref Principal actor, const ref Collaboration before, ref Collaboration k) {
        k.overdue = PlmEngine.isOverdue(k, clock.nowUnix());
    }

    /// Objects keep what they use: components of BOMs, ingredients of recipes and objects named by open change
    /// requests are not deleted.
    void registerUsages(ReferenceRegistry references) {
        references.registerUsage(Product.entitySet, BillOfMaterial.entitySet, (TenantId tenant, string id) @safe {
            foreach (b; src.boms.findAll(tenant))
                if (PlmEngine.parseLines(b.components).canFind!(l => l.productId == id)) return true;
            return false;
        });
        references.registerUsage(Product.entitySet, Recipe.entitySet, (TenantId tenant, string id) @safe {
            foreach (r; src.recipes.findAll(tenant))
                if (PlmEngine.parseLines(r.ingredients).canFind!(l => l.productId == id)) return true;
            return false;
        });
        static foreach (T; ChangeableObjects)
            references.registerUsage(T.entitySet, ChangeRequest.entitySet, (TenantId tenant, string id) @safe {
                foreach (c; src.changes.findAll(tenant))
                    if (PlmEngine.isOpen(c.status) && splitList(__traits(getMember, c, affectedFieldOf!T)).canFind(id))
                        return true;
                return false;
            });
    }

    // --- Change control (domain events) --------------------------------------------------------------------------

    /// An approved change opens its released objects for revision (next revision, back in review).
    /// Returns the number of revised objects.
    size_t changeApproved(const ref ChangeRequest c) {
        size_t n;
        static foreach (T; ChangeableObjects)
            foreach (id; splitList(__traits(getMember, c, affectedFieldOf!T))) {
                T item;
                if (!src.of!T.tryFind(c.tenantId, id, item) || item.status != ReleaseStatus.released) continue;
                T after = item;
                after.status = ReleaseStatus.inReview;
                post(src.of!T, item, after, c.decidedBy);
                n++;
            }
        return n;
    }

    /// An implemented change releases its objects that are in review (decided by the change board).
    /// Returns the number of released objects.
    size_t changeImplemented(const ref ChangeRequest c) {
        size_t n;
        static foreach (T; ChangeableObjects)
            foreach (id; splitList(__traits(getMember, c, affectedFieldOf!T))) {
                T item;
                if (!src.of!T.tryFind(c.tenantId, id, item) || item.status != ReleaseStatus.inReview) continue;
                T after = item;
                after.status = ReleaseStatus.released;
                post(src.of!T, item, after, c.decidedBy.length ? c.decidedBy : systemActor);
                n++;
            }
        return n;
    }

    /// Products count their open change requests.
    void recountChanges(TenantId tenant, string productId) {
        Product p;
        if (!productId.length || !src.products.tryFind(tenant, productId, p)) return;
        immutable n = cast(long) src.changes.findAll(tenant).count!((ref c) => c.productId == productId && PlmEngine.isOpen(c.status));
        if (n == p.openChanges) return;
        Product after = p;
        after.openChanges = n;
        post(src.products, p, after, systemActor);
    }

    /// Saves a system posting with its lifecycle stamps and publishes it like a change made by a user.
    private void post(T)(IRepository!T repo, const ref T before, ref T after, string actorName) {
        Principal actor;
        actor.username = actorName.length ? actorName : systemActor;
        after.modifiedBy = systemActor;
        after.modifiedAt = clock.nowIso();
        applyLifecycleStamps(after, before, actor, after.modifiedAt);
        static if (__traits(hasMember, T, "overdue"))
            after.overdue = PlmEngine.isOverdue(after, clock.nowUnix());
        repo.save(after);
        publisher.publish(DomainEvent(T.entitySet ~ ".updated", after.tenantId, after.id, systemActor, after.modifiedAt,
            toJson(after), before.status.to!string, toJson(before)));
    }

    // --- Queries ----------------------------------------------------------------------------------------------

    /// BOM that represents a product in an explosion: released before in review before draft, engineering first.
    private bool leadingBom(TenantId tenant, string product, out BillOfMaterial result) {
        static int rank(const ref BillOfMaterial b) {
            immutable s = b.status == ReleaseStatus.released ? 0 : (b.status == ReleaseStatus.inReview ? 1 : 2);
            return s * 10 + cast(int) b.bomType;
        }
        bool found;
        foreach (b; src.boms.findAll(tenant)) {
            if (b.productId != product || b.status == ReleaseStatus.obsolete) continue;
            if (!found || rank(b) < rank(result) || (rank(b) == rank(result) && b.id < result.id)) {
                result = b;
                found = true;
            }
        }
        return found;
    }

    /// Multi-level BOM explosion of a product:
    /// { productId, productNumber, name, bomId, lineCount, lines: [{level, productId, productNumber, name, status,
    ///   productType, quantity, totalQuantity, unit, bomId, cycle}] }.
    Json explosion(const ref Principal actor, string productId) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        Product root;
        if (!src.products.tryFind(tenant, productId, root))
            throw new NotFoundException(Product.entitySet, productId);
        Product[string] products;
        foreach (p; src.products.findAll(tenant)) products[p.id] = p;

        auto lines = PlmEngine.explode(productId, (string p, out BillOfMaterial b) @safe => leadingBom(tenant, p, b));
        auto arr = Json.emptyArray;
        foreach (ref l; lines) {
            auto j = Json.emptyObject;
            j["level"] = l.level;
            j["productId"] = l.productId;
            j["parentId"] = l.parentId;
            j["quantity"] = l.quantity;
            j["totalQuantity"] = l.totalQuantity;
            j["bomId"] = l.bomId;
            j["cycle"] = l.cycle;
            if (auto p = l.productId in products) {
                j["productNumber"] = p.productNumber;
                j["name"] = p.name;
                j["status"] = p.status.to!string;
                j["productType"] = p.productType.to!string;
                j["unit"] = p.baseUnit;
            } else {
                j["productNumber"] = l.productId;
                j["name"] = "";
                j["status"] = "";
                j["productType"] = "";
                j["unit"] = "";
            }
            arr ~= j;
        }
        BillOfMaterial top;
        leadingBom(tenant, productId, top);
        auto j = Json.emptyObject;
        j["productId"] = root.id;
        j["productNumber"] = root.productNumber;
        j["name"] = root.name;
        j["bomId"] = top.id;
        j["lineCount"] = cast(long) lines.length;
        j["lines"] = arr;
        return j;
    }

    /// Where a product is used: { productId, entries: [{entitySet, id, number, name, status, parentProductId,
    /// parentProductNumber, quantity}] } over BOMs, recipes and product structure nodes.
    Json whereUsed(const ref Principal actor, string productId) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        if (!src.products.exists(tenant, productId))
            throw new NotFoundException(Product.entitySet, productId);
        string[string] numbers;
        foreach (p; src.products.findAll(tenant)) numbers[p.id] = p.productNumber;

        auto entries = Json.emptyArray;
        void add(string set, string id, string number, string name, string status, string parent, double quantity) @safe {
            auto j = Json.emptyObject;
            j["entitySet"] = set;
            j["id"] = id;
            j["number"] = number;
            j["name"] = name;
            j["status"] = status;
            j["parentProductId"] = parent;
            j["parentProductNumber"] = numbers.get(parent, parent);
            j["quantity"] = quantity;
            entries ~= j;
        }
        foreach (b; src.boms.findAll(tenant))
            foreach (l; PlmEngine.parseLines(b.components))
                if (l.productId == productId)
                    add(BillOfMaterial.entitySet, b.id, b.bomNumber, b.name, b.status.to!string, b.productId, l.quantity);
        foreach (r; src.recipes.findAll(tenant))
            foreach (l; PlmEngine.parseLines(r.ingredients))
                if (l.productId == productId)
                    add(Recipe.entitySet, r.id, r.recipeNumber, r.name, r.status.to!string, r.productId, l.quantity);
        foreach (n; src.structures.findAll(tenant))
            if (n.componentProductId == productId)
                add(ProductStructure.entitySet, n.id, n.id, n.name, n.status.to!string, n.productId, n.quantity);
        auto j = Json.emptyObject;
        j["productId"] = productId;
        j["count"] = cast(long) entries.length;
        j["entries"] = entries;
        return j;
    }

    /// Impact of a change request: { id, affected: [{entitySet, id, number, name, status, revision, exists}],
    /// usedIn: [{entitySet, id, number, name, status, parentProductNumber}], openCollaborations }.
    /// `usedIn` lists the BOMs that use the changed product, i.e. the assemblies a change can ripple into.
    Json impact(const ref Principal actor, string id) {
        requireScope(actor, Scope.Display);
        immutable tenant = actor.tenantId;
        ChangeRequest c;
        if (!src.changes.tryFind(tenant, id, c))
            throw new NotFoundException(ChangeRequest.entitySet, id);

        auto affected = Json.emptyArray;
        static foreach (T; ChangeableObjects)
            foreach (key; splitList(__traits(getMember, c, affectedFieldOf!T))) {
                T item;
                auto j = Json.emptyObject;
                j["entitySet"] = T.entitySet;
                j["id"] = key;
                immutable exists = src.of!T.tryFind(tenant, key, item);
                j["exists"] = exists;
                j["number"] = exists ? numberOf(item) : key;
                j["name"] = item.name;
                j["status"] = exists ? item.status.to!string : "";
                j["revision"] = item.revision;
                affected ~= j;
            }
        auto usedIn = whereUsed(actor, c.productId)["entries"];
        auto j = Json.emptyObject;
        j["id"] = c.id;
        j["productId"] = c.productId;
        j["affectedCount"] = cast(long) affected.length;
        j["affected"] = affected;
        j["usedIn"] = usedIn;
        j["openCollaborations"] = cast(long) src.collaborations.findAll(tenant)
            .count!((ref k) => k.relatedChangeRequestId == c.id && PlmEngine.isOpen(k.status));
        return j;
    }

    /// Recomputes the derived values of all objects of a tenant (after an import or a migration): document numbers,
    /// component and ingredient counts, structure levels, open changes and overdue flags. No events are published.
    /// Returns the number of updated objects.
    size_t recalculate(TenantId tenant) {
        Principal actor;
        actor.username = systemActor;
        actor.tenantId = tenant;
        size_t n;
        void refresh(T)(void delegate(ref T) @safe derive) @safe {
            foreach (item; src.of!T.findAll(tenant)) {
                T after = item;
                derive(after);
                if (after == item) continue;
                src.of!T.save(after);
                n++;
            }
        }
        static foreach (T; NumberedObjects)
            refresh!T((ref T x) @safe { const T empty; numberDerivation!T(actor, empty, x); });
        refresh!BillOfMaterial((ref BillOfMaterial x) @safe { const BillOfMaterial empty; bomDerivation(actor, empty, x); });
        refresh!Recipe((ref Recipe x) @safe { const Recipe empty; recipeDerivation(actor, empty, x); });
        refresh!ProductStructure((ref ProductStructure x) @safe { const ProductStructure empty; structureDerivation(actor, empty, x); });
        refresh!ChangeRequest((ref ChangeRequest x) @safe { x.overdue = PlmEngine.isOverdue(x, clock.nowUnix()); });
        refresh!Collaboration((ref Collaboration x) @safe { x.overdue = PlmEngine.isOverdue(x, clock.nowUnix()); });
        auto changes = src.changes.findAll(tenant);
        refresh!Product((ref Product x) @safe {
            x.openChanges = cast(long) changes.count!((ref c) => c.productId == x.id && PlmEngine.isOpen(c.status));
        });
        return n;
    }

    // --- Housekeeping -----------------------------------------------------------------------------------------

    /// Flags work items that became overdue and purges closed collaborations after the retention period.
    HousekeepingResult housekeeping(TenantId tenant, long retentionDays, OverdueHandler onOverdue) {
        HousekeepingResult result;
        immutable now = clock.nowUnix();
        static foreach (T; WorkItems)
            foreach (item; src.of!T.findAll(tenant)) {
                immutable due = PlmEngine.isOverdue(item, now);
                if (item.overdue == due) continue;
                T after = item;
                after.overdue = due;
                after.modifiedBy = systemActor;
                after.modifiedAt = clock.nowIso();
                src.of!T.save(after);
                if (!due) continue;
                result.overdue++;
                if (onOverdue !is null)
                    onOverdue(tenant, T.entitySet, item.id, numberOf(item), item.name, item.assignedTo);
            }
        if (retentionDays > 0) {
            immutable limit = clock.iso(now - retentionDays * 86_400);
            foreach (k; src.collaborations.findAll(tenant))
                if (StatusPolicy.isTerminal(k.status) && k.modifiedAt < limit && src.collaborations.remove(tenant, k.id))
                    result.purged++;
        }
        return result;
    }
}
