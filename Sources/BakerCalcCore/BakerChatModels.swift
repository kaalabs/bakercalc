import Foundation

// MARK: - Proposal Apply Scope & Diffs

/// Controls which parts of a consultant's proposal are incorporated into BakerCalc.
public enum ProposalApplyScope: String, Hashable, Sendable {
    case all
    case recipeOnly
    case processOnly
}

/// A single human-readable before → after change preview for a consultant proposal card.
public struct ChangeDiffItem: Identifiable, Equatable, Sendable {
    public enum Category: String, Sendable {
        case formula
        case metadata
        case process
    }

    public let id: String
    public let label: String
    public let before: String?
    public let after: String
    public let category: Category

    public init(id: String, label: String, before: String?, after: String, category: Category) {
        self.id = id
        self.label = label
        self.before = before
        self.after = after
        self.category = category
    }
}

// MARK: - Structured Recipe & Process Alterations

/// Concrete numeric / batch alterations to the BakerCalc formula.
public struct RecipeFormulaChange: Codable, Equatable, Sendable {
    public let breadStyle: BreadStyleID?
    public let waterPercent: Double?
    public let levainPercent: Double?
    public let levainHydration: Double?
    public let prefermentType: PrefermentType?
    public let saltPercent: Double?
    public let yeastPercent: Double?
    public let yeastType: YeastType?
    public let fatPercent: Double?
    public let fatKind: FatKind?
    public let sweetenerPercent: Double?
    public let sweetenerKind: SweetenerKind?
    public let eggPercent: Double?
    public let eggKind: EggKind?
    public let dairyPercent: Double?
    public let dairyKind: DairyKind?
    public let flourGrams: Double?
    public let targetDoughWeight: Double?
    public let loafCount: Int?

    public init(
        breadStyle: BreadStyleID? = nil,
        waterPercent: Double? = nil,
        levainPercent: Double? = nil,
        levainHydration: Double? = nil,
        prefermentType: PrefermentType? = nil,
        saltPercent: Double? = nil,
        yeastPercent: Double? = nil,
        yeastType: YeastType? = nil,
        fatPercent: Double? = nil,
        fatKind: FatKind? = nil,
        sweetenerPercent: Double? = nil,
        sweetenerKind: SweetenerKind? = nil,
        eggPercent: Double? = nil,
        eggKind: EggKind? = nil,
        dairyPercent: Double? = nil,
        dairyKind: DairyKind? = nil,
        flourGrams: Double? = nil,
        targetDoughWeight: Double? = nil,
        loafCount: Int? = nil
    ) {
        self.breadStyle = breadStyle
        self.waterPercent = waterPercent
        self.levainPercent = levainPercent
        self.levainHydration = levainHydration
        self.prefermentType = prefermentType
        self.saltPercent = saltPercent
        self.yeastPercent = yeastPercent
        self.yeastType = yeastType
        self.fatPercent = fatPercent
        self.fatKind = fatKind
        self.sweetenerPercent = sweetenerPercent
        self.sweetenerKind = sweetenerKind
        self.eggPercent = eggPercent
        self.eggKind = eggKind
        self.dairyPercent = dairyPercent
        self.dairyKind = dairyKind
        self.flourGrams = flourGrams
        self.targetDoughWeight = targetDoughWeight
        self.loafCount = loafCount
    }

    public var hasChanges: Bool {
        breadStyle != nil ||
        waterPercent != nil ||
        levainPercent != nil ||
        levainHydration != nil ||
        prefermentType != nil ||
        saltPercent != nil ||
        yeastPercent != nil ||
        yeastType != nil ||
        fatPercent != nil ||
        fatKind != nil ||
        sweetenerPercent != nil ||
        sweetenerKind != nil ||
        eggPercent != nil ||
        eggKind != nil ||
        dairyPercent != nil ||
        dairyKind != nil ||
        flourGrams != nil ||
        targetDoughWeight != nil ||
        loafCount != nil
    }

    public func toFormulaPatch(summaryLabel: String? = nil) -> FormulaPatch {
        FormulaPatch(
            summaryLabel: summaryLabel,
            waterPercent: waterPercent,
            levainPercent: levainPercent,
            levainHydration: levainHydration,
            prefermentType: prefermentType,
            saltPercent: saltPercent,
            yeastPercent: yeastPercent,
            fatPercent: fatPercent,
            sweetenerPercent: sweetenerPercent,
            eggPercent: eggPercent,
            dairyPercent: dairyPercent
        )
    }

