import Foundation

/// Live snapshot of the active calculator workspace passed into / returned by agent tools.
public struct ActiveWorkspaceState: Equatable, Sendable {
    public var activeRecipeID: String?
    public var recipeName: String
    public var bakerNotes: String
    public var loafCount: Int?
    public var input: RecipeInput
    public var solved: SolvedRecipe
    public var bakingContext: BakingContext
    public var kitchenProfile: KitchenEnvironmentProfile?

    public init(
        activeRecipeID: String? = nil,
        recipeName: String,
        bakerNotes: String,
        loafCount: Int?,
        input: RecipeInput,
        solved: SolvedRecipe,
        bakingContext: BakingContext,
        kitchenProfile: KitchenEnvironmentProfile? = nil
    ) {
        self.activeRecipeID = activeRecipeID
        self.recipeName = recipeName
        self.bakerNotes = bakerNotes
        self.loafCount = loafCount
        self.input = input
        self.solved = solved
        self.bakingContext = bakingContext
        self.kitchenProfile = kitchenProfile
    }
}

/// Patch object decoded from agent recipe/workspace mutation tool arguments.
public struct AgentRecipePatch: Sendable {
    public var breadStyle: BreadStyleID?
    public var name: String?
    public var subtitle: String?
    public var inputBasis: InputBasis?
    public var prefermentType: PrefermentType?
    public var flourGrams: Double?
    public var waterGrams: Double?
    public var waterPercent: Double?
    public var levainGrams: Double?
    public var levainPercent: Double?
    public var levainHydration: Double?
    public var prefermentYeastPercent: Double?
    public var yeastGrams: Double?
    public var yeastPercent: Double?
    public var yeastType: YeastType?
    public var saltGrams: Double?
    public var saltPercent: Double?
    public var fatGrams: Double?
    public var fatPercent: Double?
    public var fatKind: FatKind?
    public var sweetenerGrams: Double?
    public var sweetenerPercent: Double?
    public var sweetenerKind: SweetenerKind?
    public var eggGrams: Double?
    public var eggPercent: Double?
    public var eggKind: EggKind?
    public var dairyGrams: Double?
    public var dairyPercent: Double?
    public var dairyKind: DairyKind?
    public var scaldOrSoaker: ScaldOrSoakerInput?
    public var inclusions: [DoughInclusionItem]?
    public var finishingItems: [FinishingSpecItem]?
    public var geometrySpec: BatchGeometrySpec?
    public var targetDoughWeight: Double?
    public var loafCount: Int?
    public var flourBlendSpecs: [(flourID: String, percentage: Double)]?
    public var flourDescription: String?
    public var waterTemperatureC: String?
    public var levainState: String?
    public var targetCrumb: String?
    public var targetCrust: String?
    public var flavorProfile: String?
    public var scheduleConstraints: String?
    public var notes: String?
    public var processChange: RecipeProcessChange?

    public init() {}
}

/// Patch object decoded from agent flour mutation tool arguments.
public struct AgentFlourPatch: Sendable {
    public var brand: String?
    public var name: String?
    public var country: String?
    public var classification: String?
    public var grainType: FlourGrainType?
    public var millingMethod: FlourMillingMethod?
    public var proteinPercent: Double?
    public var ashPercent: Double?
    public var wValue: Int?
    public var plRatio: Double?
    public var waterAbsorptionPercent: Double?
    public var fallingNumberSeconds: Int?
    public var extractionRatePercent: Double?
    public var isOrganic: Bool?
    public var recommendedUses: String?
    public var notes: String?
    public var sourceURL: String?

    public init() {}
}

/// Return value from a gateway mutation carrying both the entity result and an optional 1-click Undo token.
public struct AgentMutationOutcome<T: Sendable>: Sendable {
    public let value: T
    public let summary: String
    public let undoToken: String?

    public init(value: T, summary: String, undoToken: String? = nil) {
        self.value = value
        self.summary = summary
        self.undoToken = undoToken
    }
}

