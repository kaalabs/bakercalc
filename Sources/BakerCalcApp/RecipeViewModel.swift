import Foundation
import Observation
import BakerCalcCore

@MainActor
@Observable
public final class RecipeViewModel {
    // Active Bread-Style Template & Quick Template Picker state
    public var breadStyle: BreadStyleID = .sourdoughBread
    public var isQuickTemplatePickerPresented: Bool = false
    public var quickTemplatePickerSelection: BreadStyleID = .sourdoughBread
    /// Non-nil right after a non-destructive template switch on an existing formula so the UI can offer a 1-click starter preset or undo.
    public var styleSwitchBannerStyle: BreadStyleID?
    public var lastStyleSwitchSnapshot: FormulaSnapshot?
    public var lastStyleSwitchUndoLabel: String?
    /// Optional ingredient slots explicitly revealed by the user via `+ Add Ingredient` chips for the current recipe.
    public var visibleExtraSlots: Set<IngredientSlot> = []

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
    public var kitchenProfileSavedLabel: String = "Kitchen Saved"

    // Saved recipes library & sheet state
    public private(set) var savedRecipes: [RecipePreset] = []
    public private(set) var activeRecipeID: String?
    /// Ephemeral session identifier for unsaved scratch formulas (reset only when starting/clearing/replacing a formula).
    public private(set) var workingFormulaSessionID: String = UUID().uuidString

    /// Canonical scope key for per-recipe AI Recipe Check convergence trajectories (`saved:<id>` or `session:<uuid>`).
    public var auditTrajectoryScopeKey: String {
        AuditTrajectoryStore.makeScopeKey(
            savedRecipeID: activeRecipeID,
            workingSessionID: workingFormulaSessionID
        )
    }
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
    public var manageStyleFilter: BreadStyleID?

    // Flour brand properties database & sheet state
    public var flourDatabase: [FlourProfile] = []
    public var flourStoreError: String?
    public var isFlourDatabaseSheetPresented: Bool = false
    public var selectedFlourIDInBrowser: String?
    public let flourUI = FlourUIState()

    let recipeStore: SavedRecipeStore
    let flourStore: FlourDatabaseStore
    let trajectoryStore: AuditTrajectoryStore
    private var saveConfirmationTask: Task<Void, Never>?

    private static let legacyKitchenProfileKey = "bakercalc.recipe.kitchenEnvironmentProfile"
    private static let kitchenDefaultsV2Key = "bakercalc.recipe.kitchenDefaultsProfileV2"
    private static let lastContextKey = "bakercalc.ai.bakingContext"

    // Input basis & preferences
    public var inputBasis: InputBasis = .totalFormula
    public var yeastType: YeastType = .instantDry
    public var prefermentType: PrefermentType = .sourdoughLevain
    public var roundingMode: WeightRoundingMode = .bakeryPrecision
    public var printLayout: PrintSheetLayout = .recipeAndBenchLog

    // Core formula text inputs (empty string = let the solver calculate it!)
    public var flourGramsText: String = "1000"
    public var waterGramsText: String = ""
    public var waterPercentText: String = "75"
    public var yeastGramsText: String = ""
    public var yeastPercentText: String = ""
    public var levainGramsText: String = ""
    public var levainPercentText: String = "20"
    public var levainHydrationText: String = "100"
    public var prefermentYeastPercentText: String = ""
    public var saltGramsText: String = ""
    public var saltPercentText: String = "2"
    public var targetDoughWeightText: String = ""

    // Style-aware enrichment inputs
    public var fatGramsText: String = ""
    public var fatPercentText: String = ""
    public var fatKind: FatKind = .oliveOil

    public var sweetenerGramsText: String = ""
    public var sweetenerPercentText: String = ""
    public var sweetenerKind: SweetenerKind = .sugar

    public var eggGramsText: String = ""
    public var eggPercentText: String = ""
    public var eggKind: EggKind = .wholeEgg

    public var dairyGramsText: String = ""
    public var dairyPercentText: String = ""
    public var dairyKind: DairyKind = .wholeMilk

    // Optional scald/soaker, inclusions, finishing items, and pan/ball geometry scaler
    public var scaldOrSoaker: ScaldOrSoakerInput?
    public var inclusions: [DoughInclusionItem] = []
    public var finishingItems: [FinishingSpecItem] = []
    public var geometrySpec: BatchGeometrySpec?

    public init(
        recipeStore: SavedRecipeStore = .default,
        flourStore: FlourDatabaseStore = .default,
        trajectoryStore: AuditTrajectoryStore = .default
    ) {
        self.recipeStore = recipeStore
        self.flourStore = flourStore
        self.trajectoryStore = trajectoryStore
        self.savedRecipes = (try? recipeStore.loadRecipes()) ?? []
        do {
            self.flourDatabase = try flourStore.loadFlours()
        } catch {
            self.flourDatabase = EuropeanFlourCatalog.allFlours
            self.flourStoreError = "Couldn't load flour database: \(error.localizedDescription)"
        }

        // Restore previously saved context / two-layer kitchen profile before loading initial recipe
        let kitchenDefaults = Self.loadKitchenDefaultsProfile()
        if let kitchenDefaults {
            kitchenDefaults.apply(to: &bakingContext, for: breadStyle, fallbackToTemplateDefaults: false)
        } else if let data = UserDefaults.standard.data(forKey: Self.lastContextKey),
                  let saved = try? JSONDecoder().decode(BakingContext.self, from: data) {
            bakingContext = saved
        }

        if let firstSaved = savedRecipes.first {
            applyPreset(firstSaved)
            isQuickTemplatePickerPresented = false
        } else {
            clearAll(presentTemplatePicker: true)
        }
    }

    /// Active template descriptor from `BreadStyleRegistry`.
    public var activeTemplate: BreadStyleTemplate {
        BreadStyleRegistry.template(for: breadStyle)
    }

    // MARK: - Progressive Disclosure Helpers