    /// Generates before → after preview items against the baker's live recipe state.
    public func diffItems(
        currentInput: RecipeInput,
        currentSolved: SolvedRecipe,
        currentLoafCount: Int?
    ) -> [ChangeDiffItem] {
        var items: [ChangeDiffItem] = []

        if let style = breadStyle, style != currentInput.breadStyle {
            items.append(ChangeDiffItem(
                id: "formula-bread-style",
                label: "Bread Style",
                before: currentInput.breadStyle.displayName,
                after: style.displayName,
                category: .formula
            ))
        }

        if let flour = flourGrams, flour > 0 {
            let before = (currentSolved.totalFlour?.value ?? currentInput.flourGrams).map {
                WeightRoundingMode.bakeryPrecision.formatGrams($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-flour",
                label: "Total Flour",
                before: before,
                after: WeightRoundingMode.bakeryPrecision.formatGrams(flour),
                category: .formula
            ))
        }

        if let target = targetDoughWeight, target > 0 {
            let before = (currentSolved.totalDoughWeight?.value ?? currentInput.targetDoughWeight).map {
                WeightRoundingMode.wholeGrams.formatGrams($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-target-dough",
                label: "Target Dough",
                before: before,
                after: WeightRoundingMode.wholeGrams.formatGrams(target),
                category: .formula
            ))
        }

        if let water = waterPercent {
            let before = (currentSolved.trueHydrationPercent?.value ?? currentInput.waterPercent).map {
                WeightRoundingMode.formatPercent($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-water",
                label: "Hydration",
                before: before,
                after: WeightRoundingMode.formatPercent(water),
                category: .formula
            ))
        }

        if let prefType = prefermentType, prefType != currentInput.prefermentType {
            items.append(ChangeDiffItem(
                id: "formula-preferment-type",
                label: "Preferment",
                before: currentInput.prefermentType.shortName,
                after: prefType.shortName,
                category: .formula
            ))
        }

        if let levain = levainPercent {
            let before = (currentSolved.levainPercent?.value ?? currentInput.levainPercent).map {
                WeightRoundingMode.formatPercent($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-levain",
                label: (prefermentType ?? currentInput.prefermentType).shortName,
                before: before,
                after: WeightRoundingMode.formatPercent(levain),
                category: .formula
            ))
        }

        if let levainHydr = levainHydration {
            let before = WeightRoundingMode.formatPercent(currentInput.levainHydration)
            items.append(ChangeDiffItem(
                id: "formula-levain-hydr",
                label: "Pref. Hydr.",
                before: before,
                after: WeightRoundingMode.formatPercent(levainHydr),
                category: .formula
            ))
        }

        if let yeast = yeastPercent {
            let before = (currentSolved.yeastPercent?.value ?? currentInput.yeastPercent).map {
                WeightRoundingMode.formatPercent($0, isMicroIngredient: true)
            }
            items.append(ChangeDiffItem(
                id: "formula-yeast",
                label: "Yeast",
                before: before,
                after: WeightRoundingMode.formatPercent(yeast, isMicroIngredient: true),
                category: .formula
            ))
        }

        if let type = yeastType {
            items.append(ChangeDiffItem(
                id: "formula-yeast-type",
                label: "Yeast Type",
                before: currentInput.yeastType.shortName,
                after: type.shortName,
                category: .formula
            ))
        }

        if let salt = saltPercent {
            let before = (currentSolved.saltPercent?.value ?? currentInput.saltPercent).map {
                WeightRoundingMode.formatPercent($0, isMicroIngredient: true)
            }
            items.append(ChangeDiffItem(
                id: "formula-salt",
                label: "Salt",
                before: before,
                after: WeightRoundingMode.formatPercent(salt, isMicroIngredient: true),
                category: .formula
            ))
        }

        if let fat = fatPercent {
            let label = (fatKind ?? currentInput.fatKind).shortName
            let before = (currentSolved.fatPercent?.value ?? currentInput.fatPercent).map {
                WeightRoundingMode.formatPercent($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-fat",
                label: label,
                before: before,
                after: WeightRoundingMode.formatPercent(fat),
                category: .formula
            ))
        }

        if let sweet = sweetenerPercent {
            let label = (sweetenerKind ?? currentInput.sweetenerKind).shortName
            let before = (currentSolved.sweetenerPercent?.value ?? currentInput.sweetenerPercent).map {
                WeightRoundingMode.formatPercent($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-sweetener",
                label: label,
                before: before,
                after: WeightRoundingMode.formatPercent(sweet),
                category: .formula
            ))
        }

        if let eggs = eggPercent {
            let label = (eggKind ?? currentInput.eggKind).shortName
            let before = (currentSolved.eggPercent?.value ?? currentInput.eggPercent).map {
                WeightRoundingMode.formatPercent($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-eggs",
                label: label,
                before: before,
                after: WeightRoundingMode.formatPercent(eggs),
                category: .formula
            ))
        }

        if let dairy = dairyPercent {
            let label = (dairyKind ?? currentInput.dairyKind).shortName
            let before = (currentSolved.dairyPercent?.value ?? currentInput.dairyPercent).map {
                WeightRoundingMode.formatPercent($0)
            }
            items.append(ChangeDiffItem(
                id: "formula-dairy",
                label: label,
                before: before,
                after: WeightRoundingMode.formatPercent(dairy),
                category: .formula
            ))
        }

        if let loaves = loafCount, loaves > 0 {
            let unitTitle = BreadStyleRegistry.template(for: breadStyle ?? currentInput.breadStyle).unitLabelPlural.capitalized
            items.append(ChangeDiffItem(
                id: "formula-loaves",
                label: unitTitle,
                before: currentLoafCount.map(String.init),
                after: "\(loaves)",
                category: .formula
            ))
        }

        return items
    }