/// UI-agnostic gateway through which `AgentToolDispatcher` reads and mutates BakerCalc's Flour DB,
/// Recipes DB, Active Calculator Workspace, Kitchen Profile, and Persistent Agent Memory.
public protocol AgentWorkspaceGateway: Sendable {
    // Flour Database
    func allFlours() async -> [FlourProfile]
    func createFlour(_ flour: FlourProfile, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile>
    func updateFlour(id: String, patch: AgentFlourPatch, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile>
    func duplicateFlour(id: String, newName: String?, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile>
    func deleteFlour(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String>
    func mergeDuplicateFlours(keepID: String, removeID: String, turnGroupID: String) async throws -> AgentMutationOutcome<String>
    func restoreBuiltInFlours(overwriteModified: Bool, turnGroupID: String) async throws -> AgentMutationOutcome<Int>

    // Recipes Database & Live Workspace
    func allRecipes() async -> [RecipePreset]
    func createRecipe(patch: AgentRecipePatch, loadIntoWorkspace: Bool, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset>
    func updateRecipe(id: String, patch: AgentRecipePatch, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset>
    func duplicateRecipe(id: String, newName: String?, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset>
    func deleteRecipe(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String>
    func activeWorkspace() async -> ActiveWorkspaceState
    func loadRecipeIntoWorkspace(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset>
    func updateActiveWorkspace(patch: AgentRecipePatch, turnGroupID: String) async throws -> AgentMutationOutcome<ActiveWorkspaceState>
    func updateKitchenProfile(
        ambientTempC: String?,
        coldRetardTempC: String?,
        proofingVessel: String?,
        bakingSetup: String?,
        turnGroupID: String
    ) async throws -> AgentMutationOutcome<KitchenEnvironmentProfile>

    // Baker's Logs
    func allBakeLogs() async -> [BakeLogEntry]

    // Persistent Memory
    func allMemories() async -> [AgentMemoryItem]
    func saveMemory(_ item: AgentMemoryItem, turnGroupID: String) async throws -> AgentMutationOutcome<AgentMemoryItem>
    func updateMemory(
        id: String,
        title: String?,
        content: String?,
        category: AgentMemoryCategory?,
        tags: [String]?,
        linkedRecipeIDs: [String]?,
        linkedFlourIDs: [String]?,
        importance: Int?,
        confidence: Double?,
        isPinned: Bool?,
        supersedeOldID: String?,
        turnGroupID: String
    ) async throws -> AgentMutationOutcome<AgentMemoryItem>
    func deleteMemory(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String>
    func recordMemoryAccess(ids: [String]) async
}

/// Shared helper to apply an `AgentFlourPatch` cleanly to a `FlourProfile`.
public enum AgentPatchApplier {
    public static func apply(_ patch: AgentFlourPatch, to existing: FlourProfile) -> FlourProfile {
        var copy = existing
        if let v = patch.brand, !v.isEmpty { copy.brand = v }
        if let v = patch.name, !v.isEmpty { copy.name = v }
        if let v = patch.country, !v.isEmpty { copy.country = v }
        if let v = patch.classification { copy.classification = v }
        if let v = patch.grainType { copy.grainType = v }
        if let v = patch.millingMethod { copy.millingMethod = v }
        if let v = patch.proteinPercent { copy.proteinPercent = v }
        if let v = patch.ashPercent { copy.ashPercent = v }
        if let v = patch.wValue { copy.wValue = v }
        if let v = patch.plRatio { copy.plRatio = v }
        if let v = patch.waterAbsorptionPercent { copy.waterAbsorptionPercent = v }
        if let v = patch.fallingNumberSeconds { copy.fallingNumberSeconds = v }
        if let v = patch.extractionRatePercent { copy.extractionRatePercent = v }
        if let v = patch.isOrganic { copy.isOrganic = v }
        if let v = patch.recommendedUses { copy.recommendedUses = v }
        if let v = patch.notes { copy.notes = v }
        if let v = patch.sourceURL { copy.sourceURL = FlourProfile.cleanSourceURL(v) }
        copy.updatedAt = Date()
        return copy.normalized()
    }

    public static func apply(
        _ patch: AgentRecipePatch,
        to existing: RecipePreset,
        flours: [FlourProfile]
    ) -> RecipePreset {
        var input = existing.input
        applyInputPatch(patch, to: &input)

        var meta = existing.metadataDefaults
        applyMetadataPatch(patch, to: &meta, flours: flours)

        var notes = existing.notes
        if let explicitNotes = patch.notes {
            notes = explicitNotes
        } else if let processChange = patch.processChange, processChange.hasChanges {
            notes = processChange.apply(to: notes)
        }

        let newName = patch.name?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = (newName?.isEmpty == false) ? newName! : existing.name
        let newLoafCount = patch.loafCount ?? existing.loafCount

        let previousAutoSub = RecipePreset.generateSubtitle(for: existing.input)
        let finalSubtitle: String
        if let customSub = patch.subtitle?.trimmingCharacters(in: .whitespacesAndNewlines), !customSub.isEmpty {
            finalSubtitle = customSub
        } else if existing.subtitle.isEmpty || existing.subtitle == previousAutoSub {
            finalSubtitle = RecipePreset.generateSubtitle(for: input)
        } else {
            finalSubtitle = existing.subtitle
        }

        return RecipePreset(
            id: existing.id,
            name: finalName,
            subtitle: finalSubtitle,
            notes: notes,
            input: input,
            loafCount: newLoafCount,
            metadataDefaults: meta.recipeMetadataOnly,
            isBuiltIn: false,
            savedAt: Date()
        )
    }

    public static func makeNewRecipe(
        from patch: AgentRecipePatch,
        flours: [FlourProfile]
    ) -> RecipePreset {
        var input = RecipeInput()
        applyInputPatch(patch, to: &input)

        var meta = BakingContext()
        applyMetadataPatch(patch, to: &meta, flours: flours)

        var notes = patch.notes ?? ""
        if notes.isEmpty, let processChange = patch.processChange, processChange.hasChanges {
            notes = processChange.apply(to: "")
        }

        return RecipePreset.makeSaved(
            name: patch.name ?? "Untitled Bread Formula",
            subtitle: patch.subtitle,
            notes: notes,
            input: input,
            loafCount: patch.loafCount,
            metadataDefaults: meta.recipeMetadataOnly,
            savedAt: Date()
        )
    }

    public static func applyInputPatch(_ patch: AgentRecipePatch, to input: inout RecipeInput) {
        if let style = patch.breadStyle { input.breadStyle = style }
        if let basis = patch.inputBasis { input.inputBasis = basis }
        if let prefType = patch.prefermentType {
            input.prefermentType = prefType
            if prefType == .straightDough {
                input.levainGrams = nil
                input.levainPercent = nil
                input.prefermentYeastPercent = nil
            }
        }
        if let fg = patch.flourGrams {
            input.flourGrams = fg > 0 ? fg : nil
            if fg > 0 { input.targetDoughWeight = nil }
        }
        if let td = patch.targetDoughWeight {
            input.targetDoughWeight = td > 0 ? td : nil
            if td > 0 && patch.flourGrams == nil { input.flourGrams = nil }
        }
        if let wp = patch.waterPercent {
            input.waterPercent = wp
            if patch.waterGrams == nil { input.waterGrams = nil }
        }
        if let wg = patch.waterGrams {
            input.waterGrams = wg > 0 ? wg : nil
            if wg > 0 && patch.waterPercent == nil { input.waterPercent = nil }
        }
        if let lp = patch.levainPercent {
            input.levainPercent = lp > 0.0001 ? lp : nil
            if patch.levainGrams == nil { input.levainGrams = nil }
            if lp > 0.0001 && input.prefermentType == .straightDough {
                input.prefermentType = input.breadStyle == .ryeAndWholeGrain ? .ryeSauerteig : .sourdoughLevain
            }
        }
        if let lg = patch.levainGrams {
            input.levainGrams = lg > 0.0001 ? lg : nil
            if lg > 0.0001 && patch.levainPercent == nil { input.levainPercent = nil }
            if lg > 0.0001 && input.prefermentType == .straightDough {
                input.prefermentType = input.breadStyle == .ryeAndWholeGrain ? .ryeSauerteig : .sourdoughLevain
            }
        }
        if let lh = patch.levainHydration, lh > 0 {
            input.levainHydration = lh
        }
        if let pyp = patch.prefermentYeastPercent {
            input.prefermentYeastPercent = pyp > 0.0001 ? pyp : nil
        }
        if let yt = patch.yeastType {
            input.yeastType = yt
        }
        if let yp = patch.yeastPercent {
            input.yeastPercent = yp > 0.0001 ? yp : nil
            if patch.yeastGrams == nil { input.yeastGrams = nil }
        }
        if let yg = patch.yeastGrams {
            input.yeastGrams = yg > 0.0001 ? yg : nil
            if yg > 0.0001 && patch.yeastPercent == nil { input.yeastPercent = nil }
        }
        if let sp = patch.saltPercent {
            input.saltPercent = sp > 0.0001 ? sp : nil
            if patch.saltGrams == nil { input.saltGrams = nil }
        }
        if let sg = patch.saltGrams {
            input.saltGrams = sg > 0.0001 ? sg : nil
            if sg > 0.0001 && patch.saltPercent == nil { input.saltPercent = nil }
        }
        if let fk = patch.fatKind { input.fatKind = fk }
        if let fp = patch.fatPercent {
            input.fatPercent = fp > 0.0001 ? fp : nil
            if patch.fatGrams == nil { input.fatGrams = nil }
        }
        if let fg = patch.fatGrams {
            input.fatGrams = fg > 0.0001 ? fg : nil
            if fg > 0.0001 && patch.fatPercent == nil { input.fatPercent = nil }
        }
        if let sk = patch.sweetenerKind { input.sweetenerKind = sk }
        if let swp = patch.sweetenerPercent {
            input.sweetenerPercent = swp > 0.0001 ? swp : nil
            if patch.sweetenerGrams == nil { input.sweetenerGrams = nil }
        }
        if let swg = patch.sweetenerGrams {
            input.sweetenerGrams = swg > 0.0001 ? swg : nil
            if swg > 0.0001 && patch.sweetenerPercent == nil { input.sweetenerPercent = nil }
        }
        if let ek = patch.eggKind { input.eggKind = ek }
        if let ep = patch.eggPercent {
            input.eggPercent = ep > 0.0001 ? ep : nil
            if patch.eggGrams == nil { input.eggGrams = nil }
        }
        if let eg = patch.eggGrams {
            input.eggGrams = eg > 0.0001 ? eg : nil
            if eg > 0.0001 && patch.eggPercent == nil { input.eggPercent = nil }
        }
        if let dk = patch.dairyKind { input.dairyKind = dk }
        if let dp = patch.dairyPercent {
            input.dairyPercent = dp > 0.0001 ? dp : nil
            if patch.dairyGrams == nil { input.dairyGrams = nil }
        }
        if let dg = patch.dairyGrams {
            input.dairyGrams = dg > 0.0001 ? dg : nil
            if dg > 0.0001 && patch.dairyPercent == nil { input.dairyPercent = nil }
        }
        if let scald = patch.scaldOrSoaker { input.scaldOrSoaker = scald }
        if let incl = patch.inclusions { input.inclusions = incl }
        if let fin = patch.finishingItems { input.finishingItems = fin }
        if let geom = patch.geometrySpec { input.geometrySpec = geom }
    }

    public static func applyMetadataPatch(
        _ patch: AgentRecipePatch,
        to context: inout BakingContext,
        flours: [FlourProfile]
    ) {
        if let blendSpecs = patch.flourBlendSpecs {
            let resolved: [RecipeFlourComponent] = blendSpecs.compactMap { spec in
                guard spec.percentage > 0, let flour = flours.first(where: { $0.id == spec.flourID }) else {
                    return nil
                }
                return RecipeFlourComponent(flour: flour, percentage: spec.percentage)
            }
            if !resolved.isEmpty || blendSpecs.isEmpty {
                context.flourBlend = resolved
            }
        }
        if let v = patch.flourDescription { context.flourDescription = v }
        if let v = patch.waterTemperatureC { context.waterTemperatureC = BakingContext.formatTemperatureDisplay(v) }
        if let v = patch.levainState { context.levainState = v }
        if let v = patch.targetCrumb { context.targetCrumb = v }
        if let v = patch.targetCrust { context.targetCrust = v }
        if let v = patch.flavorProfile { context.flavorProfile = v }
        if let v = patch.scheduleConstraints { context.scheduleConstraints = v }
    }
}

/// Standalone disk-backed `AgentWorkspaceGateway` actor used by unit tests and headless execution.
public actor DiskAgentWorkspaceGateway: AgentWorkspaceGateway {
    private let flourStore: FlourDatabaseStore
    private let recipeStore: SavedRecipeStore
    private let memoryStore: AgentMemoryStore
    private let bakeLogStore: BakeLogStore?
    private var flours: [FlourProfile]
    private var recipes: [RecipePreset]
    private var memories: [AgentMemoryItem]
    private var bakeLogs: [BakeLogEntry]
    private var workspace: ActiveWorkspaceState

    public init(
        flourStore: FlourDatabaseStore,
        recipeStore: SavedRecipeStore,
        memoryStore: AgentMemoryStore,
        bakeLogStore: BakeLogStore? = nil,
        initialWorkspace: ActiveWorkspaceState? = nil
    ) {
        self.flourStore = flourStore
        self.recipeStore = recipeStore
        self.memoryStore = memoryStore
        self.bakeLogStore = bakeLogStore
        self.flours = (try? flourStore.loadFlours()) ?? []
        self.recipes = (try? recipeStore.loadRecipes()) ?? []
        self.memories = (try? memoryStore.loadMemories()) ?? []
        self.bakeLogs = (try? bakeLogStore?.loadLogs()) ?? []
        if let initialWorkspace {
            self.workspace = initialWorkspace
        } else {
            let emptyInput = RecipeInput()
            self.workspace = ActiveWorkspaceState(
                activeRecipeID: nil,
                recipeName: "Untitled Bread Formula",
                bakerNotes: "",
                loafCount: nil,
                input: emptyInput,
                solved: BakerMathSolver.solve(emptyInput),
                bakingContext: BakingContext()
            )
        }
    }

    public func allFlours() async -> [FlourProfile] { flours }

    public func createFlour(_ flour: FlourProfile, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile> {
        var clean = flour.normalized()
        clean.updatedAt = Date()
        flours = try flourStore.upsert(clean)
        return AgentMutationOutcome(value: clean, summary: "Added flour \(clean.fullLabel)")
    }

    public func updateFlour(id: String, patch: AgentFlourPatch, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile> {
        guard let existing = flours.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Flour not found: \(id)"])
        }
        let updated = AgentPatchApplier.apply(patch, to: existing)
        flours = try flourStore.upsert(updated)
        return AgentMutationOutcome(value: updated, summary: "Updated flour \(updated.fullLabel)")
    }

    public func duplicateFlour(id: String, newName: String?, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile> {
        guard let existing = flours.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Flour not found: \(id)"])
        }
        var copy = existing
        copy.id = UUID().uuidString
        copy.name = (newName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? newName! : "\(existing.name) (Copy)"
        copy.isBuiltIn = false
        copy.updatedAt = Date()
        flours = try flourStore.upsert(copy)
        return AgentMutationOutcome(value: copy, summary: "Duplicated flour as \(copy.fullLabel)")
    }

    public func deleteFlour(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let existing = flours.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Flour not found: \(id)"])
        }
        flours = try flourStore.delete(id: id)
        return AgentMutationOutcome(value: existing.fullLabel, summary: "Deleted flour \(existing.fullLabel)")
    }

    public func mergeDuplicateFlours(keepID: String, removeID: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let keep = flours.first(where: { $0.id == keepID }),
              let remove = flours.first(where: { $0.id == removeID }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Keep or remove flour ID not found."])
        }
        flours = try flourStore.delete(id: removeID)
        // Remap active workspace blend
        workspace.bakingContext.flourBlend = workspace.bakingContext.flourBlend.map { item in
            item.flourID == removeID ? RecipeFlourComponent(id: item.id, flourID: keep.id, percentage: item.percentage, snapshot: keep) : item
        }
        // Remap saved recipes
        var recipesChanged = false
        recipes = recipes.map { recipe in
            guard recipe.metadataDefaults.flourBlend.contains(where: { $0.flourID == removeID }) else { return recipe }
            recipesChanged = true
            var meta = recipe.metadataDefaults
            meta.flourBlend = meta.flourBlend.map { item in
                item.flourID == removeID ? RecipeFlourComponent(id: item.id, flourID: keep.id, percentage: item.percentage, snapshot: keep) : item
            }
            return RecipePreset(id: recipe.id, name: recipe.name, subtitle: recipe.subtitle, notes: recipe.notes, input: recipe.input, loafCount: recipe.loafCount, metadataDefaults: meta, isBuiltIn: false, savedAt: recipe.savedAt)
        }
        if recipesChanged {
            try recipeStore.saveRecipes(recipes)
        }
        return AgentMutationOutcome(value: keep.fullLabel, summary: "Merged \(remove.fullLabel) into \(keep.fullLabel)")
    }

    public func restoreBuiltInFlours(overwriteModified: Bool, turnGroupID: String) async throws -> AgentMutationOutcome<Int> {
        let beforeCount = flours.count
        flours = try flourStore.restoreBuiltInFlours(overwriteModifiedBuiltIns: overwriteModified)
        let diff = max(0, flours.count - beforeCount)
        return AgentMutationOutcome(value: flours.count, summary: "Restored built-in catalog flours (+\(diff) entries)")
    }

    public func allRecipes() async -> [RecipePreset] { recipes }

    public func createRecipe(patch: AgentRecipePatch, loadIntoWorkspace: Bool, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        let created = AgentPatchApplier.makeNewRecipe(from: patch, flours: flours)
        recipes = try recipeStore.upsert(created)
        if loadIntoWorkspace {
            _ = try await loadRecipeIntoWorkspace(id: created.id, turnGroupID: turnGroupID)
        }
        return AgentMutationOutcome(value: created, summary: "Created recipe \"\(created.name)\"")
    }

    public func updateRecipe(id: String, patch: AgentRecipePatch, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        guard let existing = recipes.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Saved recipe not found: \(id)"])
        }
        let updated = AgentPatchApplier.apply(patch, to: existing, flours: flours)
        recipes = try recipeStore.upsert(updated)
        if workspace.activeRecipeID == id {
            _ = try await loadRecipeIntoWorkspace(id: id, turnGroupID: turnGroupID)
        }
        return AgentMutationOutcome(value: updated, summary: "Updated recipe \"\(updated.name)\"")
    }

    public func duplicateRecipe(id: String, newName: String?, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        guard let existing = recipes.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Saved recipe not found: \(id)"])
        }
        let copyName = (newName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? newName! : "\(existing.name) Copy"
        let copy = RecipePreset(id: UUID().uuidString, name: copyName, subtitle: existing.subtitle, notes: existing.notes, input: existing.input, loafCount: existing.loafCount, metadataDefaults: existing.metadataDefaults, isBuiltIn: false, savedAt: Date())
        recipes = try recipeStore.upsert(copy)
        return AgentMutationOutcome(value: copy, summary: "Duplicated recipe as \"\(copy.name)\"")
    }

    public func deleteRecipe(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let existing = recipes.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Saved recipe not found: \(id)"])
        }
        recipes = try recipeStore.delete(id: id)
        if workspace.activeRecipeID == id {
            workspace.activeRecipeID = nil
        }
        return AgentMutationOutcome(value: existing.name, summary: "Deleted recipe \"\(existing.name)\"")
    }

    public func activeWorkspace() async -> ActiveWorkspaceState { workspace }

    public func loadRecipeIntoWorkspace(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        guard let recipe = recipes.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Saved recipe not found: \(id)"])
        }
        var ctx = workspace.bakingContext
        ctx.replaceRecipeMetadata(from: recipe.metadataDefaults)
        workspace = ActiveWorkspaceState(
            activeRecipeID: recipe.id,
            recipeName: recipe.name,
            bakerNotes: recipe.notes,
            loafCount: recipe.loafCount,
            input: recipe.input,
            solved: BakerMathSolver.solve(recipe.input),
            bakingContext: ctx,
            kitchenProfile: workspace.kitchenProfile
        )
        return AgentMutationOutcome(value: recipe, summary: "Loaded \"\(recipe.name)\" into calculator")
    }

    public func updateActiveWorkspace(patch: AgentRecipePatch, turnGroupID: String) async throws -> AgentMutationOutcome<ActiveWorkspaceState> {
        if let name = patch.name, !name.isEmpty { workspace.recipeName = name }
        if let loaves = patch.loafCount { workspace.loafCount = loaves }
        AgentPatchApplier.applyInputPatch(patch, to: &workspace.input)
        AgentPatchApplier.applyMetadataPatch(patch, to: &workspace.bakingContext, flours: flours)
        if let notes = patch.notes {
            workspace.bakerNotes = notes
        } else if let process = patch.processChange, process.hasChanges {
            workspace.bakerNotes = process.apply(to: workspace.bakerNotes)
        }
        workspace.solved = BakerMathSolver.solve(workspace.input)
        return AgentMutationOutcome(value: workspace, summary: "Updated active formula \"\(workspace.recipeName)\"")
    }

    public func updateKitchenProfile(
        ambientTempC: String?,
        coldRetardTempC: String?,
        proofingVessel: String?,
        bakingSetup: String?,
        turnGroupID: String
    ) async throws -> AgentMutationOutcome<KitchenEnvironmentProfile> {
        if let v = ambientTempC { workspace.bakingContext.ambientTempC = BakingContext.formatTemperatureDisplay(v) }
        if let v = coldRetardTempC { workspace.bakingContext.coldRetardTempC = BakingContext.formatTemperatureDisplay(v) }
        if let v = proofingVessel { workspace.bakingContext.proofingVessel = v }
        if let v = bakingSetup { workspace.bakingContext.bakingSetup = v }
        let profile = KitchenEnvironmentProfile(from: workspace.bakingContext)
        workspace.kitchenProfile = profile
        return AgentMutationOutcome(value: profile, summary: "Updated kitchen environment defaults")
    }

    public func allBakeLogs() async -> [BakeLogEntry] {
        if let bakeLogStore, let fresh = try? bakeLogStore.loadLogs() {
            bakeLogs = fresh
        }
        return bakeLogs
    }

    public func allMemories() async -> [AgentMemoryItem] { memories }

    public func saveMemory(_ item: AgentMemoryItem, turnGroupID: String) async throws -> AgentMutationOutcome<AgentMemoryItem> {
        let clean = item.normalized()
        memories = try memoryStore.upsert(clean)
        return AgentMutationOutcome(value: clean, summary: "Saved memory: \(clean.title)")
    }

    public func updateMemory(
        id: String,
        title: String?,
        content: String?,
        category: AgentMemoryCategory?,
        tags: [String]?,
        linkedRecipeIDs: [String]?,
        linkedFlourIDs: [String]?,
        importance: Int?,
        confidence: Double?,
        isPinned: Bool?,
        supersedeOldID: String?,
        turnGroupID: String
    ) async throws -> AgentMutationOutcome<AgentMemoryItem> {
        guard var existing = memories.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Memory not found: \(id)"])
        }
        if let title, !title.isEmpty { existing.title = title }
        if let content, !content.isEmpty { existing.content = content }
        if let category { existing.category = category }
        if let tags { existing.tags = tags }
        if let linkedRecipeIDs { existing.linkedRecipeIDs = linkedRecipeIDs }
        if let linkedFlourIDs { existing.linkedFlourIDs = linkedFlourIDs }
        if let importance { existing.importance = importance }
        if let confidence { existing.confidence = confidence }
        if let isPinned { existing.isPinned = isPinned }
        existing.updatedAt = Date()
        memories = try memoryStore.upsert(existing)
        if let oldID = supersedeOldID, !oldID.isEmpty, oldID != existing.id {
            memories = try memoryStore.supersede(oldID: oldID, withNewID: existing.id)
        }
        return AgentMutationOutcome(value: existing, summary: "Updated memory: \(existing.title)")
    }

    public func deleteMemory(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let existing = memories.first(where: { $0.id == id }) else {
            throw NSError(domain: "BakerCalcAgent", code: 404, userInfo: [NSLocalizedDescriptionKey: "Memory not found: \(id)"])
        }
        memories = try memoryStore.delete(id: id)
        return AgentMutationOutcome(value: existing.title, summary: "Deleted memory: \(existing.title)")
    }

    public func recordMemoryAccess(ids: [String]) async {
        memoryStore.recordAccess(ids: ids)
    }
}