    /// True if a given ingredient slot should be displayed in the Formula Variables card.
    public func isSlotVisible(_ slot: IngredientSlot) -> Bool {
        if activeTemplate.primarySlots.contains(slot) || visibleExtraSlots.contains(slot) {
            return true
        }
        return hasPopulatedValue(for: slot)
    }

    /// True if a slot currently contains user-entered non-empty values.
    public func hasPopulatedValue(for slot: IngredientSlot) -> Bool {
        switch slot {
        case .preferment:
            return prefermentType != .straightDough && (!levainGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !levainPercentText.trimmingCharacters(in: .whitespaces).isEmpty)
        case .yeast:
            return !yeastGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !yeastPercentText.trimmingCharacters(in: .whitespaces).isEmpty
        case .salt:
            return !saltGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !saltPercentText.trimmingCharacters(in: .whitespaces).isEmpty
        case .fat:
            return !fatGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !fatPercentText.trimmingCharacters(in: .whitespaces).isEmpty
        case .sweetener:
            return !sweetenerGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !sweetenerPercentText.trimmingCharacters(in: .whitespaces).isEmpty
        case .eggs:
            return !eggGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !eggPercentText.trimmingCharacters(in: .whitespaces).isEmpty
        case .dairy:
            return !dairyGramsText.trimmingCharacters(in: .whitespaces).isEmpty || !dairyPercentText.trimmingCharacters(in: .whitespaces).isEmpty
        case .scaldOrSoaker:
            return scaldOrSoaker != nil
        case .inclusions:
            return !inclusions.isEmpty
        case .finishing:
            return !finishingItems.isEmpty
        }
    }

    /// True when a slot holds values carried over from another bread style that aren't primary or standard optional for this template.
    public func isCarriedOverSlot(_ slot: IngredientSlot) -> Bool {
        guard hasPopulatedValue(for: slot) else { return false }
        return !activeTemplate.primarySlots.contains(slot) && !activeTemplate.optionalSlots.contains(slot)
    }

    /// Optional slots that can still be revealed via `+ Add Ingredient` chips.
    public var availableAddableSlots: [IngredientSlot] {
        let candidates = activeTemplate.optionalSlots + IngredientSlot.allCases.filter {
            !activeTemplate.primarySlots.contains($0) && !activeTemplate.optionalSlots.contains($0)
        }
        var seen = Set<IngredientSlot>()
        return candidates.filter { slot in
            guard seen.insert(slot).inserted else { return false }
            return !isSlotVisible(slot)
        }
    }

    public func revealSlot(_ slot: IngredientSlot) {
        visibleExtraSlots.insert(slot)
        switch slot {
        case .preferment:
            if prefermentType == .straightDough {
                prefermentType = activeTemplate.supportedPrefermentTypes.first(where: { $0 != .straightDough }) ?? .sourdoughLevain
                levainHydrationText = Self.formatEditableNumber(prefermentType.defaultHydration, maxDecimals: 0)
            }
        case .scaldOrSoaker:
            if scaldOrSoaker == nil {
                let kind = activeTemplate.defaultScaldKind ?? .tangzhong
                scaldOrSoaker = ScaldOrSoakerInput(kind: kind)
            }
        case .inclusions:
            if inclusions.isEmpty {
                inclusions.append(DoughInclusionItem(name: "", grams: nil, percent: 15))
            }
        case .finishing:
            if finishingItems.isEmpty {
                finishingItems.append(FinishingSpecItem(name: "", amountDescription: ""))
            }
        default:
            break
        }
    }

    public func clearSlot(_ slot: IngredientSlot) {
        visibleExtraSlots.remove(slot)
        switch slot {
        case .preferment:
            levainGramsText = ""
            levainPercentText = ""
            prefermentYeastPercentText = ""
            if activeTemplate.defaultPrefermentType == .straightDough {
                prefermentType = .straightDough
            }
        case .yeast:
            yeastGramsText = ""
            yeastPercentText = ""
        case .salt:
            saltGramsText = ""
            saltPercentText = ""
        case .fat:
            fatGramsText = ""
            fatPercentText = ""
        case .sweetener:
            sweetenerGramsText = ""
            sweetenerPercentText = ""
        case .eggs:
            eggGramsText = ""
            eggPercentText = ""
        case .dairy:
            dairyGramsText = ""
            dairyPercentText = ""
        case .scaldOrSoaker:
            scaldOrSoaker = nil
        case .inclusions:
            inclusions = []
        case .finishing:
            finishingItems = []
        }
    }

    // MARK: - Bread-Style Template Switching & Starter Presets