    enum CodingKeys: String, CodingKey {
        case breadStyle = "bread_style"
        case waterPercent = "water_percent"
        case levainPercent = "levain_percent"
        case levainHydration = "levain_hydration"
        case prefermentType = "preferment_type"
        case saltPercent = "salt_percent"
        case yeastPercent = "yeast_percent"
        case yeastType = "yeast_type"
        case fatPercent = "fat_percent"
        case fatKind = "fat_kind"
        case sweetenerPercent = "sweetener_percent"
        case sweetenerKind = "sweetener_kind"
        case eggPercent = "egg_percent"
        case eggKind = "egg_kind"
        case dairyPercent = "dairy_percent"
        case dairyKind = "dairy_kind"
        case flourGrams = "flour_grams"
        case targetDoughWeight = "target_dough_weight"
        case loafCount = "loaf_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.breadStyle = BreadStyleID.parse(try? c.decodeIfPresent(String.self, forKey: .breadStyle))
        self.waterPercent = Self.decodeFlexibleDouble(c, forKey: .waterPercent)
        self.levainPercent = Self.decodeFlexibleDouble(c, forKey: .levainPercent)
        self.levainHydration = Self.decodeFlexibleDouble(c, forKey: .levainHydration)
        self.prefermentType = PrefermentType.parse(try? c.decodeIfPresent(String.self, forKey: .prefermentType))
        self.saltPercent = Self.decodeFlexibleDouble(c, forKey: .saltPercent)
        self.yeastPercent = Self.decodeFlexibleDouble(c, forKey: .yeastPercent)
        self.fatPercent = Self.decodeFlexibleDouble(c, forKey: .fatPercent)
        self.fatKind = FatKind.parse(try? c.decodeIfPresent(String.self, forKey: .fatKind))
        self.sweetenerPercent = Self.decodeFlexibleDouble(c, forKey: .sweetenerPercent)
        self.sweetenerKind = SweetenerKind.parse(try? c.decodeIfPresent(String.self, forKey: .sweetenerKind))
        self.eggPercent = Self.decodeFlexibleDouble(c, forKey: .eggPercent)
        self.eggKind = EggKind.parse(try? c.decodeIfPresent(String.self, forKey: .eggKind))
        self.dairyPercent = Self.decodeFlexibleDouble(c, forKey: .dairyPercent)
        self.dairyKind = DairyKind.parse(try? c.decodeIfPresent(String.self, forKey: .dairyKind))
        self.flourGrams = Self.decodeFlexibleDouble(c, forKey: .flourGrams)
        self.targetDoughWeight = Self.decodeFlexibleDouble(c, forKey: .targetDoughWeight)

        if let intVal = try? c.decodeIfPresent(Int.self, forKey: .loafCount) {
            self.loafCount = intVal > 0 ? intVal : nil
        } else if let dblVal = Self.decodeFlexibleDouble(c, forKey: .loafCount) {
            let rounded = Int(dblVal.rounded())
            self.loafCount = rounded > 0 ? rounded : nil
        } else {
            self.loafCount = nil
        }

        if let rawYeast = try? c.decodeIfPresent(String.self, forKey: .yeastType) {
            self.yeastType = Self.parseYeastType(rawYeast)
        } else {
            self.yeastType = nil
        }
    }

    private static func decodeFlexibleDouble(
        _ container: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Double? {
        if let value = try? container.decodeIfPresent(Double.self, forKey: key) {
            return value
        }
        if let raw = try? container.decodeIfPresent(String.self, forKey: key) {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: "g", with: "")
                .replacingOccurrences(of: ",", with: ".")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return Double(cleaned)
        }
        return nil
    }

    static func parseYeastType(_ raw: String) -> YeastType? {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return nil }
        if lower.contains("instant") || lower == "idy" {
            return .instantDry
        }
        if lower.contains("active") || lower == "ady" {
            return .activeDry
        }
        if lower.contains("fresh") || lower.contains("compressed") || lower.contains("cake") {
            return .fresh
        }
        return YeastType(rawValue: raw)
    }
}

/// Optional tweaks to recipe-level baking metadata (water temperature, flour blend, baking setup, etc.).
public struct RecipeMetadataChange: Codable, Equatable, Sendable {
    public let flourDescription: String?
    public let waterTemperatureC: String?
    public let levainState: String?
    public let bakingSetup: String?
    public let proofingVessel: String?
    public let scheduleConstraints: String?

    public init(
        flourDescription: String? = nil,
        waterTemperatureC: String? = nil,
        levainState: String? = nil,
        bakingSetup: String? = nil,
        proofingVessel: String? = nil,
        scheduleConstraints: String? = nil
    ) {
        self.flourDescription = Self.clean(flourDescription)
        self.waterTemperatureC = Self.clean(waterTemperatureC)
        self.levainState = Self.clean(levainState)
        self.bakingSetup = Self.clean(bakingSetup)
        self.proofingVessel = Self.clean(proofingVessel)
        self.scheduleConstraints = Self.clean(scheduleConstraints)
    }

    public var hasChanges: Bool {
        flourDescription != nil ||
        waterTemperatureC != nil ||
        levainState != nil ||
        bakingSetup != nil ||
        proofingVessel != nil ||
        scheduleConstraints != nil
    }

    public func diffItems(currentContext: BakingContext) -> [ChangeDiffItem] {
        var items: [ChangeDiffItem] = []

        if let waterTemp = waterTemperatureC {
            let formattedAfter = BakingContext.formatTemperatureDisplay(waterTemp)
            let formattedBefore = BakingContext.formatTemperatureDisplay(currentContext.waterTemperatureC)
            items.append(ChangeDiffItem(
                id: "meta-water-temp",
                label: "Water Temp",
                before: formattedBefore.isEmpty ? nil : formattedBefore,
                after: formattedAfter,
                category: .metadata
            ))
        }
        if let flour = flourDescription {
            let before = currentContext.flourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(ChangeDiffItem(
                id: "meta-flour",
                label: "Flour Blend",
                before: before.isEmpty ? nil : before,
                after: flour,
                category: .metadata
            ))
        }
        if let state = levainState {
            let before = currentContext.levainState.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(ChangeDiffItem(
                id: "meta-levain-state",
                label: "Levain State",
                before: before.isEmpty ? nil : before,
                after: state,
                category: .metadata
            ))
        }
        if let setup = bakingSetup {
            let before = currentContext.bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(ChangeDiffItem(
                id: "meta-baking-setup",
                label: "Baking Setup",
                before: before.isEmpty ? nil : before,
                after: setup,
                category: .metadata
            ))
        }
        if let vessel = proofingVessel {
            let before = currentContext.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(ChangeDiffItem(
                id: "meta-vessel",
                label: "Proofing Vessel",
                before: before.isEmpty ? nil : before,
                after: vessel,
                category: .metadata
            ))
        }
        if let schedule = scheduleConstraints {
            let before = currentContext.scheduleConstraints.trimmingCharacters(in: .whitespacesAndNewlines)
            items.append(ChangeDiffItem(
                id: "meta-schedule",
                label: "Schedule",
                before: before.isEmpty ? nil : before,
                after: schedule,
                category: .metadata
            ))
        }

        return items
    }

