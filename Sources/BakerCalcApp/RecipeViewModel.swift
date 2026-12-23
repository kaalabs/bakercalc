import Foundation
import Observation
import BakerCalcCore

@MainActor
@Observable
public final class RecipeViewModel {
    // Recipe metadata
    public var recipeName: String = "Country Sourdough"
    public var bakerNotes: String = ""
    public var loafCountText: String = "2"

    /// First-class recipe metadata: Flour blend/protein, Water temp, Levain state,
    /// Home Environment & Equipment (Section 2), and Goals & Constraints (Section 3).
    public var bakingContext: BakingContext = BakingContext() {
        didSet {
            persistLastContext()
        }
    }

    /// UI toggle for the recipe metadata card in the main workspace.
    public var isMetadataCardExpanded: Bool = true
    public var kitchenProfileSavedConfirmation: Bool = false

    // Saved recipes library & sheet state
    public private(set) var savedRecipes: [RecipePreset] = []
    public private(set) var activeRecipeID: String?
    public var recipeSavedConfirmation: String?
    public var recipeStoreError: String?
    public var isSaveRecipeSheetPresented: Bool = false
    public var saveSheetDraftName: String = ""
    public var saveSheetDraftSubtitle: String = ""
    public var isManageRecipesSheetPresented: Bool = false
    public var manageEditingRecipeID: String?
    public var manageEditNameDraft: String = ""
    public var manageEditSubtitleDraft: String = ""
    public var manageRecipePendingDelete: RecipePreset?

    // Flour brand properties database & sheet state
    public var flourDatabase: [FlourProfile] = []
    public var flourStoreError: String?
    public var isFlourDatabaseSheetPresented: Bool = false
    public var selectedFlourIDInBrowser: String?
    public let flourUI = FlourUIState()

    let recipeStore: SavedRecipeStore
    let flourStore: FlourDatabaseStore
    private var saveConfirmationTask: Task<Void, Never>?

    private static let kitchenProfileKey = "bakercalc.recipe.kitchenEnvironmentProfile"
    private static let lastContextKey = "bakercalc.ai.bakingContext"

    // Input basis & preferences
    public var inputBasis: InputBasis = .totalFormula
    public var yeastType: YeastType = .instantDry
    public var roundingMode: WeightRoundingMode = .bakeryPrecision
    public var printLayout: PrintSheetLayout = .recipeAndBenchLog

    // Text inputs (empty string = let the solver calculate it!)
    public var flourGramsText: String = "1000"
    public var waterGramsText: String = ""
    public var waterPercentText: String = "75"
    public var yeastGramsText: String = ""
    public var yeastPercentText: String = ""
    public var levainGramsText: String = ""
    public var levainPercentText: String = "20"
    public var levainHydrationText: String = "100"
    public var saltGramsText: String = ""
    public var saltPercentText: String = "2"
    public var targetDoughWeightText: String = ""

    public init(
        recipeStore: SavedRecipeStore = .default,
        flourStore: FlourDatabaseStore = .default
    ) {
        self.recipeStore = recipeStore
        self.flourStore = flourStore
        self.savedRecipes = (try? recipeStore.loadRecipes()) ?? []
        do {
            self.flourDatabase = try flourStore.loadFlours()
        } catch {
            self.flourDatabase = EuropeanFlourCatalog.allFlours
            self.flourStoreError = "Couldn't load flour database: \(error.localizedDescription)"
        }

        // Restore previously saved context / kitchen profile before loading the initial recipe
        if let profile = Self.loadSavedKitchenProfile() {
            profile.apply(to: &bakingContext)
        } else if let data = UserDefaults.standard.data(forKey: Self.lastContextKey),
                  let saved = try? JSONDecoder().decode(BakingContext.self, from: data) {
            bakingContext = saved
        }
        if let firstSaved = savedRecipes.first {
            applyPreset(firstSaved)
        } else {
            clearAll()
        }
    }

    public var hasSavedKitchenProfile: Bool {
        Self.loadSavedKitchenProfile() != nil
    }