    /// Non-destructive template switch: preserves all user-entered numbers and notes, adapts UI, advisories,
    /// geometry scaler, per-style equipment defaults (when blank or matching previous template default), and AI context.
    public func selectBreadStyle(_ newStyle: BreadStyleID, showStarterBanner: Bool = true) {
        guard newStyle != breadStyle else { return }
        let oldTemplate = activeTemplate
        let newTemplate = BreadStyleRegistry.template(for: newStyle)

        lastStyleSwitchSnapshot = takeSnapshot()
        lastStyleSwitchUndoLabel = "Switched to \(newTemplate.displayName)"

        breadStyle = newStyle

        // Adapt ingredient kinds ONLY if those slots are currently empty (never mutate user-entered ingredients!)
        if !hasPopulatedValue(for: .fat) {
            fatKind = newTemplate.defaultFatKind
        }
        if !hasPopulatedValue(for: .sweetener) {
            sweetenerKind = newTemplate.defaultSweetenerKind
        }
        if !hasPopulatedValue(for: .eggs) {
            eggKind = newTemplate.defaultEggKind
        }
        if !hasPopulatedValue(for: .dairy) {
            dairyKind = newTemplate.defaultDairyKind
        }
        if !hasPopulatedValue(for: .preferment) {
            prefermentType = newTemplate.defaultPrefermentType
            levainHydrationText = Self.formatEditableNumber(newTemplate.defaultPrefermentType.defaultHydration, maxDecimals: 0)
        }

        // Adapt per-style equipment defaults cleanly when current vessel/setup is empty or came from the old style's defaults
        let kitchen = Self.loadKitchenDefaultsProfile() ?? KitchenDefaultsProfile()
        let oldSavedEquip = kitchen.savedEquipment(for: oldTemplate.id)
        let newEquip = kitchen.effectiveEquipment(for: newStyle)
        var updatedContext = bakingContext
        let curVessel = updatedContext.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines)
        if curVessel.isEmpty || curVessel == oldTemplate.defaultEquipment.proofingVessel || curVessel == oldSavedEquip?.proofingVessel {
            updatedContext.proofingVessel = newEquip.proofingVessel
        }
        let curSetup = updatedContext.bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines)
        if curSetup.isEmpty || curSetup == oldTemplate.defaultEquipment.bakingSetup || curSetup == oldSavedEquip?.bakingSetup {
            updatedContext.bakingSetup = newEquip.bakingSetup
        }
        bakingContext = updatedContext

        // Adapt geometry spec if nil or using an unsupported mode for the new style
        if let curGeom = geometrySpec {
            if !newTemplate.supportedGeometryModes.contains(curGeom.mode) {
                geometrySpec = newEquip.defaultGeometrySpec ?? newTemplate.defaultGeometrySpec
            }
        } else {
            geometrySpec = newEquip.defaultGeometrySpec ?? newTemplate.defaultGeometrySpec
        }

        let hasAnyContent = !flourGramsText.isEmpty || !waterGramsText.isEmpty || !waterPercentText.isEmpty || !targetDoughWeightText.isEmpty || !bakerNotes.isEmpty
        styleSwitchBannerStyle = (showStarterBanner && hasAnyContent) ? newStyle : nil
    }

    /// Starts a fresh formula from the Quick Bread-Style Template Picker (either blank style or a curated starter preset).
    public func startNewFormula(withStyle style: BreadStyleID, starterPreset: BreadStyleStarterPreset? = nil) {
        isQuickTemplatePickerPresented = false
        styleSwitchBannerStyle = nil
        lastStyleSwitchSnapshot = nil
        lastStyleSwitchUndoLabel = nil

        if let starterPreset {
            activeRecipeID = nil
            applyStarterPreset(starterPreset, preserveUndo: false)
            return
        }

        let template = BreadStyleRegistry.template(for: style)
        activeRecipeID = nil
        workingFormulaSessionID = UUID().uuidString
        breadStyle = style
        recipeName = "Untitled \(template.displayName)"
        bakerNotes = ""
        visibleExtraSlots = []
        inputBasis = .totalFormula
        yeastType = .instantDry
        prefermentType = template.defaultPrefermentType
        flourGramsText = ""
        waterGramsText = ""
        waterPercentText = ""
        yeastGramsText = ""
        yeastPercentText = ""
        levainGramsText = ""
        levainPercentText = ""
        levainHydrationText = Self.formatEditableNumber(template.defaultPrefermentType.defaultHydration, maxDecimals: 0)
        prefermentYeastPercentText = ""
        saltGramsText = ""
        saltPercentText = ""
        targetDoughWeightText = ""
        fatGramsText = ""
        fatPercentText = ""
        fatKind = template.defaultFatKind
        sweetenerGramsText = ""
        sweetenerPercentText = ""
        sweetenerKind = template.defaultSweetenerKind
        eggGramsText = ""
        eggPercentText = ""
        eggKind = template.defaultEggKind
        dairyGramsText = ""
        dairyPercentText = ""
        dairyKind = template.defaultDairyKind
        scaldOrSoaker = nil
        inclusions = []
        finishingItems = []

        let kitchen = Self.loadKitchenDefaultsProfile() ?? KitchenDefaultsProfile()
        let equip = kitchen.effectiveEquipment(for: style)
        geometrySpec = equip.defaultGeometrySpec ?? template.defaultGeometrySpec
        loafCountText = "\(geometrySpec?.unitCount ?? template.defaultGeometrySpec.unitCount)"

        var fresh = BakingContext()
        kitchen.apply(to: &fresh, for: style, fallbackToTemplateDefaults: true)
        bakingContext = fresh
    }

    /// Loads a built-in sub-style starter preset into the workspace (with Undo support when replacing existing content).
    public func applyStarterPreset(_ preset: BreadStyleStarterPreset, preserveUndo: Bool = true) {
        if preserveUndo {
            lastStyleSwitchSnapshot = takeSnapshot()
            lastStyleSwitchUndoLabel = "Loaded \"\(preset.name)\""
        }
        styleSwitchBannerStyle = nil
        isQuickTemplatePickerPresented = false
        activeRecipeID = nil
        workingFormulaSessionID = UUID().uuidString
        breadStyle = preset.style
        recipeName = preset.name
        bakerNotes = preset.notes
        loafCountText = preset.loafCount.map(String.init) ?? ""
        applyInputValues(preset.input)

        let kitchen = Self.loadKitchenDefaultsProfile() ?? KitchenDefaultsProfile()
        var updatedContext = BakingContext()
        kitchen.apply(to: &updatedContext, for: preset.style, fallbackToTemplateDefaults: true)
        updatedContext.applyRecipeMetadataDefaults(from: preset.metadataDefaults)
        if !preset.metadataDefaults.proofingVessel.isEmpty {
            updatedContext.proofingVessel = preset.metadataDefaults.proofingVessel
        }
        if !preset.metadataDefaults.bakingSetup.isEmpty {
            updatedContext.bakingSetup = preset.metadataDefaults.bakingSetup
        }
        updatedContext.flourBlend = resolvedFlourComponents(updatedContext.flourBlend)
        bakingContext = updatedContext
    }

    public func undoLastStyleAction() {
        guard let snap = lastStyleSwitchSnapshot else { return }
        restore(from: snap)
        lastStyleSwitchSnapshot = nil
        lastStyleSwitchUndoLabel = nil
        styleSwitchBannerStyle = nil
    }

    public func insertActiveStylePhaseSkeleton() {
        let formatted = BakingProcessStep.formatAsPlainText(activeTemplate.phaseSkeleton)
        if bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            bakerNotes = formatted
        } else {
            bakerNotes = "\(bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines))\n\n\(formatted)"
        }
    }

    /// Applies the active `BatchGeometrySpec` calculation directly to `targetDoughWeightText` and `loafCountText`
    /// so backwards scaling computes exact flour & ingredient weights for the selected pan/tin/pizza balls.
    public func applyGeometrySpecToTargetDoughWeight() {
        guard let spec = geometrySpec,
              let recommendedTotal = BatchGeometryCalculator.recommendedTotalDoughWeight(for: spec),
              recommendedTotal > 0 else {
            return
        }
        inputBasis = .totalFormula
        flourGramsText = ""
        targetDoughWeightText = Self.formatEditableNumber(recommendedTotal, maxDecimals: 0)
        loafCountText = "\(spec.unitCount)"
    }

    // MARK: - Two-Layer Kitchen Defaults Persistence

    public var hasSavedKitchenProfile: Bool {
        Self.loadKitchenDefaultsProfile() != nil
    }

    public func saveCurrentAsKitchenDefaults() {
        var profile = Self.loadKitchenDefaultsProfile() ?? KitchenDefaultsProfile()
        profile = profile.updating(from: bakingContext, geometry: geometrySpec, for: breadStyle)
        Self.persistKitchenDefaultsProfile(profile)
        kitchenProfileSavedLabel = "Saved \(activeTemplate.shortName) & Kitchen °C"
        kitchenProfileSavedConfirmation = true
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            self?.kitchenProfileSavedConfirmation = false
        }
    }

    public func loadKitchenDefaults() {
        if let profile = Self.loadKitchenDefaultsProfile() {
            var updated = bakingContext
            profile.apply(to: &updated, for: breadStyle, fallbackToTemplateDefaults: true)
            bakingContext = updated
            if let savedGeom = profile.savedEquipment(for: breadStyle)?.defaultGeometrySpec {
                geometrySpec = savedGeom
            }
        }
    }

    /// Loads the two-layer `KitchenDefaultsProfile`, automatically migrating legacy `KitchenEnvironmentProfile` if present.
    public static func loadKitchenDefaultsProfile() -> KitchenDefaultsProfile? {
        if let data = UserDefaults.standard.data(forKey: kitchenDefaultsV2Key),
           let decoded = try? JSONDecoder().decode(KitchenDefaultsProfile.self, from: data) {
            return decoded
        }
        if let legacyData = UserDefaults.standard.data(forKey: legacyKitchenProfileKey),
           let legacy = try? JSONDecoder().decode(KitchenEnvironmentProfile.self, from: legacyData) {
            let migrated = KitchenDefaultsProfile(migrating: legacy, defaultStyle: .sourdoughBread)
            persistKitchenDefaultsProfile(migrated)
            return migrated
        }
        return nil
    }

    public static func persistKitchenDefaultsProfile(_ profile: KitchenDefaultsProfile) {
        if let data = try? JSONEncoder().encode(profile) {
            UserDefaults.standard.set(data, forKey: kitchenDefaultsV2Key)
        }
        // Keep legacy flat key synced for smooth downgrade compatibility
        let legacy = profile.legacyProjection(for: .sourdoughBread)
        if let legacyData = try? JSONEncoder().encode(legacy) {
            UserDefaults.standard.set(legacyData, forKey: legacyKitchenProfileKey)
        }
    }

    public static func loadSavedKitchenProfile() -> KitchenEnvironmentProfile? {
        if let v2 = loadKitchenDefaultsProfile() {
            return v2.legacyProjection(for: .sourdoughBread)
        }
        guard let data = UserDefaults.standard.data(forKey: legacyKitchenProfileKey) else { return nil }
        return try? JSONDecoder().decode(KitchenEnvironmentProfile.self, from: data)
    }

    private func persistLastContext() {
        var toSave = bakingContext
        toSave.specificQuestions = ""
        if let data = try? JSONEncoder().encode(toSave) {
            UserDefaults.standard.set(data, forKey: Self.lastContextKey)
        }
    }

    // MARK: - Numeric Parsing & Solver Input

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
            levainGrams: prefermentType == .straightDough ? nil : Self.parseNumber(levainGramsText),
            levainPercent: prefermentType == .straightDough ? nil : Self.parseNumber(levainPercentText),
            levainHydration: Self.parseNumber(levainHydrationText) ?? prefermentType.defaultHydration,
            saltGrams: Self.parseNumber(saltGramsText),
            saltPercent: Self.parseNumber(saltPercentText),
            targetDoughWeight: Self.parseNumber(targetDoughWeightText),
            breadStyle: breadStyle,
            prefermentType: prefermentType,
            prefermentYeastPercent: Self.parseNumber(prefermentYeastPercentText),
            fatGrams: Self.parseNumber(fatGramsText),
            fatPercent: Self.parseNumber(fatPercentText),
            fatKind: fatKind,
            sweetenerGrams: Self.parseNumber(sweetenerGramsText),
            sweetenerPercent: Self.parseNumber(sweetenerPercentText),
            sweetenerKind: sweetenerKind,
            eggGrams: Self.parseNumber(eggGramsText),
            eggPercent: Self.parseNumber(eggPercentText),
            eggKind: eggKind,
            dairyGrams: Self.parseNumber(dairyGramsText),
            dairyPercent: Self.parseNumber(dairyPercentText),
            dairyKind: dairyKind,
            scaldOrSoaker: scaldOrSoaker,
            inclusions: inclusions,
            finishingItems: finishingItems,
            geometrySpec: geometrySpec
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

    private func applyInputValues(_ input: RecipeInput) {
        breadStyle = input.breadStyle
        inputBasis = input.inputBasis
        yeastType = input.yeastType
        prefermentType = input.prefermentType
        flourGramsText = input.flourGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        waterGramsText = input.waterGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        waterPercentText = input.waterPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        yeastGramsText = input.yeastGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        yeastPercentText = input.yeastPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        levainGramsText = input.levainGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        levainPercentText = input.levainPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        levainHydrationText = Self.formatEditableNumber(input.levainHydration, maxDecimals: 2)
        prefermentYeastPercentText = input.prefermentYeastPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        saltGramsText = input.saltGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        saltPercentText = input.saltPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        targetDoughWeightText = input.targetDoughWeight.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        fatGramsText = input.fatGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        fatPercentText = input.fatPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        fatKind = input.fatKind
        sweetenerGramsText = input.sweetenerGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        sweetenerPercentText = input.sweetenerPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        sweetenerKind = input.sweetenerKind
        eggGramsText = input.eggGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        eggPercentText = input.eggPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        eggKind = input.eggKind
        dairyGramsText = input.dairyGrams.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        dairyPercentText = input.dairyPercent.map { Self.formatEditableNumber($0, maxDecimals: 2) } ?? ""
        dairyKind = input.dairyKind
        scaldOrSoaker = input.scaldOrSoaker
        inclusions = input.inclusions
        finishingItems = input.finishingItems
        geometrySpec = input.geometrySpec ?? BreadStyleRegistry.template(for: input.breadStyle).defaultGeometrySpec
        visibleExtraSlots = []
    }

    public func applyPreset(_ preset: RecipePreset) {
        isQuickTemplatePickerPresented = false
        styleSwitchBannerStyle = nil
        activeRecipeID = preset.id
        recipeName = preset.name
        bakerNotes = preset.notes
        loafCountText = preset.loafCount.map(String.init) ?? ""
        applyInputValues(preset.input)

        // Restore recipe-specific metadata while applying the baker's shared room/fridge temps
        // and this recipe style's saved equipment defaults!
        var updatedContext = bakingContext
        if let kitchen = Self.loadKitchenDefaultsProfile() {
            kitchen.apply(to: &updatedContext, for: preset.input.breadStyle, fallbackToTemplateDefaults: true)
        } else {
            let equip = BreadStyleRegistry.template(for: preset.input.breadStyle).defaultEquipment
            if updatedContext.proofingVessel.isEmpty { updatedContext.proofingVessel = equip.proofingVessel }
            if updatedContext.bakingSetup.isEmpty { updatedContext.bakingSetup = equip.bakingSetup }
        }
        updatedContext.replaceRecipeMetadata(from: preset.metadataDefaults)
        updatedContext.flourBlend = resolvedFlourComponents(updatedContext.flourBlend)
        bakingContext = updatedContext
    }

    // MARK: - Saved Recipes Management

    public var activeSavedRecipe: RecipePreset? {
        guard let activeRecipeID else { return nil }
        return savedRecipes.first { $0.id == activeRecipeID }
    }

    public var hasUnsavedChangesForActiveSavedRecipe: Bool {
        guard let active = activeSavedRecipe else { return false }
        let trimmedName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedName != active.name
            || bakerNotes != active.notes
            || loafCount != active.loafCount
            || currentInput != active.input
            || bakingContext.recipeMetadataOnly != active.metadataDefaults.recipeMetadataOnly
    }

    public var generatedSubtitleForCurrentRecipe: String {
        RecipePreset.generateSubtitle(for: currentInput, solved: solved)
    }

    public func existingSavedRecipe(named name: String, excludingID: String? = nil) -> RecipePreset? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return savedRecipes.first {
            $0.id != excludingID && $0.name.caseInsensitiveCompare(trimmed) == .orderedSame
        }
    }

    public func triggerSaveRecipe() {
        if activeSavedRecipe != nil {
            updateActiveSavedRecipe()
        } else {
            presentSaveAsNewSheet()
        }
    }

    public func presentSaveAsNewSheet() {
        let trimmed = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed.hasPrefix("Untitled ") {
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

        let previousScopeKey = auditTrajectoryScopeKey

        do {
            savedRecipes = try recipeStore.upsert(saved)
            recipeName = saved.name
            activeRecipeID = saved.id
            if overwriteID == nil && !AuditTrajectoryStore.isPersistedScope(previousScopeKey) {
                trajectoryStore.migrateSession(
                    from: previousScopeKey,
                    toSavedRecipeID: saved.id,
                    recipeName: saved.name
                )
            }
            recipeStoreError = nil
            showSavedConfirmation(overwriteID != nil ? "Updated" : "Saved")
            return true
        } catch {
            recipeStoreError = "Couldn't save recipe: \(error.localizedDescription)"
            return false
        }
    }

    @discardableResult
    public func updateActiveSavedRecipe() -> Bool {
        guard let active = activeSavedRecipe else { return false }
        let trimmedName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? active.name : trimmedName

        let previousAutoSubtitle = RecipePreset.generateSubtitle(for: active.input)
        let subtitleToUse: String? = (active.subtitle.isEmpty || active.subtitle == previousAutoSubtitle)
            ? nil
            : active.subtitle

        return saveCurrentRecipe(name: finalName, customSubtitle: subtitleToUse, overwriteID: active.id)
    }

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

    @discardableResult
    public func deleteSavedRecipe(id: String) -> Bool {
        do {
            savedRecipes = try recipeStore.delete(id: id)
            trajectoryStore.deleteSavedRecipeHistory(recipeID: id)
            if activeRecipeID == id {
                activeRecipeID = nil
                workingFormulaSessionID = UUID().uuidString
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

    public func clearAll(presentTemplatePicker: Bool = false) {
        activeRecipeID = nil
        workingFormulaSessionID = UUID().uuidString
        styleSwitchBannerStyle = nil
        visibleExtraSlots = []
        recipeName = "Untitled \(activeTemplate.displayName)"
        bakerNotes = ""
        loafCountText = ""
        flourGramsText = ""
        waterGramsText = ""
        waterPercentText = ""
        yeastGramsText = ""
        yeastPercentText = ""
        levainGramsText = ""
        levainPercentText = ""
        levainHydrationText = Self.formatEditableNumber(activeTemplate.defaultPrefermentType.defaultHydration, maxDecimals: 0)
        prefermentType = activeTemplate.defaultPrefermentType
        prefermentYeastPercentText = ""
        saltGramsText = ""
        saltPercentText = ""
        targetDoughWeightText = ""
        fatGramsText = ""
        fatPercentText = ""
        fatKind = activeTemplate.defaultFatKind
        sweetenerGramsText = ""
        sweetenerPercentText = ""
        sweetenerKind = activeTemplate.defaultSweetenerKind
        eggGramsText = ""
        eggPercentText = ""
        eggKind = activeTemplate.defaultEggKind
        dairyGramsText = ""
        dairyPercentText = ""
        dairyKind = activeTemplate.defaultDairyKind
        scaldOrSoaker = nil
        inclusions = []
        finishingItems = []
        geometrySpec = activeTemplate.defaultGeometrySpec

        var fresh = BakingContext()
        if let kitchen = Self.loadKitchenDefaultsProfile() {
            kitchen.apply(to: &fresh, for: breadStyle, fallbackToTemplateDefaults: true)
        } else {
            KitchenEnvironmentProfile(from: bakingContext).apply(to: &fresh)
        }
        bakingContext = fresh

        if presentTemplatePicker {
            isQuickTemplatePickerPresented = true
        }
    }

    public func scaleToTotalFlour(_ grams: Double) {
        inputBasis = .totalFormula
        targetDoughWeightText = ""
        flourGramsText = Self.formatEditableNumber(grams)
    }

    // MARK: - Snapshot & Undo

    public struct FormulaSnapshot: Equatable, Sendable {
        public let workingFormulaSessionID: String
        public let breadStyle: BreadStyleID
        public let inputBasis: InputBasis
        public let yeastType: YeastType
        public let prefermentType: PrefermentType
        public let loafCountText: String
        public let flourGramsText: String
        public let waterGramsText: String
        public let waterPercentText: String
        public let yeastGramsText: String
        public let yeastPercentText: String
        public let levainGramsText: String
        public let levainPercentText: String
        public let levainHydrationText: String
        public let prefermentYeastPercentText: String
        public let saltGramsText: String
        public let saltPercentText: String
        public let targetDoughWeightText: String
        public let fatGramsText: String
        public let fatPercentText: String
        public let fatKind: FatKind
        public let sweetenerGramsText: String
        public let sweetenerPercentText: String
        public let sweetenerKind: SweetenerKind
        public let eggGramsText: String
        public let eggPercentText: String
        public let eggKind: EggKind
        public let dairyGramsText: String
        public let dairyPercentText: String
        public let dairyKind: DairyKind
        public let scaldOrSoaker: ScaldOrSoakerInput?
        public let inclusions: [DoughInclusionItem]
        public let finishingItems: [FinishingSpecItem]
        public let geometrySpec: BatchGeometrySpec?
        public let bakerNotes: String
        public let bakingContext: BakingContext
    }

    public func takeSnapshot() -> FormulaSnapshot {
        FormulaSnapshot(
            workingFormulaSessionID: workingFormulaSessionID,
            breadStyle: breadStyle,
            inputBasis: inputBasis,
            yeastType: yeastType,
            prefermentType: prefermentType,
            loafCountText: loafCountText,
            flourGramsText: flourGramsText,
            waterGramsText: waterGramsText,
            waterPercentText: waterPercentText,
            yeastGramsText: yeastGramsText,
            yeastPercentText: yeastPercentText,
            levainGramsText: levainGramsText,
            levainPercentText: levainPercentText,
            levainHydrationText: levainHydrationText,
            prefermentYeastPercentText: prefermentYeastPercentText,
            saltGramsText: saltGramsText,
            saltPercentText: saltPercentText,
            targetDoughWeightText: targetDoughWeightText,
            fatGramsText: fatGramsText,
            fatPercentText: fatPercentText,
            fatKind: fatKind,
            sweetenerGramsText: sweetenerGramsText,
            sweetenerPercentText: sweetenerPercentText,
            sweetenerKind: sweetenerKind,
            eggGramsText: eggGramsText,
            eggPercentText: eggPercentText,
            eggKind: eggKind,
            dairyGramsText: dairyGramsText,
            dairyPercentText: dairyPercentText,
            dairyKind: dairyKind,
            scaldOrSoaker: scaldOrSoaker,
            inclusions: inclusions,
            finishingItems: finishingItems,
            geometrySpec: geometrySpec,
            bakerNotes: bakerNotes,
            bakingContext: bakingContext
        )
    }

    public func restore(from snapshot: FormulaSnapshot) {
        workingFormulaSessionID = snapshot.workingFormulaSessionID
        breadStyle = snapshot.breadStyle
        inputBasis = snapshot.inputBasis
        yeastType = snapshot.yeastType
        prefermentType = snapshot.prefermentType
        loafCountText = snapshot.loafCountText
        flourGramsText = snapshot.flourGramsText
        waterGramsText = snapshot.waterGramsText
        waterPercentText = snapshot.waterPercentText
        yeastGramsText = snapshot.yeastGramsText
        yeastPercentText = snapshot.yeastPercentText
        levainGramsText = snapshot.levainGramsText
        levainPercentText = snapshot.levainPercentText
        levainHydrationText = snapshot.levainHydrationText
        prefermentYeastPercentText = snapshot.prefermentYeastPercentText
        saltGramsText = snapshot.saltGramsText
        saltPercentText = snapshot.saltPercentText
        targetDoughWeightText = snapshot.targetDoughWeightText
        fatGramsText = snapshot.fatGramsText
        fatPercentText = snapshot.fatPercentText
        fatKind = snapshot.fatKind
        sweetenerGramsText = snapshot.sweetenerGramsText
        sweetenerPercentText = snapshot.sweetenerPercentText
        sweetenerKind = snapshot.sweetenerKind
        eggGramsText = snapshot.eggGramsText
        eggPercentText = snapshot.eggPercentText
        eggKind = snapshot.eggKind
        dairyGramsText = snapshot.dairyGramsText
        dairyPercentText = snapshot.dairyPercentText
        dairyKind = snapshot.dairyKind
        scaldOrSoaker = snapshot.scaldOrSoaker
        inclusions = snapshot.inclusions
        finishingItems = snapshot.finishingItems
        geometrySpec = snapshot.geometrySpec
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
        if let style = patch.breadStyle {
            selectBreadStyle(style, showStarterBanner: false)
        }
        if let name = patch.name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
            recipeName = name
        }
        if let basis = patch.inputBasis {
            inputBasis = basis
        }
        if let prefType = patch.prefermentType {
            prefermentType = prefType
            if prefType == .straightDough {
                levainGramsText = ""
                levainPercentText = ""
                prefermentYeastPercentText = ""
            }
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
            if lp > 0.0001 && prefermentType == .straightDough {
                prefermentType = activeTemplate.supportedPrefermentTypes.first(where: { $0 != .straightDough }) ?? .sourdoughLevain
            }
        }
        if let lg = patch.levainGrams {
            levainGramsText = lg > 0.0001 ? Self.formatEditableNumber(lg, maxDecimals: 1) : ""
            if lg > 0.0001 && patch.levainPercent == nil { levainPercentText = "" }
            if lg > 0.0001 && prefermentType == .straightDough {
                prefermentType = activeTemplate.supportedPrefermentTypes.first(where: { $0 != .straightDough }) ?? .sourdoughLevain
            }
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
        if let fk = patch.fatKind { fatKind = fk }
        if let fp = patch.fatPercent {
            fatPercentText = fp > 0.0001 ? Self.formatEditableNumber(fp, maxDecimals: 1) : ""
            if patch.fatGrams == nil { fatGramsText = "" }
        }
        if let fg = patch.fatGrams {
            fatGramsText = fg > 0.0001 ? Self.formatEditableNumber(fg, maxDecimals: 1) : ""
            if fg > 0.0001 && patch.fatPercent == nil { fatPercentText = "" }
        }
        if let sk = patch.sweetenerKind { sweetenerKind = sk }
        if let swp = patch.sweetenerPercent {
            sweetenerPercentText = swp > 0.0001 ? Self.formatEditableNumber(swp, maxDecimals: 1) : ""
            if patch.sweetenerGrams == nil { sweetenerGramsText = "" }
        }
        if let swg = patch.sweetenerGrams {
            sweetenerGramsText = swg > 0.0001 ? Self.formatEditableNumber(swg, maxDecimals: 1) : ""
            if swg > 0.0001 && patch.sweetenerPercent == nil { sweetenerPercentText = "" }
        }
        if let ek = patch.eggKind { eggKind = ek }
        if let ep = patch.eggPercent {
            eggPercentText = ep > 0.0001 ? Self.formatEditableNumber(ep, maxDecimals: 1) : ""
            if patch.eggGrams == nil { eggGramsText = "" }
        }
        if let eg = patch.eggGrams {
            eggGramsText = eg > 0.0001 ? Self.formatEditableNumber(eg, maxDecimals: 1) : ""
            if eg > 0.0001 && patch.eggPercent == nil { eggPercentText = "" }
        }
        if let dk = patch.dairyKind { dairyKind = dk }
        if let dp = patch.dairyPercent {
            dairyPercentText = dp > 0.0001 ? Self.formatEditableNumber(dp, maxDecimals: 1) : ""
            if patch.dairyGrams == nil { dairyGramsText = "" }
        }
        if let dg = patch.dairyGrams {
            dairyGramsText = dg > 0.0001 ? Self.formatEditableNumber(dg, maxDecimals: 1) : ""
            if dg > 0.0001 && patch.dairyPercent == nil { dairyPercentText = "" }
        }
        if let scald = patch.scaldOrSoaker {
            scaldOrSoaker = scald
        }
        if let incl = patch.inclusions {
            inclusions = incl
        }
        if let fin = patch.finishingItems {
            finishingItems = fin
        }
        if let geom = patch.geometrySpec {
            geometrySpec = geom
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
        isQuickTemplatePickerPresented = false
    }

    func updateKitchenProfileFromAgent(
        ambientTempC: String?,
        coldRetardTempC: String?,
        proofingVessel: String?,
        bakingSetup: String?,
        forStyle targetStyle: BreadStyleID? = nil
    ) -> KitchenEnvironmentProfile {
        let style = targetStyle ?? breadStyle
        var profile = Self.loadKitchenDefaultsProfile() ?? KitchenDefaultsProfile()
        if let v = ambientTempC { profile.ambientTempC = BakingContext.formatTemperatureDisplay(v) }
        if let v = coldRetardTempC { profile.coldRetardTempC = BakingContext.formatTemperatureDisplay(v) }
        var equip = profile.styleEquipment[style] ?? StyleEquipmentDefaults()
        if let v = proofingVessel { equip.proofingVessel = v }
        if let v = bakingSetup { equip.bakingSetup = v }
        profile.styleEquipment[style] = equip
        Self.persistKitchenDefaultsProfile(profile)

        var updated = bakingContext
        if let v = ambientTempC { updated.ambientTempC = BakingContext.formatTemperatureDisplay(v) }
        if let v = coldRetardTempC { updated.coldRetardTempC = BakingContext.formatTemperatureDisplay(v) }
        if style == breadStyle {
            if let v = proofingVessel { updated.proofingVessel = v }
            if let v = bakingSetup { updated.bakingSetup = v }
        }
        bakingContext = updated
        return profile.legacyProjection(for: style)
    }

    func restoreKitchenProfileSnapshot(_ previousProfile: KitchenDefaultsProfile?, context: BakingContext) {
        if let previousProfile {
            Self.persistKitchenDefaultsProfile(previousProfile)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.kitchenDefaultsV2Key)
            UserDefaults.standard.removeObject(forKey: Self.legacyKitchenProfileKey)
        }
        bakingContext = context
    }

    func restoreActiveRecipeIdentity(name: String, activeID: String?, snapshot: FormulaSnapshot) {
        recipeName = name
        activeRecipeID = activeID
        restore(from: snapshot)
    }

    // MARK: - AI Patches & Proposals

    public func applyFormulaPatch(_ patch: FormulaPatch) {
        guard patch.hasChanges else { return }

        let currentSolved = solved
        if flourGramsText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
            targetDoughWeightText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let tf = currentSolved.totalFlour?.value {
            inputBasis = .totalFormula
            flourGramsText = Self.formatEditableNumber(tf)
        }

        if let newPrefType = patch.prefermentType {
            prefermentType = newPrefType
            if newPrefType == .straightDough {
                levainGramsText = ""
                levainPercentText = ""
                prefermentYeastPercentText = ""
            }
        }
        if let newHydration = patch.waterPercent {
            waterGramsText = ""
            waterPercentText = Self.formatEditableNumber(newHydration, maxDecimals: 1)
        }
        if let newLevainPct = patch.levainPercent {
            levainGramsText = ""
            levainPercentText = newLevainPct <= 0.0001 ? "" : Self.formatEditableNumber(newLevainPct, maxDecimals: 1)
            if newLevainPct > 0.0001 && prefermentType == .straightDough {
                prefermentType = activeTemplate.supportedPrefermentTypes.first(where: { $0 != .straightDough }) ?? .sourdoughLevain
            }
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
        if let newFatPct = patch.fatPercent {
            fatGramsText = ""
            fatPercentText = newFatPct <= 0.0001 ? "" : Self.formatEditableNumber(newFatPct, maxDecimals: 1)
        }
        if let newSweetPct = patch.sweetenerPercent {
            sweetenerGramsText = ""
            sweetenerPercentText = newSweetPct <= 0.0001 ? "" : Self.formatEditableNumber(newSweetPct, maxDecimals: 1)
        }
        if let newEggPct = patch.eggPercent {
            eggGramsText = ""
            eggPercentText = newEggPct <= 0.0001 ? "" : Self.formatEditableNumber(newEggPct, maxDecimals: 1)
        }
        if let newDairyPct = patch.dairyPercent {
            dairyGramsText = ""
            dairyPercentText = newDairyPct <= 0.0001 ? "" : Self.formatEditableNumber(newDairyPct, maxDecimals: 1)
        }
    }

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
        if let newStyle = change.breadStyle {
            selectBreadStyle(newStyle, showStarterBanner: false)
        }
        let previousSolved = solved

        let isRescalingBatch = (change.flourGrams != nil && (change.flourGrams ?? 0) > 0) ||
            (change.targetDoughWeight != nil && (change.targetDoughWeight ?? 0) > 0)

        if isRescalingBatch && previousSolved.status == .solved {
            func promoteToPercentIfGramOnly(_ gText: inout String, _ pText: inout String, newPct: Double?, solvedPct: Double?, maxDec: Int) {
                guard newPct == nil,
                      !gText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      pText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                      let sp = solvedPct, sp > 0.0001 else { return }
                gText = ""
                pText = Self.formatEditableNumber(sp, maxDecimals: maxDec)
            }
            promoteToPercentIfGramOnly(&waterGramsText, &waterPercentText, newPct: change.waterPercent, solvedPct: previousSolved.trueHydrationPercent?.value, maxDec: 1)
            promoteToPercentIfGramOnly(&levainGramsText, &levainPercentText, newPct: change.levainPercent, solvedPct: previousSolved.levainPercent?.value, maxDec: 1)
            promoteToPercentIfGramOnly(&yeastGramsText, &yeastPercentText, newPct: change.yeastPercent, solvedPct: previousSolved.yeastPercent?.value, maxDec: 2)
            promoteToPercentIfGramOnly(&saltGramsText, &saltPercentText, newPct: change.saltPercent, solvedPct: previousSolved.saltPercent?.value, maxDec: 2)
            promoteToPercentIfGramOnly(&fatGramsText, &fatPercentText, newPct: change.fatPercent, solvedPct: previousSolved.fatPercent?.value, maxDec: 1)
            promoteToPercentIfGramOnly(&sweetenerGramsText, &sweetenerPercentText, newPct: change.sweetenerPercent, solvedPct: previousSolved.sweetenerPercent?.value, maxDec: 1)
            promoteToPercentIfGramOnly(&eggGramsText, &eggPercentText, newPct: change.eggPercent, solvedPct: previousSolved.eggPercent?.value, maxDec: 1)
            promoteToPercentIfGramOnly(&dairyGramsText, &dairyPercentText, newPct: change.dairyPercent, solvedPct: previousSolved.dairyPercent?.value, maxDec: 1)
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

        if let newFatKind = change.fatKind { fatKind = newFatKind }
        if let newSweetKind = change.sweetenerKind { sweetenerKind = newSweetKind }
        if let newEggKind = change.eggKind { eggKind = newEggKind }
        if let newDairyKind = change.dairyKind { dairyKind = newDairyKind }

        if let newYeastType = change.yeastType {
            if change.yeastPercent != nil {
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
        if formatted.contains(".") {
            var s = formatted
            while s.last == "0" { s.removeLast() }
            if s.last == "." { s.removeLast() }
            return s
        }
        return formatted
    }
}