    public func apply(to context: inout BakingContext) {
        if let flour = flourDescription { context.flourDescription = flour }
        if let waterTemp = waterTemperatureC { context.waterTemperatureC = BakingContext.formatTemperatureDisplay(waterTemp) }
        if let state = levainState { context.levainState = state }
        if let setup = bakingSetup { context.bakingSetup = setup }
        if let vessel = proofingVessel { context.proofingVessel = vessel }
        if let schedule = scheduleConstraints { context.scheduleConstraints = schedule }
    }

    enum CodingKeys: String, CodingKey {
        case flourDescription = "flour_description"
        case waterTemperatureC = "water_temperature_c"
        case levainState = "levain_state"
        case bakingSetup = "baking_setup"
        case proofingVessel = "proofing_vessel"
        case scheduleConstraints = "schedule_constraints"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.flourDescription = Self.clean(try? c.decodeIfPresent(String.self, forKey: .flourDescription))
        self.waterTemperatureC = Self.clean(try? c.decodeIfPresent(String.self, forKey: .waterTemperatureC))
        self.levainState = Self.clean(try? c.decodeIfPresent(String.self, forKey: .levainState))
        self.bakingSetup = Self.clean(try? c.decodeIfPresent(String.self, forKey: .bakingSetup))
        self.proofingVessel = Self.clean(try? c.decodeIfPresent(String.self, forKey: .proofingVessel))
        self.scheduleConstraints = Self.clean(try? c.decodeIfPresent(String.self, forKey: .scheduleConstraints))
    }

    private static func clean(_ value: String?) -> String? {
        guard let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }
}

/// How a consultant's process alteration should be incorporated into Baker's Notes.
public enum ProcessChangeMode: String, Codable, Equatable, Sendable {
    case replaceSteps = "replace_steps"
    case updatePhases = "update_phases"
    case appendNote = "append_note"

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased() ?? ""

        switch raw {
        case "replace_steps", "replace", "replace_notes", "full_process":
            self = .replaceSteps
        case "update_phases", "update_phase", "update_steps", "update_step", "patch_phases":
            self = .updatePhases
        case "append_note", "append", "add_note":
            self = .appendNote
        default:
            self = .replaceSteps
        }
    }
}

/// Concrete alteration to the baker's workflow / Baker's Notes.
public struct RecipeProcessChange: Codable, Equatable, Sendable {
    public let mode: ProcessChangeMode
    public let steps: [BakingProcessStep]?
    public let noteText: String?