    public func saveCurrentAsKitchenDefaults() {
        let profile = KitchenEnvironmentProfile(from: bakingContext)
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: Self.kitchenProfileKey)
        }
        kitchenProfileSavedConfirmation = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            self?.kitchenProfileSavedConfirmation = false
        }
    }

    public func loadKitchenDefaults() {
        if let profile = Self.loadSavedKitchenProfile() {
            var updated = bakingContext
            profile.apply(to: &updated)
            bakingContext = updated
        }
    }

    public static func loadSavedKitchenProfile() -> KitchenEnvironmentProfile? {
        guard let data = UserDefaults.standard.data(forKey: kitchenProfileKey) else { return nil }
        return try? JSONDecoder().decode(KitchenEnvironmentProfile.self, from: data)
    }

    private func persistLastContext() {
        var toSave = bakingContext
        toSave.specificQuestions = ""
        if let data = try? JSONEncoder().encode(toSave) {
            UserDefaults.standard.set(data, forKey: Self.lastContextKey)
        }
    }

    /// Parses user numeric text flexibly (supports both "." and "," decimal separators).
    public static func parseNumber(_ text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let normalized = trimmed.replacingOccurrences(of: ",", with: ".")
        return Double(normalized)
    }

    public var loafCount: Int? {
        let trimmed = loafCountText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let count = Int(trimmed), count > 0 else { return nil }
        return count
    }

    public var currentInput: RecipeInput {
        RecipeInput(
            inputBasis: inputBasis,
            flourGrams: Self.parseNumber(flourGramsText),
            waterGrams: Self.parseNumber(waterGramsText),
            waterPercent: Self.parseNumber(waterPercentText),
            yeastGrams: Self.parseNumber(yeastGramsText),
            yeastPercent: Self.parseNumber(yeastPercentText),
            yeastType: yeastType,
            levainGrams: Self.parseNumber(levainGramsText),
            levainPercent: Self.parseNumber(levainPercentText),
            levainHydration: Self.parseNumber(levainHydrationText) ?? 100.0,
            saltGrams: Self.parseNumber(saltGramsText),
            saltPercent: Self.parseNumber(saltPercentText),
            targetDoughWeight: Self.parseNumber(targetDoughWeightText)
        )
    }

    public var solved: SolvedRecipe {
        BakerMathSolver.solve(currentInput)
    }

    /// Switches input basis smoothly, converting existing entered Flour/Water values if the recipe is currently solved.
    public func switchInputBasis(to newBasis: InputBasis) {
        guard newBasis != inputBasis else { return }
        let previousSolved = solved
        inputBasis = newBasis

        if previousSolved.status == .solved {
            if !flourGramsText.trimmingCharacters(in: .whitespaces).isEmpty {
                let targetVal = (newBasis == .totalFormula)
                    ? previousSolved.totalFlour?.value
                    : previousSolved.netFlour?.value
                if let val = targetVal {
                    flourGramsText = Self.formatEditableNumber(val)
                }
            }
            if !waterGramsText.trimmingCharacters(in: .whitespaces).isEmpty {
                let targetVal = (newBasis == .totalFormula)
                    ? previousSolved.totalWater?.value
                    : previousSolved.netWater?.value
                if let val = targetVal {
                    waterGramsText = Self.formatEditableNumber(val)
                }
            }
        }
    }

    /// Converts yeast inputs proportionally when switching yeast type (optional helper).
    public func convertYeastType(to newType: YeastType, scaleExistingDosage: Bool) {
        let oldType = yeastType
        yeastType = newType
        guard scaleExistingDosage, oldType != newType else { return }

        if let g = Self.parseNumber(yeastGramsText), g > 0 {
            yeastGramsText = Self.formatEditableNumber(oldType.convert(g, to: newType), maxDecimals: 2)
        }
        if let p = Self.parseNumber(yeastPercentText), p > 0 {
            yeastPercentText = Self.formatEditableNumber(oldType.convert(p, to: newType), maxDecimals: 2)
        }
    }

    public func applyPreset(_ preset: RecipePreset) {
        activeRecipeID = preset.id
        recipeName = preset.name
        bakerNotes = preset.notes
        loafCountText = preset.loafCount.map(String.init) ?? ""
        inputBasis = preset.input.inputBasis
        yeastType = preset.input.yeastType
        flourGramsText = preset.input.flourGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        waterGramsText = preset.input.waterGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        waterPercentText = preset.input.waterPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        yeastGramsText = preset.input.yeastGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        yeastPercentText = preset.input.yeastPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        levainGramsText = preset.input.levainGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        levainPercentText = preset.input.levainPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        levainHydrationText = Self.formatEditableNumber(preset.input.levainHydration, maxDecimals: 2)
        saltGramsText = preset.input.saltGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        saltPercentText = preset.input.saltPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        targetDoughWeightText = preset.input.targetDoughWeight.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""

        // Restore recipe-specific metadata (flour blend, levain state, target crumb/crust/flavor/schedule)
        // while keeping the baker's home kitchen environment intact!
        var updatedContext = bakingContext
        updatedContext.replaceRecipeMetadata(from: preset.metadataDefaults)
        updatedContext.flourBlend = resolvedFlourComponents(updatedContext.flourBlend)
        bakingContext = updatedContext
    }

    // MARK: - Saved Recipes Management

    /// The currently loaded user-saved recipe, or `nil` when viewing a built-in example or unsaved formula.
    public var activeSavedRecipe: RecipePreset? {
        guard let activeRecipeID else { return nil }
        return savedRecipes.first { $0.id == activeRecipeID }
    }

    /// True when the active user-saved recipe has been edited since it was loaded or last saved.
    public var hasUnsavedChangesForActiveSavedRecipe: Bool {
        guard let active = activeSavedRecipe else { return false }
        let trimmedName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName != active.name
            || bakerNotes != active.notes
            || loafCount != active.loafCount
            || currentInput != active.input
            || bakingContext.recipeMetadataOnly != active.metadataDefaults.recipeMetadataOnly
    }

    /// Auto-generated bakery subtitle for the current formula.
    public var generatedSubtitleForCurrentRecipe: String {
        RecipePreset.generateSubtitle(for: currentInput, solved: solved)
    }

    /// Case-insensitive lookup for an existing saved recipe with the given name.
    public func existingSavedRecipe(named name: String, excludingID: String? = nil) -> RecipePreset? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return savedRecipes.first {
            $0.id != excludingID && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }
    }

    /// Saves immediately if editing an existing saved recipe, or opens the Save Recipe sheet for a new recipe.
    public func triggerSaveRecipe() {
        if activeSavedRecipe != nil {
            updateActiveSavedRecipe()
        } else {
            presentSaveAsNewSheet()
        }
    }

    /// Opens the Save Recipe sheet pre-filled with a sensible default name.
    public func presentSaveAsNewSheet() {
        let trimmed = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "Untitled Bread Formula" {
            saveSheetDraftName = ""
        } else if let activeSaved = activeSavedRecipe, activeSaved.name.caseInsensitiveCompare(trimmed) == .orderedSame {
            saveSheetDraftName = "\(trimmed) Copy"
        } else {
            saveSheetDraftName = trimmed
        }
        saveSheetDraftSubtitle = ""
        recipeStoreError = nil
        isSaveRecipeSheetPresented = true
    }

    /// Saves the current formula as a new recipe (or overwrites `overwriteID` if provided).
    @discardableResult
    public func saveCurrentRecipe(
        name: String,
        customSubtitle: String? = nil,
        overwriteID: String? = nil
    ) -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return false }

        let saved = RecipePreset.makeSaved(
            id: overwriteID ?? UUID().uuidString,
            name: trimmedName,
            subtitle: customSubtitle,
            notes: bakerNotes,
            input: currentInput,
            loafCount: loafCount,
            metadataDefaults: bakingContext.recipeMetadataOnly,
            savedAt: Date()
        )

        do {
            savedRecipes = try recipeStore.upsert(saved)
            recipeName = saved.name
            activeRecipeID = saved.id
            recipeStoreError = nil
            showSavedConfirmation(overwriteID != nil ? "Updated" : "Saved")
            return true
        } catch {
            recipeStoreError = "Couldn't save recipe: \(error.localizedDescription)"
            return false
        }
    }

    /// Updates the currently active saved recipe in place with any formula, metadata, or name edits.
    @discardableResult
    public func updateActiveSavedRecipe() -> Bool {
        guard let active = activeSavedRecipe else { return false }
        let trimmedName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? active.name : trimmedName

        // Preserve user-customized subtitle; refresh automatically if it was auto-generated.
        let previousAutoSubtitle = RecipePreset.generateSubtitle(for: active.input)
        let subtitleToUse: String? = (active.subtitle.isEmpty || active.subtitle == previousAutoSubtitle)
            ? nil
            : active.subtitle

        return saveCurrentRecipe(name: finalName, customSubtitle: subtitleToUse, overwriteID: active.id)
    }

    /// Renames a saved recipe in place and persists the change.
    @discardableResult
    public func renameSavedRecipe(id: String, newName: String, newSubtitle: String? = nil) -> Bool {
        let trimmedName = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty,
              let existing = savedRecipes.first(where: { $0.id == id }) else {
            return false
        }

        let trimmedSubtitle = newSubtitle?.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalSubtitle: String
        if let trimmedSubtitle, !trimmedSubtitle.isEmpty {
            finalSubtitle = trimmedSubtitle
        } else if newSubtitle != nil {
            finalSubtitle = RecipePreset.generateSubtitle(for: existing.input)
        } else {
            finalSubtitle = existing.subtitle
        }

        let updated = RecipePreset(
            id: existing.id,
            name: trimmedName,
            subtitle: finalSubtitle,
            notes: existing.notes,
            input: existing.input,
            loafCount: existing.loafCount,
            metadataDefaults: existing.metadataDefaults,
            isBuiltIn: false,
            savedAt: Date()
        )

        do {
            savedRecipes = try recipeStore.upsert(updated)
            if activeRecipeID == id {
                recipeName = updated.name
            }
            recipeStoreError = nil
            return true
        } catch {
            recipeStoreError = "Couldn't rename recipe: \(error.localizedDescription)"
            return false
        }
    }

    /// Creates a persisted copy of an existing saved recipe.
    @discardableResult
    public func duplicateSavedRecipe(id: String) -> Bool {
        guard let existing = savedRecipes.first(where: { $0.id == id }) else { return false }
        let copy = RecipePreset(
            id: UUID().uuidString,
            name: "\(existing.name) Copy",
            subtitle: existing.subtitle,
            notes: existing.notes,
            input: existing.input,
            loafCount: existing.loafCount,
            metadataDefaults: existing.metadataDefaults,
            isBuiltIn: false,
            savedAt: Date()
        )
        do {
            savedRecipes = try recipeStore.upsert(copy)
            recipeStoreError = nil
            return true
        } catch {
            recipeStoreError = "Couldn't duplicate recipe: \(error.localizedDescription)"
            return false
        }
    }

    /// Deletes a saved recipe from disk and removes it from the recipe picker.
    @discardableResult
    public func deleteSavedRecipe(id: String) -> Bool {
        do {
            savedRecipes = try recipeStore.delete(id: id)
            if activeRecipeID == id {
                activeRecipeID = nil
            }
            recipeStoreError = nil
            return true
        } catch {
            recipeStoreError = "Couldn't delete recipe: \(error.localizedDescription)"
            return false
        }
    }

    private func showSavedConfirmation(_ label: String) {
        saveConfirmationTask?.cancel()
        recipeSavedConfirmation = label
        saveConfirmationTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.recipeSavedConfirmation = nil
        }
    }

    public func clearAll() {
        activeRecipeID = nil
        recipeName = "Untitled Bread Formula"
        bakerNotes = ""
        loafCountText = ""
        flourGramsText = ""
        waterGramsText = ""
        waterPercentText = ""
        yeastGramsText = ""
        yeastPercentText = ""
        levainGramsText = ""
        levainPercentText = ""
        levainHydrationText = "100"
        saltGramsText = ""
        saltPercentText = ""
        targetDoughWeightText = ""

        // Clear per-recipe metadata while preserving the baker's saved Home Kitchen Profile
        var fresh = BakingContext()
        if let savedKitchen = Self.loadSavedKitchenProfile() {
            savedKitchen.apply(to: &fresh)
        } else {
            KitchenEnvironmentProfile(from: bakingContext).apply(to: &fresh)
        }
        bakingContext = fresh
    }

    public func scaleToTotalFlour(_ grams: Double) {
        inputBasis = .totalFormula
        targetDoughWeightText = ""
        flourGramsText = Self.formatEditableNumber(grams)
    }

    /// Captures all editable recipe inputs and metadata for snapshot/undo when applying AI suggestions.
    public struct FormulaSnapshot: Equatable, Sendable {
        public let inputBasis: InputBasis
        public let yeastType: YeastType
        public let loafCountText: String
        public let flourGramsText: String
        public let waterGramsText: String
        public let waterPercentText: String
        public let yeastGramsText: String
        public let yeastPercentText: String
        public let levainGramsText: String
        public let levainPercentText: String
        public let levainHydrationText: String
        public let saltGramsText: String
        public let saltPercentText: String
        public let targetDoughWeightText: String
        public let bakerNotes: String
        public let bakingContext: BakingContext
    }

    public func takeSnapshot() -> FormulaSnapshot {
        FormulaSnapshot(
            inputBasis: inputBasis,
            yeastType: yeastType,
            loafCountText: loafCountText,
            flourGramsText: flourGramsText,
            waterGramsText: waterGramsText,
            waterPercentText: waterPercentText,
            yeastGramsText: yeastGramsText,
            yeastPercentText: yeastPercentText,
            levainGramsText: levainGramsText,
            levainPercentText: levainPercentText,
            levainHydrationText: levainHydrationText,
            saltGramsText: saltGramsText,
            saltPercentText: saltPercentText,
            targetDoughWeightText: targetDoughWeightText,
            bakerNotes: bakerNotes,
            bakingContext: bakingContext
        )
    }

    public func restore(from snapshot: FormulaSnapshot) {
        inputBasis = snapshot.inputBasis
        yeastType = snapshot.yeastType
        loafCountText = snapshot.loafCountText
        flourGramsText = snapshot.flourGramsText
        waterGramsText = snapshot.waterGramsText
        waterPercentText = snapshot.waterPercentText
        yeastGramsText = snapshot.yeastGramsText
        yeastPercentText = snapshot.yeastPercentText
        levainGramsText = snapshot.levainGramsText
        levainPercentText = snapshot.levainPercentText
        levainHydrationText = snapshot.levainHydrationText
        saltGramsText = snapshot.saltGramsText
        saltPercentText = snapshot.saltPercentText
        targetDoughWeightText = snapshot.targetDoughWeightText
        bakerNotes = snapshot.bakerNotes
        bakingContext = snapshot.bakingContext
    }

    // MARK: - Agent Gateway Helpers

    func persistAndReplaceSavedRecipes(_ updated: [RecipePreset], activeID: String? = nil, preserveActiveID: Bool = true) throws {
        try recipeStore.saveRecipes(updated)
        savedRecipes = updated
        if !preserveActiveID {
            activeRecipeID = activeID
        } else if let currentID = activeRecipeID, !updated.contains(where: { $0.id == currentID }) {
            activeRecipeID = nil
        }
        recipeStoreError = nil
    }

    func upsertSavedRecipeFromAgent(_ recipe: RecipePreset) throws -> RecipePreset {
        savedRecipes = try recipeStore.upsert(recipe)
        recipeStoreError = nil
        if activeRecipeID == recipe.id {
            applyPreset(recipe)
        }
        return recipe
    }

    func restoreFloursSnapshot(_ flours: [FlourProfile], activeBlend: [RecipeFlourComponent]) throws {
        try flourStore.saveFlours(flours)
        flourDatabase = flours
        flourStoreError = nil
        var ctx = bakingContext
        ctx.flourBlend = activeBlend
        bakingContext = ctx
    }

    func applyAgentWorkspacePatch(_ patch: AgentRecipePatch) {
        if let name = patch.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            recipeName = name
        }
        if let basis = patch.inputBasis {
            inputBasis = basis
        }
        if let fg = patch.flourGrams {
            flourGramsText = fg > 0 ? Self.formatEditableNumber(fg, maxDecimals: 1) : ""
            if fg > 0 { targetDoughWeightText = "" }
        }
        if let td = patch.targetDoughWeight {
            targetDoughWeightText = td > 0 ? Self.formatEditableNumber(td, maxDecimals: 1) : ""
            if td > 0 && patch.flourGrams == nil { flourGramsText = "" }
        }
        if let wp = patch.waterPercent {
            waterPercentText = Self.formatEditableNumber(wp, maxDecimals: 1)
            if patch.waterGrams == nil { waterGramsText = "" }
        }
        if let wg = patch.waterGrams {
            waterGramsText = wg > 0 ? Self.formatEditableNumber(wg, maxDecimals: 1) : ""
            if wg > 0 && patch.waterPercent == nil { waterPercentText = "" }
        }
        if let lp = patch.levainPercent {
            levainPercentText = lp > 0.0001 ? Self.formatEditableNumber(lp, maxDecimals: 1) : ""
            if patch.levainGrams == nil { levainGramsText = "" }
        }
        if let lg = patch.levainGrams {
            levainGramsText = lg > 0.0001 ? Self.formatEditableNumber(lg, maxDecimals: 1) : ""
            if lg > 0.0001 && patch.levainPercent == nil { levainPercentText = "" }
        }
        if let lh = patch.levainHydration, lh > 0 {
            levainHydrationText = Self.formatEditableNumber(lh, maxDecimals: 1)
        }
        if let yt = patch.yeastType {
            yeastType = yt
        }
        if let yp = patch.yeastPercent {
            yeastPercentText = yp > 0.0001 ? Self.formatEditableNumber(yp, maxDecimals: 2) : ""
            if patch.yeastGrams == nil { yeastGramsText = "" }
        }
        if let yg = patch.yeastGrams {
            yeastGramsText = yg > 0.0001 ? Self.formatEditableNumber(yg, maxDecimals: 2) : ""
            if yg > 0.0001 && patch.yeastPercent == nil { yeastPercentText = "" }
        }
        if let sp = patch.saltPercent {
            saltPercentText = sp > 0.0001 ? Self.formatEditableNumber(sp, maxDecimals: 2) : ""
            if patch.saltGrams == nil { saltGramsText = "" }
        }
        if let sg = patch.saltGrams {
            saltGramsText = sg > 0.0001 ? Self.formatEditableNumber(sg, maxDecimals: 2) : ""
            if sg > 0.0001 && patch.saltPercent == nil { saltPercentText = "" }
        }
        if let loaves = patch.loafCount {
            loafCountText = loaves > 0 ? "\(loaves)" : ""
        }

        var updatedContext = bakingContext
        AgentPatchApplier.applyMetadataPatch(patch, to: &updatedContext, flours: flourDatabase)
        if updatedContext != bakingContext {
            bakingContext = updatedContext
        }

        if let notes = patch.notes {
            bakerNotes = notes
        } else if let process = patch.processChange, process.hasChanges {
            bakerNotes = process.apply(to: bakerNotes)
        }
    }

    func updateKitchenProfileFromAgent(
        ambientTempC: String?,
        coldRetardTempC: String?,
        proofingVessel: String?,
        bakingSetup: String?
    ) -> KitchenEnvironmentProfile {
        var updated = bakingContext
        if let v = ambientTempC { updated.ambientTempC = BakingContext.formatTemperatureDisplay(v) }
        if let v = coldRetardTempC { updated.coldRetardTempC = BakingContext.formatTemperatureDisplay(v) }
        if let v = proofingVessel { updated.proofingVessel = v }
        if let v = bakingSetup { updated.bakingSetup = v }
        bakingContext = updated
        let profile = KitchenEnvironmentProfile(from: updated)
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: Self.kitchenProfileKey)
        }
        return profile
    }

    func restoreKitchenProfileSnapshot(_ previousProfile: KitchenEnvironmentProfile?, context: BakingContext) {
        if let previousProfile, let data = try? JSONEncoder().encode(previousProfile) {
            UserDefaults.standard.set(data, forKey: Self.kitchenProfileKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.kitchenProfileKey)
        }
        bakingContext = context
    }

    func restoreActiveRecipeIdentity(name: String, activeID: String?, snapshot: FormulaSnapshot) {
        recipeName = name
        activeRecipeID = activeID
        restore(from: snapshot)
    }

    /// Applies an AI-suggested baker's percentage patch cleanly without creating over-constrained gram conflicts.
    public func applyFormulaPatch(_ patch: FormulaPatch) {
        guard patch.hasChanges else { return }

        // Ensure there is a clean anchor (Total Flour or Target Dough Weight) before replacing gram-constrained fields.
        let currentSolved = solved
        if flourGramsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            targetDoughWeightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let tf = currentSolved.totalFlour?.value {
            inputBasis = .totalFormula
            flourGramsText = Self.formatEditableNumber(tf)
        }

        if let newHydration = patch.waterPercent {
            waterGramsText = ""
            waterPercentText = Self.formatEditableNumber(newHydration, maxDecimals: 1)
        }
        if let newLevainPct = patch.levainPercent {
            levainGramsText = ""
            levainPercentText = newLevainPct <= 0.0001 ? "" : Self.formatEditableNumber(newLevainPct, maxDecimals: 1)
        }
        if let newLevainHydr = patch.levainHydration {
            levainHydrationText = Self.formatEditableNumber(newLevainHydr, maxDecimals: 1)
        }
        if let newSaltPct = patch.saltPercent {
            saltGramsText = ""
            saltPercentText = newSaltPct <= 0.0001 ? "" : Self.formatEditableNumber(newSaltPct, maxDecimals: 2)
        }
        if let newYeastPct = patch.yeastPercent {
            yeastGramsText = ""
            yeastPercentText = newYeastPct <= 0.0001 ? "" : Self.formatEditableNumber(newYeastPct, maxDecimals: 2)
        }
    }

    /// Incorporates an AI Baker Consultant proposal (formula, metadata, and/or process) cleanly into the active recipe.
    public func applyConsultantProposal(
        _ proposal: BakerConsultantProposal,
        scope: ProposalApplyScope = .all
    ) {
        let shouldApplyRecipe = (scope == .all || scope == .recipeOnly)
        let shouldApplyProcess = (scope == .all || scope == .processOnly)

        if shouldApplyRecipe {
            if let formula = proposal.formula, formula.hasChanges {
                applyConsultantFormulaChange(formula)
            }
            if let metadata = proposal.metadata, metadata.hasChanges {
                var updatedContext = bakingContext
                metadata.apply(to: &updatedContext)
                bakingContext = updatedContext
            }
        }

        if shouldApplyProcess, let process = proposal.process, process.hasChanges {
            bakerNotes = process.apply(to: bakerNotes)
        }
    }

    private func applyConsultantFormulaChange(_ change: RecipeFormulaChange) {
        let previousSolved = solved

        // If rescaling batch weight (flour_grams or target_dough_weight), convert any gram-only
        // ingredient constraints to their solved percentages first so the whole batch scales cleanly.
        let isRescalingBatch = (change.flourGrams != nil && (change.flourGrams ?? 0) > 0) ||
            (change.targetDoughWeight != nil && (change.targetDoughWeight ?? 0) > 0)

        if isRescalingBatch && previousSolved.status == .solved {
            if change.waterPercent == nil,
               !waterGramsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               waterPercentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let trueHydr = previousSolved.trueHydrationPercent?.value {
                waterGramsText = ""
                waterPercentText = Self.formatEditableNumber(trueHydr, maxDecimals: 1)
            }
            if change.levainPercent == nil,
               !levainGramsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               levainPercentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let levPct = previousSolved.levainPercent?.value, levPct > 0.0001 {
                levainGramsText = ""
                levainPercentText = Self.formatEditableNumber(levPct, maxDecimals: 1)
            }
            if change.yeastPercent == nil,
               !yeastGramsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               yeastPercentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let yeastPct = previousSolved.yeastPercent?.value, yeastPct > 0.0001 {
                yeastGramsText = ""
                yeastPercentText = Self.formatEditableNumber(yeastPct, maxDecimals: 2)
            }
            if change.saltPercent == nil,
               !saltGramsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               saltPercentText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
               let saltPct = previousSolved.saltPercent?.value, saltPct > 0.0001 {
                saltGramsText = ""
                saltPercentText = Self.formatEditableNumber(saltPct, maxDecimals: 2)
            }
        }

        if let newFlour = change.flourGrams, newFlour > 0 {
            inputBasis = .totalFormula
            targetDoughWeightText = ""
            flourGramsText = Self.formatEditableNumber(newFlour, maxDecimals: 1)
        } else if let newTargetDough = change.targetDoughWeight, newTargetDough > 0 {
            inputBasis = .totalFormula
            flourGramsText = ""
            targetDoughWeightText = Self.formatEditableNumber(newTargetDough, maxDecimals: 1)
        }

        if let newYeastType = change.yeastType {
            if change.yeastPercent != nil {
                // New dosage is explicitly specified for the target yeast type — switch without rescaling.
                yeastType = newYeastType
            } else {
                convertYeastType(to: newYeastType, scaleExistingDosage: true)
            }
        }

        let pctPatch = change.toFormulaPatch()
        if pctPatch.hasChanges {
            applyFormulaPatch(pctPatch)
        }

        if let newLoafCount = change.loafCount, newLoafCount > 0 {
            loafCountText = "\(newLoafCount)"
        }
    }

    public static func formatEditableNumber(_ value: Double, maxDecimals: Int = 1) -> String {
        if abs(value.rounded() - value) < 0.005 {
            return String(format: "%.0f", value)
        }
        let formatted = String(format: "%.\(maxDecimals)f", value)
        // Trim trailing zeros after decimal
        if formatted.contains(".") {
            var s = formatted
            while s.last == "0" { s.removeLast() }
            if s.last == "." { s.removeLast() }
            return s
        }
        return formatted
    }
}