    public init(
        mode: ProcessChangeMode,
        steps: [BakingProcessStep]? = nil,
        noteText: String? = nil
    ) {
        self.mode = mode
        let cleanedSteps = steps?.filter { !$0.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        self.steps = (cleanedSteps?.isEmpty == false) ? cleanedSteps : nil
        let trimmedNote = noteText?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.noteText = (trimmedNote?.isEmpty == false) ? trimmedNote : nil
    }

    public var hasChanges: Bool {
        (steps?.isEmpty == false) || (noteText?.isEmpty == false)
    }

    /// Concise badge describing how Baker's Notes will be updated.
    public var modeSummaryLabel: String {
        switch mode {
        case .replaceSteps:
            if let count = steps?.count, count > 0 {
                return "Replaces process (\(count) phase\(count == 1 ? "" : "s"))"
            }
            return "Replaces Baker's Notes"
        case .updatePhases:
            if let steps, !steps.isEmpty {
                let names = steps.map(\.phase).filter { !$0.isEmpty }
                if names.count == 1 {
                    return "Updates \(names[0]) phase"
                } else if !names.isEmpty {
                    return "Updates \(names.joined(separator: ", "))"
                }
            }
            return "Updates process phase"
        case .appendNote:
            return "Appends to Baker's Notes"
        }
    }

    /// Applies this process alteration cleanly to the existing Baker's Notes text.
    public func apply(to existingNotes: String) -> String {
        let trimmedExisting = existingNotes.trimmingCharacters(in: .whitespacesAndNewlines)

        switch mode {
        case .replaceSteps:
            if let steps, !steps.isEmpty {
                return BakingProcessStep.formatAsPlainText(steps)
            }
            if let noteText {
                if let parsed = BakingProcessStep.parse(from: noteText) {
                    return BakingProcessStep.formatAsPlainText(parsed)
                }
                return noteText
            }
            return existingNotes

        case .updatePhases:
            guard let incomingSteps = steps, !incomingSteps.isEmpty else {
                guard let noteText else { return existingNotes }
                return trimmedExisting.isEmpty ? noteText : "\(trimmedExisting)\n\n\(noteText)"
            }

            if trimmedExisting.isEmpty {
                return BakingProcessStep.formatAsPlainText(incomingSteps)
            }

            if var currentSteps = BakingProcessStep.parse(from: trimmedExisting) {
                for incoming in incomingSteps {
                    if let matchIndex = Self.findMatchingPhaseIndex(for: incoming.phase, in: currentSteps) {
                        let resolvedPhase = incoming.phase.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? currentSteps[matchIndex].phase
                            : incoming.phase
                        currentSteps[matchIndex] = BakingProcessStep(phase: resolvedPhase, instruction: incoming.instruction)
                    } else {
                        let insertIndex = Self.preferredInsertIndex(for: incoming.phase, in: currentSteps)
                        currentSteps.insert(incoming, at: insertIndex)
                    }
                }
                return BakingProcessStep.formatAsPlainText(currentSteps)
            } else {
                // Existing notes are free-form prose: append the targeted phase tweak cleanly
                let appended = incomingSteps.map { step -> String in
                    let p = step.phase.trimmingCharacters(in: .whitespacesAndNewlines)
                    let i = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
                    return p.isEmpty ? i : "\(p): \(i)"
                }.joined(separator: "\n")
                return "\(trimmedExisting)\n\n\(appended)"
            }

        case .appendNote:
            let addition: String
            if let noteText {
                addition = noteText
            } else if let steps, !steps.isEmpty {
                addition = steps.map { step -> String in
                    let p = step.phase.trimmingCharacters(in: .whitespacesAndNewlines)
                    let i = step.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
                    return p.isEmpty ? i : "\(p): \(i)"
                }.joined(separator: "\n")
            } else {
                return existingNotes
            }

            if trimmedExisting.isEmpty {
                return addition
            }
            if trimmedExisting.contains(addition) {
                return trimmedExisting
            }
            return "\(trimmedExisting)\n\n\(addition)"
        }
    }

    private static func findMatchingPhaseIndex(for targetPhase: String, in steps: [BakingProcessStep]) -> Int? {
        let normalizedTarget = normalizePhaseName(targetPhase)
        guard !normalizedTarget.isEmpty else { return nil }

        // 1. Exact normalized match
        if let exact = steps.firstIndex(where: { normalizePhaseName($0.phase) == normalizedTarget }) {
            return exact
        }
        // 2. Canonical stage family match (e.g. "Bake" matches "Score & Bake")
        if let targetRank = canonicalPhaseRank(normalizedTarget),
           let family = steps.firstIndex(where: { canonicalPhaseRank(normalizePhaseName($0.phase)) == targetRank }) {
            return family
        }
        // 3. Substring containment match
        return steps.firstIndex(where: {
            let candidate = normalizePhaseName($0.phase)
            return !candidate.isEmpty && (candidate.contains(normalizedTarget) || normalizedTarget.contains(candidate))
        })
    }

    private static func preferredInsertIndex(for phase: String, in steps: [BakingProcessStep]) -> Int {
        guard let targetRank = canonicalPhaseRank(normalizePhaseName(phase)) else {
            return steps.count
        }
        for (idx, existing) in steps.enumerated() {
            if let existingRank = canonicalPhaseRank(normalizePhaseName(existing.phase)), existingRank > targetRank {
                return idx
            }
        }
        return steps.count
    }

    private static func normalizePhaseName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "&", with: "and")
    }

    private static func canonicalPhaseRank(_ normalized: String) -> Int? {
        if normalized.contains("levain") || normalized.contains("preferment") || normalized.contains("starter") || normalized.contains("poolish") || normalized.contains("biga") || normalized.contains("sauerteig") { return 0 }
        if normalized.contains("tangzhong") || normalized.contains("yudane") || normalized.contains("scald") || normalized.contains("soaker") || normalized.contains("quell") || normalized.contains("brüh") || normalized.contains("autolyse") || normalized.contains("fermentolyse") { return 1 }
        if normalized.contains("mix") || normalized.contains("bassinage") || normalized.contains("knead") || normalized.contains("butter") || normalized.contains("oil incorporation") { return 2 }
        if normalized.contains("bulk") || normalized.contains("fold") { return 3 }
        if normalized.contains("divide") || normalized.contains("preshape") || normalized.contains("bench") || normalized.contains("staglio") || normalized.contains("ball") || normalized.contains("pan transfer") { return 4 }
        if normalized.contains("shape") || normalized.contains("retard") || normalized.contains("maturation") || normalized.contains("proof") || normalized.contains("cold") || normalized.contains("temper") || normalized.contains("dimple") || normalized.contains("couche") || normalized.contains("roll") { return 5 }
        if normalized.contains("boil") || normalized.contains("lye") || normalized.contains("lauge") || normalized.contains("bath") || normalized.contains("glaze") || normalized.contains("stretch, top") { return 6 }
        if normalized.contains("bake") || normalized.contains("score") || normalized.contains("oven") || normalized.contains("skillet") { return 7 }
        if normalized.contains("cure") || normalized.contains("cool") || normalized.contains("towel") || normalized.contains("unmold") { return 8 }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case mode
        case steps
        case noteText = "note_text"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedMode = (try? c.decodeIfPresent(ProcessChangeMode.self, forKey: .mode)) ?? .replaceSteps
        let decodedSteps = try? c.decodeIfPresent([BakingProcessStep].self, forKey: .steps)
        let decodedNote = try? c.decodeIfPresent(String.self, forKey: .noteText)
        self.init(mode: decodedMode, steps: decodedSteps, noteText: decodedNote)
    }
}

/// A single actionable alteration/tweak suggested by the AI Baker Consultant that can be incorporated directly.
public struct BakerConsultantProposal: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let title: String
    public let rationale: String
    public let formula: RecipeFormulaChange?
    public let metadata: RecipeMetadataChange?
    public let process: RecipeProcessChange?

    public init(
        id: String = UUID().uuidString,
        title: String,
        rationale: String,
        formula: RecipeFormulaChange? = nil,
        metadata: RecipeMetadataChange? = nil,
        process: RecipeProcessChange? = nil
    ) {
        self.id = id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? UUID().uuidString : id
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.rationale = rationale.trimmingCharacters(in: .whitespacesAndNewlines)
        self.formula = (formula?.hasChanges == true) ? formula : nil
        self.metadata = (metadata?.hasChanges == true) ? metadata : nil
        self.process = (process?.hasChanges == true) ? process : nil
    }

    public var hasFormulaChanges: Bool { formula?.hasChanges ?? false }
    public var hasMetadataChanges: Bool { metadata?.hasChanges ?? false }
    public var hasRecipeChanges: Bool { hasFormulaChanges || hasMetadataChanges }
    public var hasProcessChanges: Bool { process?.hasChanges ?? false }
    public var hasAnyChanges: Bool { hasRecipeChanges || hasProcessChanges }

    public var kindLabel: String {
        switch (hasRecipeChanges, hasProcessChanges) {
        case (true, true): return "Recipe & Process"
        case (true, false): return hasFormulaChanges ? "Recipe Formula" : "Recipe Metadata"
        case (false, true): return "Baker's Process"
        case (false, false): return "Suggestion"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id
        case title
        case rationale
        case formula
        case metadata
        case process
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawId = (try? c.decodeIfPresent(String.self, forKey: .id)) ?? UUID().uuidString
        let rawTitle = (try? c.decodeIfPresent(String.self, forKey: .title)) ?? "Suggested Adjustment"
        let rawRationale = (try? c.decodeIfPresent(String.self, forKey: .rationale)) ?? ""
        let rawFormula = try? c.decodeIfPresent(RecipeFormulaChange.self, forKey: .formula)
        let rawMetadata = try? c.decodeIfPresent(RecipeMetadataChange.self, forKey: .metadata)
        let rawProcess = try? c.decodeIfPresent(RecipeProcessChange.self, forKey: .process)

        self.init(
            id: rawId,
            title: rawTitle,
            rationale: rawRationale,
            formula: rawFormula,
            metadata: rawMetadata,
            process: rawProcess
        )
    }

    /// Strict JSON Schema for Stage 2 schema-enforced proposal extraction via the Interactions API.
    public static var envelopeJsonSchema: [String: Any] {
        prunedEnvelopeJsonSchema(includeFormula: true, includeMetadata: true, includeProcess: true)
    }

    /// Dynamically pruned JSON Schema containing ONLY the change branches flagged by Stage 2a
    /// (`changesFormula`, `changesMetadata`, `changesProcess`) to cut Stage 2b schema & null-key tokens.
    public static func prunedEnvelopeJsonSchema(
        includeFormula: Bool,
        includeMetadata: Bool,
        includeProcess: Bool
    ) -> [String: Any] {
        let useFormula = includeFormula || (!includeMetadata && !includeProcess)
        let useMetadata = includeMetadata || (!includeFormula && !includeProcess)
        let useProcess = includeProcess || (!includeFormula && !includeMetadata)

        var itemProps: [String: Any] = [
            "title": [
                "type": "string",
                "description": "Short concrete tweak title (3-8 words)."
            ],
            "rationale": [
                "type": "string",
                "description": "One crisp sentence explaining what this change achieves."
            ]
        ]
        var itemRequired: [String] = ["title", "rationale"]

        if useFormula {
            itemProps["formula"] = [
                "type": ["object", "null"],
                "description": "Numeric formula edits (include ONLY changed keys, or null).",
                "properties": [
                    "bread_style": ["type": ["string", "null"], "enum": BreadStyleID.allCases.map(\.rawValue) + [NSNull()] as [Any]],
                    "water_percent": ["type": ["number", "null"]],
                    "preferment_type": ["type": ["string", "null"], "enum": PrefermentType.allCases.map(\.rawValue) + [NSNull()] as [Any]],
                    "levain_percent": ["type": ["number", "null"]],
                    "levain_hydration": ["type": ["number", "null"]],
                    "salt_percent": ["type": ["number", "null"]],
                    "yeast_percent": ["type": ["number", "null"]],
                    "yeast_type": ["type": ["string", "null"], "enum": ["instant_dry", "active_dry", "fresh", NSNull()]],
                    "fat_percent": ["type": ["number", "null"]],
                    "fat_kind": ["type": ["string", "null"], "enum": FatKind.allCases.map(\.rawValue) + [NSNull()] as [Any]],
                    "sweetener_percent": ["type": ["number", "null"]],
                    "sweetener_kind": ["type": ["string", "null"], "enum": SweetenerKind.allCases.map(\.rawValue) + [NSNull()] as [Any]],
                    "egg_percent": ["type": ["number", "null"]],
                    "egg_kind": ["type": ["string", "null"], "enum": EggKind.allCases.map(\.rawValue) + [NSNull()] as [Any]],
                    "dairy_percent": ["type": ["number", "null"]],
                    "dairy_kind": ["type": ["string", "null"], "enum": DairyKind.allCases.map(\.rawValue) + [NSNull()] as [Any]],
                    "flour_grams": ["type": ["number", "null"]],
                    "target_dough_weight": ["type": ["number", "null"]],
                    "loaf_count": ["type": ["integer", "null"]]
                ]
            ]
            itemRequired.append("formula")
        }

        if useMetadata {
            itemProps["metadata"] = [
                "type": ["object", "null"],
                "description": "Recipe metadata edits (include ONLY changed keys, or null).",
                "properties": [
                    "flour_description": ["type": ["string", "null"]],
                    "water_temperature_c": ["type": ["string", "null"]],
                    "levain_state": ["type": ["string", "null"]],
                    "baking_setup": ["type": ["string", "null"]],
                    "proofing_vessel": ["type": ["string", "null"]],
                    "schedule_constraints": ["type": ["string", "null"]]
                ]
            ]
            itemRequired.append("metadata")
        }

        if useProcess {
            itemProps["process"] = [
                "type": ["object", "null"],
                "description": "Baker's Notes / phase edits, or null.",
                "properties": [
                    "mode": [
                        "type": "string",
                        "enum": ["update_phases", "replace_steps", "append_note"]
                    ],
                    "steps": [
                        "type": ["array", "null"],
                        "items": [
                            "type": "object",
                            "properties": [
                                "phase": ["type": "string"],
                                "instruction": ["type": "string"]
                            ],
                            "required": ["phase", "instruction"]
                        ]
                    ],
                    "note_text": ["type": ["string", "null"]]
                ],
                "required": ["mode"]
            ]
            itemRequired.append("process")
        }

        return [
            "type": "object",
            "properties": [
                "proposals": [
                    "type": "array",
                    "description": "Up to 3 actionable proposals explicitly recommended by the consultant, or [].",
                    "items": [
                        "type": "object",
                        "properties": itemProps,
                        "required": itemRequired
                    ]
                ]
            ],
            "required": ["proposals"]
        ]
    }

    /// Pruned JSON Schema for Stage 2 of AI Bake Coaching: extracts both actionable `proposals` (when flagged by
    /// Decision 2) AND 2–3 concise `suggested_replies` from the baker's perspective to keep coaching interactive.
    public static func prunedCoachingEnvelopeJsonSchema(
        includeProposals: Bool,
        includeFormula: Bool,
        includeMetadata: Bool,
        includeProcess: Bool
    ) -> [String: Any] {
        var rootProps: [String: Any] = [
            "suggested_replies": [
                "type": "array",
                "description": "2 to 3 short clickable replies (4-11 words each) from the baker's perspective responding to the coach's question or choosing among trade-offs.",
                "items": ["type": "string"]
            ]
        ]
        var rootRequired: [String] = ["suggested_replies"]

        if includeProposals {
            let base = prunedEnvelopeJsonSchema(
                includeFormula: includeFormula,
                includeMetadata: includeMetadata,
                includeProcess: includeProcess
            )
            if let props = base["properties"] as? [String: Any],
               let proposalsSchema = props["proposals"] {
                rootProps["proposals"] = proposalsSchema
                rootRequired.append("proposals")
            }
        }

        return [
            "type": "object",
            "properties": rootProps,
            "required": rootRequired
        ]
    }
}

// MARK: - Streaming & Final Proposal Block Parser

/// Extracts optional structured `bakercalc-suggestions` JSON proposals from consultant chat output
/// while keeping the streamed Markdown conversation crisp and free of raw JSON noise.
public enum BakerChatResponseParser {

    public static let canonicalFenceTag = "bakercalc-suggestions"

    private static let recognizedFencePrefixes: [String] = [
        "```bakercalc-suggestions",
        "```bakercalc_suggestions",
        "```bakercalc-proposals",
        "```bakercalc_proposals",
        "```bakercalc-changes"
    ]

    public struct StreamingDisplayState: Equatable, Sendable {
        public let visibleText: String
        public let isReceivingProposals: Bool

        public init(visibleText: String, isReceivingProposals: Bool) {
            self.visibleText = visibleText
            self.isReceivingProposals = isReceivingProposals
        }
    }

    public struct ParsedResponse: Equatable, Sendable {
        public let displayText: String
        public let proposals: [BakerConsultantProposal]

        public init(displayText: String, proposals: [BakerConsultantProposal]) {
            self.displayText = displayText
            self.proposals = proposals
        }
    }

    /// Computes clean display text while streaming so raw JSON proposal fences never flash in the chat bubble.
    public static func streamingDisplayState(for rawText: String) -> StreamingDisplayState {
        if let fenceRange = findOpeningFenceRange(in: rawText) {
            let prefix = String(rawText[..<fenceRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return StreamingDisplayState(visibleText: prefix, isReceivingProposals: true)
        }

        // Guard against a partial opening fence at the tail (e.g. "```" or "```bakercalc-s") while streaming
        if let partialStart = findTrailingPartialFenceStart(in: rawText) {
            let prefix = String(rawText[..<partialStart])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return StreamingDisplayState(visibleText: prefix, isReceivingProposals: false)
        }

        return StreamingDisplayState(visibleText: rawText, isReceivingProposals: false)
    }

    /// Parses the completed model output into clean conversational Markdown and decoded actionable proposals.
    public static func parseFinalResponse(_ rawText: String) -> ParsedResponse {
        guard let fenceRange = findOpeningFenceRange(in: rawText) else {
            return ParsedResponse(
                displayText: rawText.trimmingCharacters(in: .whitespacesAndNewlines),
                proposals: []
            )
        }

        let beforeFence = String(rawText[..<fenceRange.lowerBound])
        let afterOpeningTag = rawText[fenceRange.upperBound...]

        // Advance past the remainder of the opening fence line
        let jsonStartIndex: String.Index
        if let newlineIndex = afterOpeningTag.firstIndex(of: "\n") {
            jsonStartIndex = afterOpeningTag.index(after: newlineIndex)
        } else {
            jsonStartIndex = afterOpeningTag.endIndex
        }

        let remainder = rawText[jsonStartIndex...]
        let jsonPayload: String
        let afterBlock: String

        if let closingRange = remainder.range(of: "```") {
            jsonPayload = String(remainder[..<closingRange.lowerBound])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            afterBlock = String(remainder[closingRange.upperBound...])
        } else {
            jsonPayload = String(remainder).trimmingCharacters(in: .whitespacesAndNewlines)
            afterBlock = ""
        }

        let combinedDisplay = [beforeFence, afterBlock]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")

        let proposals = decodeProposals(from: jsonPayload)
        return ParsedResponse(displayText: combinedDisplay, proposals: proposals)
    }

    private struct ProposalEnvelope: Codable {
        let proposals: [BakerConsultantProposal]?
        let suggestedReplies: [String]?

        enum CodingKeys: String, CodingKey {
            case proposals
            case suggestedReplies = "suggested_replies"
        }
    }

    public struct CoachingExtractionOutput: Equatable, Sendable {
        public let proposals: [BakerConsultantProposal]
        public let suggestedReplies: [String]

        public init(proposals: [BakerConsultantProposal] = [], suggestedReplies: [String] = []) {
            self.proposals = proposals
            self.suggestedReplies = suggestedReplies
        }
    }

    public static func decodeProposals(from jsonString: String) -> [BakerConsultantProposal] {
        guard !jsonString.isEmpty, let data = jsonString.data(using: .utf8) else {
            return []
        }

        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(ProposalEnvelope.self, from: data),
           let proposals = envelope.proposals {
            return proposals.filter(\.hasAnyChanges)
        }
        if let array = try? decoder.decode([BakerConsultantProposal].self, from: data) {
            return array.filter(\.hasAnyChanges)
        }
        if let single = try? decoder.decode(BakerConsultantProposal.self, from: data), single.hasAnyChanges {
            return [single]
        }
        return []
    }

    public static func decodeCoachingExtraction(from jsonString: String) -> CoachingExtractionOutput {
        guard !jsonString.isEmpty, let data = jsonString.data(using: .utf8) else {
            return CoachingExtractionOutput()
        }
        let decoder = JSONDecoder()
        if let envelope = try? decoder.decode(ProposalEnvelope.self, from: data) {
            let proposals = (envelope.proposals ?? []).filter(\.hasAnyChanges)
            var seen = Set<String>()
            let replies = (envelope.suggestedReplies ?? []).compactMap { raw -> String? in
                let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty, trimmed.count <= 90, seen.insert(trimmed.lowercased()).inserted else {
                    return nil
                }
                return trimmed
            }
            return CoachingExtractionOutput(
                proposals: proposals,
                suggestedReplies: Array(replies.prefix(3))
            )
        }
        return CoachingExtractionOutput(proposals: decodeProposals(from: jsonString), suggestedReplies: [])
    }

    private static func findOpeningFenceRange(in text: String) -> Range<String.Index>? {
        let lowered = text.lowercased()
        var earliest: Range<String.Index>?

        for tag in recognizedFencePrefixes {
            if let range = lowered.range(of: tag) {
                if earliest == nil || range.lowerBound < earliest!.lowerBound {
                    earliest = range
                }
            }
        }
        return earliest
    }

    private static func findTrailingPartialFenceStart(in text: String) -> String.Index? {
        guard let lastBacktick = text.lastIndex(of: "`") else { return nil }
        // Walk back to the start of the contiguous backtick run
        var start = lastBacktick
        while start > text.startIndex {
            let prev = text.index(before: start)
            if text[prev] == "`" {
                start = prev
            } else {
                break
            }
        }
        let tail = String(text[start...]).lowercased()
        guard !tail.contains("\n"), tail.count < 30 else { return nil }

        // Only hide if the tail is a strict prefix of one of our recognized fences (and at least "```")
        if tail == "`" || tail == "``" {
            return nil
        }
        if recognizedFencePrefixes.contains(where: { $0.hasPrefix(tail) }) {
            return start
        }
        return nil
    }
}

// MARK: - Chat Interaction Result & Transcript Entry

/// Lightweight turn entry used for stateless fallback context reconstruction.
public struct BakerChatHistoryTurn: Equatable, Sendable {
    public let isUser: Bool
    public let text: String

    public init(isUser: Bool, text: String) {
        self.isUser = isUser
        self.text = text
    }
}

/// Completed result returned by `GeminiInteractionsClient.sendConsultantChat` or `sendBakeCoachingTurnWithBestFit`.
public struct BakerChatResult: Equatable, Sendable {
    public let interactionId: String
    public let status: String
    public let rawText: String
    public let displayText: String
    public let proposals: [BakerConsultantProposal]
    public let suggestedReplies: [String]
    public let thoughtSummary: String?
    public let usage: AuditUsageStats?
    public let modelUsed: GeminiAuditModel?
    public let modelTrace: WorkflowModelTrace
    public let searchQueries: [String]
    public let citations: [WebCitation]

    public var isCompleted: Bool {
        status == "completed" && !interactionId.isEmpty
    }

    public init(
        interactionId: String,
        status: String = "completed",
        rawText: String,
        displayText: String,
        proposals: [BakerConsultantProposal],
        suggestedReplies: [String] = [],
        thoughtSummary: String?,
        usage: AuditUsageStats?,
        modelUsed: GeminiAuditModel? = nil,
        modelTrace: WorkflowModelTrace = WorkflowModelTrace(),
        searchQueries: [String] = [],
        citations: [WebCitation] = []
    ) {
        self.interactionId = interactionId
        self.status = status
        self.rawText = rawText
        self.displayText = displayText
        self.proposals = proposals
        self.suggestedReplies = suggestedReplies
        self.thoughtSummary = thoughtSummary
        self.usage = usage
        self.modelUsed = modelUsed
        self.modelTrace = modelTrace
        self.searchQueries = searchQueries
        self.citations = citations
    }
}
