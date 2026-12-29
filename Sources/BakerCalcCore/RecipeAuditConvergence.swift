import Foundation

// MARK: - Tunable Parameter Taxonomy & Exogenous Constraint Domains

/// Canonical tunable formula and process parameters tracked across consecutive AI Recipe Checks
/// to prevent cyclic `A -> B -> A` oscillation and directional bounce-back.
public enum AuditParameterKey: String, CaseIterable, Codable, Hashable, Sendable {
    // Formula parameters
    case waterPercent = "water_percent"
    case levainPercent = "levain_percent"
    case levainHydration = "levain_hydration"
    case prefermentType = "preferment_type"
    case saltPercent = "salt_percent"
    case yeastPercent = "yeast_percent"
    case fatPercent = "fat_percent"
    case sweetenerPercent = "sweetener_percent"
    case eggPercent = "egg_percent"
    case dairyPercent = "dairy_percent"

    // Process parameters (extracted from Baker's Notes / revised baking steps / recommendation prose)
    case autolyseMinutes = "autolyse_minutes"
    case mixWaterOrFDTC = "mix_water_or_fdt_c"
    case bulkDurationMinutes = "bulk_duration_minutes"
    case bulkRisePercent = "bulk_rise_percent"
    case foldCount = "fold_count"
    case coldRetardMinutes = "cold_retard_minutes"
    case bakeCoveredTempC = "bake_covered_temp_c"
    case bakeUncoveredTempC = "bake_uncovered_temp_c"

    public var displayLabel: String {
        switch self {
        case .waterPercent: return "Hydration %"
        case .levainPercent: return "Preferment %"
        case .levainHydration: return "Preferment Hydration %"
        case .prefermentType: return "Preferment Type"
        case .saltPercent: return "Salt %"
        case .yeastPercent: return "Yeast % (IDY eq.)"
        case .fatPercent: return "Fat / Oil %"
        case .sweetenerPercent: return "Sweetener %"
        case .eggPercent: return "Egg %"
        case .dairyPercent: return "Dairy %"
        case .autolyseMinutes: return "Autolyse Duration"
        case .mixWaterOrFDTC: return "Water / FDT °C"
        case .bulkDurationMinutes: return "Bulk Duration"
        case .bulkRisePercent: return "Bulk Rise %"
        case .foldCount: return "Fold Count"
        case .coldRetardMinutes: return "Cold Retard Duration"
        case .bakeCoveredTempC: return "Initial Bake °C"
        case .bakeUncoveredTempC: return "Finish Bake °C"
        }
    }

    public var unitSuffix: String {
        switch self {
        case .waterPercent, .levainPercent, .levainHydration, .saltPercent, .yeastPercent,
             .fatPercent, .sweetenerPercent, .eggPercent, .dairyPercent, .bulkRisePercent:
            return "%"
        case .autolyseMinutes, .bulkDurationMinutes, .coldRetardMinutes:
            return " min"
        case .mixWaterOrFDTC, .bakeCoveredTempC, .bakeUncoveredTempC:
            return "°C"
        case .foldCount, .prefermentType:
            return ""
        }
    }

    public var isFormulaKey: Bool {
        switch self {
        case .waterPercent, .levainPercent, .levainHydration, .prefermentType,
             .saltPercent, .yeastPercent, .fatPercent, .sweetenerPercent, .eggPercent, .dairyPercent:
            return true
        case .autolyseMinutes, .mixWaterOrFDTC, .bulkDurationMinutes, .bulkRisePercent,
             .foldCount, .coldRetardMinutes, .bakeCoveredTempC, .bakeUncoveredTempC:
            return false
        }
    }
}

/// High-level baking physics domain shifted when the baker changes an exogenous kitchen/flour/goal input.
public enum ExogenousConstraintDomain: String, Codable, Hashable, Sendable {
    case breadStyle = "bread_style"
    case flourRheology = "flour_rheology"
    case fermentationKinetics = "fermentation_kinetics"
    case bakingMechanicsAndGoals = "baking_mechanics_and_goals"
    case specificQuestion = "specific_question"

    /// Returns the tunable parameters that may legitimately reverse direction when this exogenous domain shifts.
    public var unlockedParameters: Set<AuditParameterKey> {
        switch self {
        case .breadStyle:
            return Set(AuditParameterKey.allCases)
        case .flourRheology:
            return [
                .waterPercent, .levainHydration, .autolyseMinutes,
                .foldCount, .bulkRisePercent, .coldRetardMinutes
            ]
        case .fermentationKinetics:
            return [
                .levainPercent, .levainHydration, .prefermentType, .yeastPercent,
                .autolyseMinutes, .mixWaterOrFDTC, .bulkDurationMinutes,
                .bulkRisePercent, .coldRetardMinutes
            ]
        case .bakingMechanicsAndGoals:
            return [
                .waterPercent, .levainHydration, .fatPercent, .sweetenerPercent,
                .eggPercent, .dairyPercent, .saltPercent, .bulkRisePercent,
                .coldRetardMinutes, .bakeCoveredTempC, .bakeUncoveredTempC
            ]
        case .specificQuestion:
            return []
        }
    }
}

/// One detected shift in the baker's exogenous constraints or goals between two audits.
public struct ExogenousConstraintShift: Codable, Equatable, Sendable {
    public let label: String
    public let previousValue: String
    public let currentValue: String
    public let domain: ExogenousConstraintDomain

    public init(label: String, previousValue: String, currentValue: String, domain: ExogenousConstraintDomain) {
        self.label = label
        self.previousValue = previousValue
        self.currentValue = currentValue
        self.domain = domain
    }

    public var summaryText: String {
        let prev = previousValue.isEmpty ? "unspecified" : previousValue
        let curr = currentValue.isEmpty ? "unspecified" : currentValue
        return "\(label): \(prev) → \(curr)"
    }
}

// MARK: - Exogenous Context Snapshot

/// Captures the baker's fixed boundary conditions (bread style, flour specs, ambient/fridge °C,
/// equipment, sensory goals, schedule constraints, and explicit questions) for an audit run.
/// When this anchor is unchanged between runs, optimization recommendations must converge monotonically
/// rather than reversing prior adjustments.
public struct AuditExogenousContext: Codable, Equatable, Sendable {
    public let breadStyle: BreadStyleID
    public let flourSignature: String
    public let ambientTempC: Double?
    public let ambientRaw: String
    public let coldRetardTempC: Double?
    public let coldRetardRaw: String
    public let proofingVessel: String
    public let bakingSetup: String
    public let targetCrumb: String
    public let targetCrust: String
    public let flavorProfile: String
    public let scheduleConstraints: String
    public let specificQuestions: String

    public init(input: RecipeInput, context: BakingContext) {
        self.breadStyle = input.breadStyle
        self.flourSignature = Self.makeFlourSignature(context: context)
        self.ambientRaw = Self.cleanText(context.ambientTempC)
        self.ambientTempC = AuditProcessExtractor.extractFirstCelsius(from: context.ambientTempC)
        self.coldRetardRaw = Self.cleanText(context.coldRetardTempC)
        self.coldRetardTempC = AuditProcessExtractor.extractFirstCelsius(from: context.coldRetardTempC)
        self.proofingVessel = Self.cleanText(context.proofingVessel)
        self.bakingSetup = Self.cleanText(context.bakingSetup)
        self.targetCrumb = Self.cleanText(context.targetCrumb)
        self.targetCrust = Self.cleanText(context.targetCrust)
        self.flavorProfile = Self.cleanText(context.flavorProfile)
        self.scheduleConstraints = Self.cleanText(context.scheduleConstraints)
        self.specificQuestions = Self.cleanText(context.specificQuestions)
    }

    private static func cleanText(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizeCompare(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    }

    private static func makeFlourSignature(context: BakingContext) -> String {
        let blendPart = context.flourBlend
            .sorted { $0.flourID < $1.flourID }
            .map { "\($0.flourID):\(Int(($0.percentage * 10).rounded()))" }
            .joined(separator: ",")
        let descPart = normalizeCompare(context.flourDescription)
        if !blendPart.isEmpty && !descPart.isEmpty {
            return "\(blendPart)|\(descPart)"
        }
        return !blendPart.isEmpty ? blendPart : descPart
    }

    /// Computes meaningful shifts in exogenous boundary conditions relative to `prior`.
    public func shifts(from prior: AuditExogenousContext) -> [ExogenousConstraintShift] {
        var list: [ExogenousConstraintShift] = []

        if breadStyle != prior.breadStyle {
            list.append(ExogenousConstraintShift(
                label: "Bread Style",
                previousValue: prior.breadStyle.displayName,
                currentValue: breadStyle.displayName,
                domain: .breadStyle
            ))
        }

        if flourSignature != prior.flourSignature {
            list.append(ExogenousConstraintShift(
                label: "Flour Blend / Specs",
                previousValue: prior.flourSignature.isEmpty ? "unspecified" : "prior blend",
                currentValue: flourSignature.isEmpty ? "unspecified" : "updated blend",
                domain: .flourRheology
            ))
        }

        if !Self.temperaturesMatch(prior.ambientTempC, prior.ambientRaw, ambientTempC, ambientRaw, tolerance: 0.9) {
            list.append(ExogenousConstraintShift(
                label: "Ambient Room Temp",
                previousValue: BakingContext.formatTemperatureDisplay(prior.ambientRaw),
                currentValue: BakingContext.formatTemperatureDisplay(ambientRaw),
                domain: .fermentationKinetics
            ))
        }

        if !Self.temperaturesMatch(prior.coldRetardTempC, prior.coldRetardRaw, coldRetardTempC, coldRetardRaw, tolerance: 0.9) {
            list.append(ExogenousConstraintShift(
                label: "Cold Retard Temp",
                previousValue: BakingContext.formatTemperatureDisplay(prior.coldRetardRaw),
                currentValue: BakingContext.formatTemperatureDisplay(coldRetardRaw),
                domain: .fermentationKinetics
            ))
        }

        if Self.normalizeCompare(scheduleConstraints) != Self.normalizeCompare(prior.scheduleConstraints) {
            list.append(ExogenousConstraintShift(
                label: "Schedule Constraints",
                previousValue: prior.scheduleConstraints,
                currentValue: scheduleConstraints,
                domain: .fermentationKinetics
            ))
        }

        if Self.normalizeCompare(proofingVessel) != Self.normalizeCompare(prior.proofingVessel) {
            list.append(ExogenousConstraintShift(
                label: "Proofing Vessel",
                previousValue: prior.proofingVessel,
                currentValue: proofingVessel,
                domain: .bakingMechanicsAndGoals
            ))
        }

        if Self.normalizeCompare(bakingSetup) != Self.normalizeCompare(prior.bakingSetup) {
            list.append(ExogenousConstraintShift(
                label: "Baking Setup",
                previousValue: prior.bakingSetup,
                currentValue: bakingSetup,
                domain: .bakingMechanicsAndGoals
            ))
        }

        if Self.normalizeCompare(targetCrumb) != Self.normalizeCompare(prior.targetCrumb) {
            list.append(ExogenousConstraintShift(
                label: "Target Crumb",
                previousValue: prior.targetCrumb,
                currentValue: targetCrumb,
                domain: .bakingMechanicsAndGoals
            ))
        }

        if Self.normalizeCompare(targetCrust) != Self.normalizeCompare(prior.targetCrust) {
            list.append(ExogenousConstraintShift(
                label: "Target Crust",
                previousValue: prior.targetCrust,
                currentValue: targetCrust,
                domain: .bakingMechanicsAndGoals
            ))
        }

        if Self.normalizeCompare(flavorProfile) != Self.normalizeCompare(prior.flavorProfile) {
            list.append(ExogenousConstraintShift(
                label: "Flavor Profile",
                previousValue: prior.flavorProfile,
                currentValue: flavorProfile,
                domain: .bakingMechanicsAndGoals
            ))
        }

        if !specificQuestions.isEmpty && Self.normalizeCompare(specificQuestions) != Self.normalizeCompare(prior.specificQuestions) {
            list.append(ExogenousConstraintShift(
                label: "Specific Question",
                previousValue: prior.specificQuestions,
                currentValue: specificQuestions,
                domain: .specificQuestion
            ))
        }

        return list
    }

    public func unlockedParameters(from prior: AuditExogenousContext) -> Set<AuditParameterKey> {
        var unlocked: Set<AuditParameterKey> = []
        for shift in shifts(from: prior) {
            unlocked.formUnion(shift.domain.unlockedParameters)
            if shift.domain == .specificQuestion {
                unlocked.formUnion(AuditProcessExtractor.mentionedParameters(in: specificQuestions))
            }
        }
        return unlocked
    }

    private static func temperaturesMatch(
        _ t1: Double?,
        _ raw1: String,
        _ t2: Double?,
        _ raw2: String,
        tolerance: Double
    ) -> Bool {
        if let a = t1, let b = t2 {
            return abs(a - b) <= tolerance
        }
        return normalizeCompare(raw1) == normalizeCompare(raw2)
    }
}

// MARK: - Tunable Formula & Process Coordinate Vector

/// Normalized numeric coordinate representation of a recipe's tunable formula percentages
/// and key baking process phase parameters.
public struct AuditDecisionVector: Codable, Equatable, Sendable {
    public var waterPercent: Double?
    public var effectiveLiquidHydrationPercent: Double?
    public var prefermentType: PrefermentType
    public var levainPercent: Double
    public var levainHydration: Double
    public var pffPercent: Double
    public var yeastIDYEquivalentPercent: Double
    public var rawYeastPercent: Double
    public var saltPercent: Double
    public var fatPercent: Double
    public var sweetenerPercent: Double
    public var eggPercent: Double
    public var dairyPercent: Double
    public var scaldDryPercent: Double

    // Process coordinates
    public var autolyseMinutes: Double?
    public var mixWaterOrFDTC: Double?
    public var bulkDurationMinutes: Double?
    public var bulkRisePercent: Double?
    public var foldCount: Int?
    public var coldRetardMinutes: Double?
    public var bakeCoveredTempC: Double?
    public var bakeUncoveredTempC: Double?

    public init(
        input: RecipeInput,
        solved: SolvedRecipe,
        bakerNotes: String = "",
        stepsOverride: [BakingProcessStep]? = nil,
        context: BakingContext = BakingContext()
    ) {
        let wp = solved.trueHydrationPercent?.value ?? input.waterPercent
        self.waterPercent = wp
        self.effectiveLiquidHydrationPercent = solved.effectiveLiquidHydrationPercent ?? wp
        self.prefermentType = input.prefermentType
        if input.prefermentType == .straightDough {
            self.levainPercent = 0
            self.pffPercent = 0
        } else {
            self.levainPercent = solved.levainPercent?.value ?? input.levainPercent ?? 0
            self.pffPercent = solved.levainBreakdown?.prefermentedFlourPercent ?? 0
        }
        self.levainHydration = input.levainHydration

        let rawYeast = solved.yeastPercent?.value ?? input.yeastPercent ?? 0
        self.rawYeastPercent = rawYeast
        self.yeastIDYEquivalentPercent = rawYeast > 0
            ? input.yeastType.convert(rawYeast, to: .instantDry)
            : 0

        self.saltPercent = solved.saltPercent?.value ?? input.saltPercent ?? 0
        self.fatPercent = solved.fatPercent?.value ?? input.fatPercent ?? 0
        self.sweetenerPercent = solved.sweetenerPercent?.value ?? input.sweetenerPercent ?? 0
        self.eggPercent = solved.eggPercent?.value ?? input.eggPercent ?? 0
        self.dairyPercent = solved.dairyPercent?.value ?? input.dairyPercent ?? 0
        self.scaldDryPercent = input.scaldOrSoaker?.dryPercentOfTotalFlour ?? 0

        let extracted = AuditProcessExtractor.extract(
            fromNotes: bakerNotes,
            stepsOverride: stepsOverride,
            waterTempMetadata: context.waterTemperatureC
        )
        self.autolyseMinutes = extracted.autolyseMinutes
        self.mixWaterOrFDTC = extracted.mixWaterOrFDTC
        self.bulkDurationMinutes = extracted.bulkDurationMinutes
        self.bulkRisePercent = extracted.bulkRisePercent
        self.foldCount = extracted.foldCount
        self.coldRetardMinutes = extracted.coldRetardMinutes
        self.bakeCoveredTempC = extracted.bakeCoveredTempC
        self.bakeUncoveredTempC = extracted.bakeUncoveredTempC
    }

    public func numericValue(for key: AuditParameterKey) -> Double? {
        switch key {
        case .waterPercent: return waterPercent
        case .levainPercent: return levainPercent
        case .levainHydration: return levainHydration
        case .prefermentType: return nil
        case .saltPercent: return saltPercent
        case .yeastPercent: return yeastIDYEquivalentPercent
        case .fatPercent: return fatPercent
        case .sweetenerPercent: return sweetenerPercent
        case .eggPercent: return eggPercent
        case .dairyPercent: return dairyPercent
        case .autolyseMinutes: return autolyseMinutes
        case .mixWaterOrFDTC: return mixWaterOrFDTC
        case .bulkDurationMinutes: return bulkDurationMinutes
        case .bulkRisePercent: return bulkRisePercent
        case .foldCount: return foldCount.map(Double.init)
        case .coldRetardMinutes: return coldRetardMinutes
        case .bakeCoveredTempC: return bakeCoveredTempC
        case .bakeUncoveredTempC: return bakeUncoveredTempC
        }
    }
}

// MARK: - Process Coordinate Extractor

public enum AuditProcessExtractor {
    public struct ExtractedProcessCoordinates: Equatable, Sendable {
        public var autolyseMinutes: Double?
        public var mixWaterOrFDTC: Double?
        public var bulkDurationMinutes: Double?
        public var bulkRisePercent: Double?
        public var foldCount: Int?
        public var coldRetardMinutes: Double?
        public var bakeCoveredTempC: Double?
        public var bakeUncoveredTempC: Double?
    }

    private enum PhaseBucket {
        case levainBuild
        case autolyse
        case mix
        case bulk
        case divideShape
        case coldRetard
        case bake
        case other
    }

    public static func extract(
        fromNotes notes: String,
        stepsOverride: [BakingProcessStep]? = nil,
        waterTempMetadata: String = ""
    ) -> ExtractedProcessCoordinates {
        var coords = ExtractedProcessCoordinates()
        if let metaWaterC = extractFirstCelsius(from: waterTempMetadata) {
            coords.mixWaterOrFDTC = metaWaterC
        }

        let resolvedSteps: [BakingProcessStep] = {
            if let stepsOverride, !stepsOverride.isEmpty {
                return stepsOverride
            }
            let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return [] }
            if let parsed = BakingProcessStep.parse(from: trimmed) {
                return parsed
            }
            return trimmed
                .components(separatedBy: CharacterSet(charactersIn: ".\n;"))
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .map { BakingProcessStep(phase: "", instruction: $0) }
        }()

        for step in resolvedSteps {
            let combined = "\(step.phase) \(step.instruction)"
            let lower = combined.lowercased()
            let bucket = classifyBucket(phase: step.phase, instruction: step.instruction)
            let stepDur = extractStepDurationMinutes(for: step)

            // Explicit fermentolyse / skip autolyse signal
            if lower.contains("fermentolyse") || lower.contains("no autolyse") || lower.contains("skip autolyse") || lower.contains("without autolyse") {
                if coords.autolyseMinutes == nil {
                    coords.autolyseMinutes = 0
                }
            }

            switch bucket {
            case .autolyse:
                if let stepDur, stepDur <= 240 {
                    coords.autolyseMinutes = stepDur
                }
                if coords.mixWaterOrFDTC == nil, let c = extractFirstCelsius(from: step.instruction), (10...48).contains(c) {
                    coords.mixWaterOrFDTC = c
                }

            case .mix:
                if let fdt = extractFDTOrWaterCelsius(from: step.instruction) {
                    coords.mixWaterOrFDTC = fdt
                }

            case .bulk:
                if let stepDur, stepDur >= 20 {
                    coords.bulkDurationMinutes = stepDur
                }
                if let rise = extractVolumeRisePercent(from: step.instruction) {
                    coords.bulkRisePercent = rise
                }
                if let folds = extractFoldCount(from: step.instruction) {
                    coords.foldCount = folds
                }
                if coords.mixWaterOrFDTC == nil, let fdt = extractFDTOrWaterCelsius(from: step.instruction) {
                    coords.mixWaterOrFDTC = fdt
                }

            case .coldRetard:
                if let stepDur, stepDur >= 60 {
                    coords.coldRetardMinutes = stepDur
                }

            case .bake:
                let bakeTemps = extractBakeTemperaturesCelsius(from: step.instruction)
                if let first = bakeTemps.first {
                    coords.bakeCoveredTempC = first
                }
                if bakeTemps.count >= 2 {
                    coords.bakeUncoveredTempC = bakeTemps[1]
                }

            case .levainBuild, .divideShape, .other:
                // Catch combined sentences (e.g. "Shape and cold retard 14h at 4°C")
                if coords.coldRetardMinutes == nil && (lower.contains("cold retard") || lower.contains("fridge") || lower.contains("refrigerat")) {
                    if let stepDur, stepDur >= 60 {
                        coords.coldRetardMinutes = stepDur
                    }
                }
                if coords.bulkRisePercent == nil && lower.contains("bulk"), let rise = extractVolumeRisePercent(from: step.instruction) {
                    coords.bulkRisePercent = rise
                }
            }
        }

        return coords
    }

    private static func classifyBucket(phase: String, instruction: String) -> PhaseBucket {
        let p = phase.lowercased()
        let inst = instruction.lowercased()
        let text = p.isEmpty ? inst : p

        if text.contains("levain") && (text.contains("build") || text.contains("refresh") || text.contains("preferment") || text.contains("poolish") || text.contains("biga") || text.contains("sauerteig")) {
            return .levainBuild
        }
        if text.contains("autolyse") && !text.contains("fermentolyse") {
            return .autolyse
        }
        if text.contains("bake") || text.contains("oven") || text.contains("score") {
            return .bake
        }
        if text.contains("retard") || text.contains("cold proof") || text.contains("fridge") || (p.contains("shape") && inst.contains("retard")) {
            return .coldRetard
        }
        if text.contains("bulk") || text.contains("first fermentation") || text.contains("pointage") {
            return .bulk
        }
        if text.contains("mix") || text.contains("knead") || text.contains("fermentolyse") {
            return .mix
        }
        if text.contains("divide") || text.contains("preshape") || text.contains("shape") {
            return .divideShape
        }
        // Fallback inspection on instruction when phase was generic
        if inst.contains("autolyse") && !inst.contains("fermentolyse") { return .autolyse }
        if inst.contains("cold retard") || inst.contains("retard ") { return .coldRetard }
        if inst.contains("bulk") { return .bulk }
        if inst.contains("bake ") || inst.contains("dutch oven") { return .bake }
        return .other
    }

    /// Extracts implied process parameter targets from a free-text recommendation (`title` + `actionableAlternative`).
    public static func extractImpliedTargets(fromRecommendation rec: AuditRecommendation) -> [AuditParameterKey: Double] {
        let text = "\(rec.title). \(rec.actionableAlternative)"
        let lower = text.lowercased()
        var targets: [AuditParameterKey: Double] = [:]

        // 1. Autolyse / Fermentolyse
        if lower.contains("fermentolyse") || lower.contains("skip autolyse") || lower.contains("eliminate autolyse") || lower.contains("remove autolyse") {
            targets[.autolyseMinutes] = 0
        } else if lower.contains("autolyse") {
            let step = BakingProcessStep(phase: "Autolyse", instruction: rec.actionableAlternative)
            if let dur = extractStepDurationMinutes(for: step), dur <= 240 {
                targets[.autolyseMinutes] = dur
            }
        }

        // 2. Bulk Rise % & Bulk Duration
        if lower.contains("bulk") || lower.contains("rise") || lower.contains("aliquot") {
            if let rise = extractTargetVolumeRisePercent(from: rec.actionableAlternative) ?? extractVolumeRisePercent(from: rec.actionableAlternative) {
                targets[.bulkRisePercent] = rise
            }
            if lower.contains("bulk") && !lower.contains("autolyse") && !lower.contains("retard") {
                let step = BakingProcessStep(phase: "Bulk Fermentation", instruction: rec.actionableAlternative)
                if let dur = extractStepDurationMinutes(for: step), (45...960).contains(dur) {
                    targets[.bulkDurationMinutes] = dur
                }
            }
        }

        // 3. Folds
        if lower.contains("fold") {
            if let folds = extractFoldCount(from: rec.actionableAlternative) {
                targets[.foldCount] = Double(folds)
            }
        }

        // 4. Water Temp / FDT
        if lower.contains("water temp") || lower.contains("fdt") || lower.contains("dough temp") || lower.contains("mix water") {
            if let temp = extractFDTOrWaterCelsius(from: rec.actionableAlternative) {
                targets[.mixWaterOrFDTC] = temp
            }
        }

        // 5. Cold Retard Duration
        if lower.contains("retard") || lower.contains("cold proof") || lower.contains("cold ferment") {
            let step = BakingProcessStep(phase: "Cold Retard", instruction: rec.actionableAlternative)
            if let dur = extractStepDurationMinutes(for: step), dur >= 60 {
                targets[.coldRetardMinutes] = dur
            }
        }

        // 6. Bake Temperatures
        if lower.contains("bake") || lower.contains("uncovered") || lower.contains("lid-off") || lower.contains("lid off") || lower.contains("oven") {
            let temps = extractBakeTemperaturesCelsius(from: rec.actionableAlternative)
            if lower.contains("uncovered") || lower.contains("lid-off") || lower.contains("lid off") {
                if let last = temps.last {
                    targets[.bakeUncoveredTempC] = last
                }
            } else if let first = temps.first {
                targets[.bakeCoveredTempC] = first
                if temps.count >= 2 {
                    targets[.bakeUncoveredTempC] = temps[1]
                }
            }
        }

        return targets
    }

    /// Identifies parameters explicitly queried in `specificQuestions` so user-requested explorations aren't locked.
    public static func mentionedParameters(in question: String) -> Set<AuditParameterKey> {
        let lower = question.lowercased()
        var set: Set<AuditParameterKey> = []
        if lower.contains("hydrat") || lower.contains("water") { set.insert(.waterPercent); set.insert(.mixWaterOrFDTC) }
        if lower.contains("levain") || lower.contains("starter") || lower.contains("preferment") || lower.contains("poolish") || lower.contains("biga") || lower.contains("inoculat") {
            set.insert(.levainPercent); set.insert(.levainHydration); set.insert(.prefermentType)
        }
        if lower.contains("yeast") { set.insert(.yeastPercent) }
        if lower.contains("salt") { set.insert(.saltPercent) }
        if lower.contains("oil") || lower.contains("butter") || lower.contains("fat") { set.insert(.fatPercent) }
        if lower.contains("sugar") || lower.contains("honey") || lower.contains("malt") { set.insert(.sweetenerPercent) }
        if lower.contains("egg") { set.insert(.eggPercent) }
        if lower.contains("milk") || lower.contains("yogurt") || lower.contains("dairy") { set.insert(.dairyPercent) }
        if lower.contains("autolyse") || lower.contains("fermentolyse") { set.insert(.autolyseMinutes) }
        if lower.contains("bulk") || lower.contains("rise") { set.insert(.bulkDurationMinutes); set.insert(.bulkRisePercent) }
        if lower.contains("fold") { set.insert(.foldCount) }
        if lower.contains("retard") || lower.contains("fridge") || lower.contains("cold") { set.insert(.coldRetardMinutes) }
        if lower.contains("bake") || lower.contains("crust") || lower.contains("oven") || lower.contains("lid") {
            set.insert(.bakeCoveredTempC); set.insert(.bakeUncoveredTempC)
        }
        return set
    }

    // MARK: - Regex Helpers

    private static let celsiusRegex = try! NSRegularExpression(
        pattern: #"(-?\d+(?:\.\d+)?)\s*(?:–|—|-|to)?\s*(-?\d+(?:\.\d+)?)?\s*°?\s*C\b"#,
        options: [.caseInsensitive]
    )

    private static let bareNumberRegex = try! NSRegularExpression(
        pattern: #"^(-?\d+(?:\.\d+)?)$"#,
        options: []
    )

    private static let targetArrowRiseRegex = try! NSRegularExpression(
        pattern: #"(?:to|target(?:ing)?|at)\s*(\d+(?:\.\d+)?)(?:\s*(?:–|—|-|to)\s*(\d+(?:\.\d+)?))?\s*%\s*(?:volume\s*)?(?:rise|increase|expansion)?"#,
        options: [.caseInsensitive]
    )

    private static let riseRegex = try! NSRegularExpression(
        pattern: #"(\d+(?:\.\d+)?)(?:\s*(?:–|—|-|to)\s*(\d+(?:\.\d+)?))?\s*%\s*(?:volume\s*)?(?:rise|increase|expansion)"#,
        options: [.caseInsensitive]
    )

    private static let foldRegex = try! NSRegularExpression(
        pattern: #"(\d+)(?:\s*(?:–|—|-|to)\s*(\d+))?\s*(?:gentle\s*|sets?\s+of\s*)?(?:coil\s+folds?|stretch(?:\s+and|\s*&\s*|\s*-?\s*)folds?|folds?)\b"#,
        options: [.caseInsensitive]
    )

    private static let fallbackDurationRegex = try! NSRegularExpression(
        pattern: #"\b(?:for|to|rest|hydrate|autolyse|ferment|retard|chill|proof)\s+(?:~|≈)?\s*(\d+(?:\.\d+)?)(?:\s*(?:–|—|-|to)\s*(\d+(?:\.\d+)?))?\s*(hours?|hrs?|hr|h|minutes?|mins?|min|m)\b"#,
        options: [.caseInsensitive]
    )

    /// Extracts step duration in minutes, falling back cleanly when clauses like `"for 45 min before adding levain"`
    /// get skipped by `BakingProcessTimeline`'s lead-time heuristic.
    private static func extractStepDurationMinutes(for step: BakingProcessStep) -> Double? {
        if let primary = BakingProcessTimeline.extractDuration(for: step)?.midpointMinutes {
            return primary
        }
        let text = step.instruction
        let ns = text as NSString
        guard let m = fallbackDurationRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let mid = midpointFromMatch(m, in: ns) else {
            return nil
        }
        let unitRange = m.range(at: 3)
        guard unitRange.location != NSNotFound else { return nil }
        let unit = ns.substring(with: unitRange).lowercased()
        return unit.hasPrefix("h") ? mid * 60.0 : mid
    }

    public static func extractFirstCelsius(from text: String) -> Double? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let ns = trimmed as NSString
        if let m = bareNumberRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
           let val = Double(ns.substring(with: m.range(at: 1))) {
            return val
        }
        let matches = celsiusRegex.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
        guard let first = matches.first else { return nil }
        return midpointFromMatch(first, in: ns)
    }

    private static func extractFDTOrWaterCelsius(from text: String) -> Double? {
        let ns = text as NSString
        let matches = celsiusRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var candidates: [(temp: Double, isFDT: Bool)] = []
        for m in matches {
            guard let t = midpointFromMatch(m, in: ns), (8...46).contains(t) else { continue }
            let start = max(0, m.range.location - 24)
            let end = min(ns.length, m.range.location + m.range.length + 18)
            let window = ns.substring(with: NSRange(location: start, length: end - start)).lowercased()
            if window.contains("ambient") || window.contains("room") || window.contains("kitchen") || window.contains("fridge") {
                continue
            }
            let isFDT = window.contains("fdt") || window.contains("dough temp")
            candidates.append((t, isFDT))
        }
        if let fdt = candidates.last(where: \.isFDT) { return fdt.temp }
        return candidates.last?.temp
    }

    private static func extractBakeTemperaturesCelsius(from text: String) -> [Double] {
        let ns = text as NSString
        let matches = celsiusRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        var temps: [Double] = []
        for m in matches {
            guard let t = midpointFromMatch(m, in: ns), (160...520).contains(t) else { continue }
            let start = max(0, m.range.location - 22)
            let before = ns.substring(with: NSRange(location: start, length: m.range.location - start)).lowercased()
            if before.contains("preheat") && matches.count > 1 {
                continue
            }
            if before.contains("from ") {
                continue
            }
            temps.append(t)
        }
        return temps
    }

    private static func extractTargetVolumeRisePercent(from text: String) -> Double? {
        let ns = text as NSString
        let matches = targetArrowRiseRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        for m in matches.reversed() {
            if let v = midpointFromMatch(m, in: ns), (15...220).contains(v) {
                return v
            }
        }
        return nil
    }

    private static func extractVolumeRisePercent(from text: String) -> Double? {
        let ns = text as NSString
        let matches = riseRegex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        if let last = matches.last, let v = midpointFromMatch(last, in: ns), (15...220).contains(v) {
            return v
        }
        let lower = text.lowercased()
        if lower.contains("doubled") || lower.contains("double in volume") { return 100.0 }
        return nil
    }

    private static func extractFoldCount(from text: String) -> Int? {
        let ns = text as NSString
        guard let m = foldRegex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)),
              let mid = midpointFromMatch(m, in: ns), (1...10).contains(mid) else {
            return nil
        }
        return Int(mid.rounded())
    }

    private static func midpointFromMatch(_ match: NSTextCheckingResult, in ns: NSString) -> Double? {
        let r1 = match.range(at: 1)
        guard r1.location != NSNotFound, let v1 = Double(ns.substring(with: r1)) else { return nil }
        if match.numberOfRanges > 2 {
            let r2 = match.range(at: 2)
            if r2.location != NSNotFound, r2.length > 0, let v2 = Double(ns.substring(with: r2)) {
                return (v1 + v2) / 2.0
            }
        }
        return v1
    }
}

// MARK: - Style-Aware Deadband & Cycle Tolerance Policy

/// Defines practical home-baking deadbands (indifference zones below which nudging a parameter
/// produces more noise than signal) and cycle-detection equivalence tolerances.
public enum StyleDeadbandPolicy {

    /// Minimum actionable delta required before proposing a tweak on an already-viable parameter.
    public static func deadband(
        for key: AuditParameterKey,
        currentVector: AuditDecisionVector,
        style: BreadStyleID
    ) -> Double {
        switch key {
        case .waterPercent:
            return 2.0
        case .levainPercent:
            return currentVector.levainPercent < 10.0 ? 2.0 : 3.0
        case .levainHydration:
            return 10.0
        case .prefermentType:
            return 1.0
        case .saltPercent:
            return 0.15
        case .yeastPercent:
            // Ultra-low long cold maturation pizza/poolish doughs care about 0.02% shifts; standard doughs >= 0.05%
            return currentVector.yeastIDYEquivalentPercent < 0.25 ? 0.02 : 0.05
        case .fatPercent, .sweetenerPercent, .eggPercent, .dairyPercent:
            return 1.5
        case .autolyseMinutes:
            return 15.0
        case .mixWaterOrFDTC:
            return 2.0
        case .bulkDurationMinutes:
            return 30.0
        case .bulkRisePercent:
            return 10.0
        case .foldCount:
            return 1.0
        case .coldRetardMinutes:
            return 120.0
        case .bakeCoveredTempC, .bakeUncoveredTempC:
            return 10.0
        }
    }

    /// Equivalence tolerance for detecting when a proposed patch cycles back to a previously visited state (`S_0 -> S_1 -> S_0`).
    public static func cycleTolerance(
        for key: AuditParameterKey,
        referenceVector: AuditDecisionVector
    ) -> Double {
        switch key {
        case .waterPercent: return 1.5
        case .levainPercent: return 2.0
        case .levainHydration: return 8.0
        case .prefermentType: return 0.5
        case .saltPercent: return 0.12
        case .yeastPercent: return referenceVector.yeastIDYEquivalentPercent < 0.25 ? 0.015 : 0.04
        case .fatPercent, .sweetenerPercent, .eggPercent, .dairyPercent: return 1.0
        case .autolyseMinutes: return 12.0
        case .mixWaterOrFDTC: return 1.5
        case .bulkDurationMinutes: return 25.0
        case .bulkRisePercent: return 8.0
        case .foldCount: return 0.5
        case .coldRetardMinutes: return 90.0
        case .bakeCoveredTempC, .bakeUncoveredTempC: return 8.0
        }
    }

    /// True when `value` sits comfortably inside the active `BreadStyleAdvisoryProfile` range for `key`.
    public static func isWithinSafeStyleEnvelope(
        key: AuditParameterKey,
        currentVector: AuditDecisionVector,
        style: BreadStyleID
    ) -> Bool {
        let advisory = BreadStyleRegistry.template(for: style).advisoryProfile
        switch key {
        case .waterPercent:
            let h = advisory.useEffectiveLiquidHydration
                ? (currentVector.effectiveLiquidHydrationPercent ?? currentVector.waterPercent)
                : currentVector.waterPercent
            guard let h else { return false }
            return advisory.hydrationRange.contains(h)
        case .saltPercent:
            return advisory.saltRange.contains(currentVector.saltPercent)
        case .levainPercent:
            return currentVector.pffPercent <= advisory.maxPFFPercent
        case .yeastPercent:
            if currentVector.yeastIDYEquivalentPercent <= 0.0001 { return true }
            return advisory.instantYeastRange.contains(currentVector.yeastIDYEquivalentPercent)
        case .sweetenerPercent:
            if let maxOsmotic = advisory.highSugarOsmoticThreshold {
                return currentVector.sweetenerPercent <= maxOsmotic
            }
            return true
        default:
            return true
        }
    }

    /// True when two decision vectors have equivalent formula percentages within cycle tolerance.
    public static func formulaVectorsAreEquivalent(_ a: AuditDecisionVector, _ b: AuditDecisionVector) -> Bool {
        guard a.prefermentType == b.prefermentType else { return false }
        let formulaKeys: [AuditParameterKey] = [
            .waterPercent, .levainPercent, .levainHydration, .saltPercent,
            .yeastPercent, .fatPercent, .sweetenerPercent, .eggPercent, .dairyPercent
        ]
        for key in formulaKeys {
            let va = a.numericValue(for: key) ?? 0
            let vb = b.numericValue(for: key) ?? 0
            if abs(va - vb) > cycleTolerance(for: key, referenceVector: a) {
                return false
            }
        }
        return true
    }

    /// True when every populated process coordinate in `proposed` matches `current` within deadband tolerance.
    public static func processCoordinatesWithinDeadband(
        current: AuditDecisionVector,
        proposed: AuditDecisionVector,
        style: BreadStyleID
    ) -> Bool {
        let processKeys: [AuditParameterKey] = [
            .autolyseMinutes, .mixWaterOrFDTC, .bulkDurationMinutes, .bulkRisePercent,
            .foldCount, .coldRetardMinutes, .bakeCoveredTempC, .bakeUncoveredTempC
        ]
        var comparedCount = 0
        for key in processKeys {
            switch (current.numericValue(for: key), proposed.numericValue(for: key)) {
            case (nil, nil):
                continue
            case let (c?, p?):
                comparedCount += 1
                if abs(p - c) >= deadband(for: key, currentVector: current, style: style) {
                    return false
                }
            case (nil, .some), (.some, nil):
                return false
            }
        }
        return comparedCount > 0
    }
}

// MARK: - Trajectory Checkpoints & Applied-Adjustment Provenance

/// Records a concrete signed change to a single formula or process parameter (`previousValue -> newValue`).
public struct AppliedParameterDelta: Codable, Equatable, Sendable {
    public let key: AuditParameterKey
    public let previousValue: Double
    public let newValue: Double

    public var delta: Double { newValue - previousValue }

    public init(key: AuditParameterKey, previousValue: Double, newValue: Double) {
        self.key = key
        self.previousValue = previousValue
        self.newValue = newValue
    }

    public var formattedSummary: String {
        let fmt: (Double) -> String = { v in
            key == .saltPercent || key == .yeastPercent
                ? String(format: "%.2f", v)
                : (abs(v.rounded() - v) < 0.05 ? String(format: "%.0f", v) : String(format: "%.1f", v))
        }
        let sign = delta >= 0 ? "+" : ""
        return "\(key.displayLabel) \(fmt(previousValue))\(key.unitSuffix) → \(fmt(newValue))\(key.unitSuffix) (\(sign)\(fmt(delta))\(key.unitSuffix))"
    }
}

/// Records an AI recommendation patch or revised Baker's Notes update applied by the baker.
public struct AppliedAuditAction: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let appliedAt: Date
    public let sourceRunIndex: Int
    public let recommendationID: String?
    public let summary: String
    public let formulaPatch: FormulaPatch?
    public let appliedRevisedNotes: Bool
    public let parameterDeltas: [AppliedParameterDelta]
    public let previousPrefermentType: PrefermentType?
    public let newPrefermentType: PrefermentType?

    public init(
        id: String = UUID().uuidString,
        appliedAt: Date = Date(),
        sourceRunIndex: Int,
        recommendationID: String? = nil,
        summary: String,
        formulaPatch: FormulaPatch? = nil,
        appliedRevisedNotes: Bool = false,
        parameterDeltas: [AppliedParameterDelta] = [],
        previousPrefermentType: PrefermentType? = nil,
        newPrefermentType: PrefermentType? = nil
    ) {
        self.id = id
        self.appliedAt = appliedAt
        self.sourceRunIndex = sourceRunIndex
        self.recommendationID = recommendationID
        self.summary = summary
        self.formulaPatch = formulaPatch
        self.appliedRevisedNotes = appliedRevisedNotes
        self.parameterDeltas = parameterDeltas
        self.previousPrefermentType = previousPrefermentType
        self.newPrefermentType = newPrefermentType
    }

    /// Computes exact parameter deltas between pre-apply and post-apply `AuditDecisionVector`s.
    public static func computeDeltas(
        from before: AuditDecisionVector,
        to after: AuditDecisionVector
    ) -> [AppliedParameterDelta] {
        var list: [AppliedParameterDelta] = []
        for key in AuditParameterKey.allCases where key != .prefermentType {
            guard let v1 = before.numericValue(for: key),
                  let v2 = after.numericValue(for: key),
                  abs(v2 - v1) > 1e-4 else {
                continue
            }
            list.append(AppliedParameterDelta(key: key, previousValue: v1, newValue: v2))
        }
        return list
    }
}

/// One completed AI Recipe Check checkpoint in a recipe's iterative optimization history.
public struct AuditCheckpoint: Codable, Equatable, Identifiable, Sendable {
    public let id: String
    public let runIndex: Int
    public let auditedAt: Date
    public let modelUsed: GeminiAuditModel
    public let exogenousContext: AuditExogenousContext
    public let submittedVector: AuditDecisionVector
    public let viability: ViabilityRating
    public let verdictSummary: String
    public let recommendedPatches: [FormulaPatch]
    public let recommendedStepVector: AuditDecisionVector?
    public let recommendedTitles: [String]
    public var appliedActions: [AppliedAuditAction]

    public init(
        id: String = UUID().uuidString,
        runIndex: Int,
        auditedAt: Date = Date(),
        modelUsed: GeminiAuditModel,
        exogenousContext: AuditExogenousContext,
        submittedVector: AuditDecisionVector,
        viability: ViabilityRating,
        verdictSummary: String,
        recommendedPatches: [FormulaPatch] = [],
        recommendedStepVector: AuditDecisionVector? = nil,
        recommendedTitles: [String] = [],
        appliedActions: [AppliedAuditAction] = []
    ) {
        self.id = id
        self.runIndex = runIndex
        self.auditedAt = auditedAt
        self.modelUsed = modelUsed
        self.exogenousContext = exogenousContext
        self.submittedVector = submittedVector
        self.viability = viability
        self.verdictSummary = verdictSummary
        self.recommendedPatches = recommendedPatches
        self.recommendedStepVector = recommendedStepVector
        self.recommendedTitles = recommendedTitles
        self.appliedActions = appliedActions
    }
}

/// Bounded per-recipe optimization trajectory (up to `maxCheckpoints` recent audits + applied tweaks).
public struct AuditTrajectory: Codable, Equatable, Sendable {
    public static let maxCheckpoints = 6

    public var scopeKey: String
    public var recipeName: String
    public var checkpoints: [AuditCheckpoint]
    public var updatedAt: Date

    public init(
        scopeKey: String,
        recipeName: String = "",
        checkpoints: [AuditCheckpoint] = [],
        updatedAt: Date = Date()
    ) {
        self.scopeKey = scopeKey
        self.recipeName = recipeName
        self.checkpoints = Array(checkpoints.suffix(Self.maxCheckpoints))
        self.updatedAt = updatedAt
    }

    public var hasPriorCheckpoints: Bool {
        !checkpoints.isEmpty
    }

    public var completedRunCount: Int {
        checkpoints.count
    }

    public var nextRunIndex: Int {
        (checkpoints.last?.runIndex ?? 0) + 1
    }

    /// Highest-tier Gemini model used in the unbroken trajectory so iterative re-audits don't ping-pong across model tiers.
    public var stickyModel: GeminiAuditModel? {
        guard let latest = checkpoints.last else { return nil }
        let sameStyle = checkpoints.reversed().prefix(while: { $0.exogenousContext.breadStyle == latest.exogenousContext.breadStyle })
        if sameStyle.contains(where: { $0.modelUsed == .carbon }) { return .carbon }
        if sameStyle.contains(where: { $0.modelUsed == .neon }) { return .neon }
        return latest.modelUsed
    }

    /// True when the user applied a `FormulaPatch` after the latest audit without also updating Baker's Notes.
    public var hasFormulaPatchWithoutNotesSync: Bool {
        guard let latest = checkpoints.last else { return false }
        let appliedFormula = latest.appliedActions.contains { $0.formulaPatch?.hasChanges == true }
        let appliedNotes = latest.appliedActions.contains { $0.appliedRevisedNotes }
        return appliedFormula && !appliedNotes && latest.recommendedStepVector != nil
    }

    /// True when the only changes since the latest checkpoint came from applying AI actions (with unchanged exogenous context).
    public func hasOnlyAppliedAIChanges(currentExogenous: AuditExogenousContext) -> Bool {
        guard let latest = checkpoints.last else { return false }
        return !latest.appliedActions.isEmpty && currentExogenous.shifts(from: latest.exogenousContext).isEmpty
    }

    public mutating func appendCheckpoint(_ checkpoint: AuditCheckpoint) {
        checkpoints.append(checkpoint)
        if checkpoints.count > Self.maxCheckpoints {
            checkpoints.removeFirst(checkpoints.count - Self.maxCheckpoints)
        }
        updatedAt = Date()
    }

    public mutating func recordAppliedAction(_ action: AppliedAuditAction) {
        guard !checkpoints.isEmpty else { return }
        checkpoints[checkpoints.count - 1].appliedActions.append(action)
        updatedAt = Date()
    }

    @discardableResult
    public mutating func popLastAppliedAction(matchingID: String? = nil) -> AppliedAuditAction? {
        guard !checkpoints.isEmpty else { return nil }
        let lastIdx = checkpoints.count - 1
        if let matchingID,
           let actionIdx = checkpoints[lastIdx].appliedActions.lastIndex(where: { $0.id == matchingID }) {
            let removed = checkpoints[lastIdx].appliedActions.remove(at: actionIdx)
            updatedAt = Date()
            return removed
        }
        guard !checkpoints[lastIdx].appliedActions.isEmpty else { return nil }
        let removed = checkpoints[lastIdx].appliedActions.removeLast()
        updatedAt = Date()
        return removed
    }

    /// Returns prior checkpoints compatible with `currentExogenous` (same bread style and zero exogenous shifts).
    public func compatibleCheckpoints(for currentExogenous: AuditExogenousContext) -> [AuditCheckpoint] {
        var matched: [AuditCheckpoint] = []
        for cp in checkpoints.reversed() {
            if currentExogenous.shifts(from: cp.exogenousContext).isEmpty {
                matched.append(cp)
            } else {
                break
            }
        }
        return matched.reversed()
    }

    /// Computes active directional locks (`AuditParameterKey -> AppliedParameterDelta`) protecting parameters
    /// that were moved in prior runs (either via one-click `Apply` or manual adoption of AI recommendations)
    /// and have NOT been unlocked by an exogenous constraint shift.
    public func activeDirectionalLocks(
        for currentExogenous: AuditExogenousContext,
        currentVector: AuditDecisionVector
    ) -> [AuditParameterKey: AppliedParameterDelta] {
        guard !checkpoints.isEmpty else { return [:] }

        var locks: [AuditParameterKey: AppliedParameterDelta] = [:]
        var blockedByShift: Set<AuditParameterKey> = []

        // Walk backward from the most recent checkpoint
        var downstreamExogenous = currentExogenous
        var downstreamVector = currentVector

        for cp in checkpoints.reversed() {
            let unlockedHere = downstreamExogenous.unlockedParameters(from: cp.exogenousContext)
            blockedByShift.formUnion(unlockedHere)
            if cp.exogenousContext.breadStyle != currentExogenous.breadStyle {
                break
            }

            // 1. Explicit one-click applied actions on this checkpoint (most recent wins)
            for action in cp.appliedActions.reversed() {
                for delta in action.parameterDeltas where !blockedByShift.contains(delta.key) {
                    if locks[delta.key] == nil, abs(delta.delta) > 1e-4 {
                        locks[delta.key] = delta
                    }
                }
            }

            // 2. Implicit adoption detection: user manually edited a parameter in the same direction
            // recommended by `cp.recommendedPatches` or `cp.recommendedStepVector`
            for key in AuditParameterKey.allCases where key != .prefermentType && !blockedByShift.contains(key) && locks[key] == nil {
                guard let prevVal = cp.submittedVector.numericValue(for: key),
                      let currVal = downstreamVector.numericValue(for: key),
                      abs(currVal - prevVal) > 1e-4 else {
                    continue
                }
                let actualDelta = currVal - prevVal
                if let recTarget = Self.recommendedTarget(for: key, in: cp),
                   (recTarget - prevVal) * actualDelta > 0 {
                    locks[key] = AppliedParameterDelta(key: key, previousValue: prevVal, newValue: currVal)
                }
            }

            downstreamExogenous = cp.exogenousContext
            downstreamVector = cp.submittedVector
        }

        return locks
    }

    private static func recommendedTarget(for key: AuditParameterKey, in cp: AuditCheckpoint) -> Double? {
        for patch in cp.recommendedPatches {
            switch key {
            case .waterPercent: if let v = patch.waterPercent { return v }
            case .levainPercent: if let v = patch.levainPercent { return v }
            case .levainHydration: if let v = patch.levainHydration { return v }
            case .saltPercent: if let v = patch.saltPercent { return v }
            case .yeastPercent: if let v = patch.yeastPercent { return v }
            case .fatPercent: if let v = patch.fatPercent { return v }
            case .sweetenerPercent: if let v = patch.sweetenerPercent { return v }
            case .eggPercent: if let v = patch.eggPercent { return v }
            case .dairyPercent: if let v = patch.dairyPercent { return v }
            default: break
            }
        }
        return cp.recommendedStepVector?.numericValue(for: key)
    }
}

// MARK: - Persistent Trajectory Store (Saved Recipes on Disk, Scratch Formulas In-Memory)

/// Persists bounded `AuditTrajectory` histories for Saved Recipes (`saved:<recipeID>`) atomically on disk
/// so convergence holds across app restarts, while keeping unsaved scratch sessions (`session:<uuid>`) in-memory only.
public final class AuditTrajectoryStore: @unchecked Sendable {
    public let fileURL: URL
    private let lock = NSLock()
    private var savedTrajectories: [String: AuditTrajectory] = [:]
    private var sessionTrajectories: [String: AuditTrajectory] = [:]
    private var hasLoadedFromDisk: Bool = false

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("recipe-audit-trajectories.json", isDirectory: false)
    }

    public static let `default` = AuditTrajectoryStore(fileURL: defaultFileURL)

    public static func makeScopeKey(savedRecipeID: String?, workingSessionID: String) -> String {
        if let savedRecipeID = savedRecipeID?.trimmingCharacters(in: .whitespacesAndNewlines), !savedRecipeID.isEmpty {
            return "saved:\(savedRecipeID)"
        }
        return "session:\(workingSessionID)"
    }

    public static func isPersistedScope(_ scopeKey: String) -> Bool {
        scopeKey.hasPrefix("saved:")
    }

    private struct StorageEnvelope: Codable {
        var schemaVersion: Int
        var trajectories: [AuditTrajectory]
    }

    private static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    private func ensureLoadedLocked() {
        guard !hasLoadedFromDisk else { return }
        hasLoadedFromDisk = true
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              !data.isEmpty,
              let envelope = try? Self.makeDecoder().decode(StorageEnvelope.self, from: data) else {
            return
        }
        for item in envelope.trajectories where Self.isPersistedScope(item.scopeKey) {
            savedTrajectories[item.scopeKey] = item
        }
    }

    private func persistLocked() throws {
        let directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let sorted = savedTrajectories.values
            .filter { !$0.checkpoints.isEmpty }
            .sorted { $0.updatedAt > $1.updatedAt }
        let envelope = StorageEnvelope(schemaVersion: 1, trajectories: sorted)
        let data = try Self.makeEncoder().encode(envelope)
        try data.write(to: fileURL, options: .atomic)
    }

    public func trajectory(for scopeKey: String) -> AuditTrajectory? {
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        if Self.isPersistedScope(scopeKey) {
            return savedTrajectories[scopeKey]
        }
        return sessionTrajectories[scopeKey]
    }

    public func save(_ trajectory: AuditTrajectory) {
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        if Self.isPersistedScope(trajectory.scopeKey) {
            if trajectory.checkpoints.isEmpty {
                savedTrajectories.removeValue(forKey: trajectory.scopeKey)
            } else {
                savedTrajectories[trajectory.scopeKey] = trajectory
            }
            try? persistLocked()
        } else {
            if trajectory.checkpoints.isEmpty {
                sessionTrajectories.removeValue(forKey: trajectory.scopeKey)
            } else {
                sessionTrajectories[trajectory.scopeKey] = trajectory
            }
        }
    }

    /// Promotes an unsaved session trajectory (`session:<uuid>`) to a persisted `saved:<recipeID>` trajectory when the user saves the recipe.
    public func migrateSession(from sessionScopeKey: String, toSavedRecipeID recipeID: String, recipeName: String) {
        let targetKey = "saved:\(recipeID)"
        guard sessionScopeKey != targetKey else { return }
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        guard var migrating = sessionTrajectories.removeValue(forKey: sessionScopeKey),
              !migrating.checkpoints.isEmpty else {
            return
        }
        migrating.scopeKey = targetKey
        migrating.recipeName = recipeName
        migrating.updatedAt = Date()
        savedTrajectories[targetKey] = migrating
        try? persistLocked()
    }

    public func reset(scopeKey: String) {
        lock.lock()
        defer { lock.unlock() }
        ensureLoadedLocked()
        if Self.isPersistedScope(scopeKey) {
            if savedTrajectories.removeValue(forKey: scopeKey) != nil {
                try? persistLocked()
            }
        } else {
            sessionTrajectories.removeValue(forKey: scopeKey)
        }
    }

    public func deleteSavedRecipeHistory(recipeID: String) {
        reset(scopeKey: "saved:\(recipeID)")
    }
}

// MARK: - Deterministic Post-Audit Convergence Filter & Cycle Damper

public extension FormulaPatch {
    /// Non-mutating helper returning a `RecipeInput` with this `FormulaPatch` applied (for solver simulation).
    func applying(to input: RecipeInput) -> RecipeInput {
        var copy = input
        if let pt = prefermentType {
            copy.prefermentType = pt
            if pt == .straightDough {
                copy.levainGrams = nil
                copy.levainPercent = nil
                copy.prefermentYeastPercent = nil
            }
        }
        if let w = waterPercent {
            copy.waterGrams = nil
            copy.waterPercent = w
        }
        if let l = levainPercent {
            copy.levainGrams = nil
            copy.levainPercent = l <= 0.0001 ? nil : l
            if l > 0.0001 && copy.prefermentType == .straightDough {
                copy.prefermentType = BreadStyleRegistry.template(for: copy.breadStyle)
                    .supportedPrefermentTypes.first(where: { $0 != .straightDough }) ?? .sourdoughLevain
            }
        }
        if let lh = levainHydration {
            copy.levainHydration = lh
        }
        if let s = saltPercent {
            copy.saltGrams = nil
            copy.saltPercent = s <= 0.0001 ? nil : s
        }
        if let y = yeastPercent {
            copy.yeastGrams = nil
            copy.yeastPercent = y <= 0.0001 ? nil : y
        }
        if let f = fatPercent {
            copy.fatGrams = nil
            copy.fatPercent = f <= 0.0001 ? nil : f
        }
        if let sw = sweetenerPercent {
            copy.sweetenerGrams = nil
            copy.sweetenerPercent = sw <= 0.0001 ? nil : sw
        }
        if let e = eggPercent {
            copy.eggGrams = nil
            copy.eggPercent = e <= 0.0001 ? nil : e
        }
        if let d = dairyPercent {
            copy.dairyGrams = nil
            copy.dairyPercent = d <= 0.0001 ? nil : d
        }
        return copy
    }
}

public struct AuditConvergenceOutcome: Equatable, Sendable {
    public let report: RecipeAuditReport
    public let suppressedRecommendationTitles: [String]
    public let dampedParameters: [AuditParameterKey]
    public let suppressedCosmeticNotesRewrite: Bool
    public let promotedToOptimal: Bool

    public var didIntervene: Bool {
        !suppressedRecommendationTitles.isEmpty
            || !dampedParameters.isEmpty
            || suppressedCosmeticNotesRewrite
            || promotedToOptimal
    }

    public var traceDetail: String? {
        guard didIntervene else { return nil }
        var parts: [String] = []
        if !suppressedRecommendationTitles.isEmpty {
            parts.append("suppressed \(suppressedRecommendationTitles.count) ping-pong/deadband rec\(suppressedRecommendationTitles.count == 1 ? "" : "s")")
        }
        if !dampedParameters.isEmpty {
            parts.append("damped \(dampedParameters.map(\.displayLabel).joined(separator: ", "))")
        }
        if promotedToOptimal {
            parts.append("converged optimal")
        }
        return parts.isEmpty ? "converged" : parts.joined(separator: " · ")
    }
}

/// Deterministic post-audit guardrail ensuring consecutive AI Recipe Checks converge monotonically
/// to a stable bench-ready fixed point without cyclic parameter reversals (`A -> B -> A`).
public enum AuditConvergenceFilter {

    public static func apply(
        report: RecipeAuditReport,
        input: RecipeInput,
        solved: SolvedRecipe,
        bakerNotes: String,
        context: BakingContext,
        trajectory: AuditTrajectory?
    ) -> AuditConvergenceOutcome {
        let currentExogenous = AuditExogenousContext(input: input, context: context)
        let currentVector = AuditDecisionVector(
            input: input,
            solved: solved,
            bakerNotes: bakerNotes,
            context: context
        )
        let solverHasIssues = !(solved.warnings.isEmpty && solved.errors.isEmpty)
        let hasPriorRuns = trajectory?.hasPriorCheckpoints == true

        let directionalLocks: [AuditParameterKey: AppliedParameterDelta] = trajectory?.activeDirectionalLocks(
            for: currentExogenous,
            currentVector: currentVector
        ) ?? [:]
        let compatibleHistory: [AuditCheckpoint] = trajectory?.compatibleCheckpoints(for: currentExogenous) ?? []

        // Detect preferment-type lock if user just switched preferment type under unchanged exogenous context
        let lockedPrefermentFrom: PrefermentType? = {
            guard let traj = trajectory else { return nil }
            let compat = traj.compatibleCheckpoints(for: currentExogenous)
            for cp in compat.reversed() {
                if let action = cp.appliedActions.last(where: { $0.previousPrefermentType != nil && $0.newPrefermentType != nil }),
                   action.newPrefermentType == input.prefermentType {
                    return action.previousPrefermentType
                }
                if cp.submittedVector.prefermentType != input.prefermentType {
                    return cp.submittedVector.prefermentType
                }
            }
            return nil
        }()

        var seenFormulaKeys: Set<AuditParameterKey> = []
        var keptRecommendations: [AuditRecommendation] = []
        var suppressedTitles: [String] = []
        var dampedKeys: [AuditParameterKey] = []

        for rec in report.sortedRecommendations {
            if let rawPatch = rec.formulaPatch, rawPatch.hasChanges {
                let (sanitizedPatch, recDampedKeys, hadAnyKeyDropped) = sanitizeFormulaPatch(
                    rawPatch,
                    input: input,
                    currentVector: currentVector,
                    hasPriorRuns: hasPriorRuns,
                    reportViability: report.verdict.viability,
                    solverHasIssues: solverHasIssues,
                    directionalLocks: directionalLocks,
                    lockedPrefermentFrom: lockedPrefermentFrom,
                    seenFormulaKeys: &seenFormulaKeys
                )

                // If every proposed formula key was a reversal or sub-deadband micro-nudge, suppress the recommendation
                guard sanitizedPatch.hasChanges else {
                    suppressedTitles.append(rec.title)
                    continue
                }

                // Multi-step cycle check: reject if applying `sanitizedPatch` lands back on a previously visited checkpoint
                let simulatedInput = sanitizedPatch.applying(to: input)
                let simulatedSolved = BakerMathSolver.solve(simulatedInput)
                if simulatedSolved.status == .solved {
                    let candidateVector = AuditDecisionVector(
                        input: simulatedInput,
                        solved: simulatedSolved,
                        bakerNotes: bakerNotes,
                        context: context
                    )
                    let cyclesToVisitedState = compatibleHistory.contains { priorCP in
                        // Only treat as a cycle if we actually moved away from `priorCP` first!
                        !StyleDeadbandPolicy.formulaVectorsAreEquivalent(currentVector, priorCP.submittedVector)
                            && StyleDeadbandPolicy.formulaVectorsAreEquivalent(candidateVector, priorCP.submittedVector)
                    }
                    if cyclesToVisitedState {
                        suppressedTitles.append(rec.title)
                        continue
                    }
                }

                dampedKeys.append(contentsOf: recDampedKeys.filter { !dampedKeys.contains($0) })
                let updatedRec = hadAnyKeyDropped || !recDampedKeys.isEmpty
                    ? AuditRecommendation(
                        priority: rec.priority,
                        category: rec.category,
                        title: rec.title,
                        whyItMatters: rec.whyItMatters,
                        actionableAlternative: rec.actionableAlternative,
                        formulaPatch: sanitizedPatch
                    )
                    : rec
                keptRecommendations.append(updatedRec)
            } else {
                // Process / technique recommendation without a numeric formula_patch
                if hasPriorRuns && shouldSuppressProcessRecommendation(
                    rec,
                    currentVector: currentVector,
                    style: input.breadStyle,
                    solverHasIssues: solverHasIssues,
                    directionalLocks: directionalLocks,
                    compatibleHistory: compatibleHistory
                ) {
                    suppressedTitles.append(rec.title)
                    continue
                }
                keptRecommendations.append(rec)
            }
        }

        // Evaluate whether `revised_baking_steps` / `revised_bakers_notes` is a cosmetic or reversing churn
        var resolvedSteps = report.revisedBakingSteps
        var resolvedNotes = report.revisedBakersNotes
        var suppressedNotesRewrite = false
        let notesCurrentlyPopulated = !bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let needsNotesSyncForPriorPatch = trajectory?.hasFormulaPatchWithoutNotesSync == true

        if hasPriorRuns && notesCurrentlyPopulated && !needsNotesSyncForPriorPatch {
            if keptRecommendations.isEmpty {
                if resolvedSteps != nil || (resolvedNotes?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) {
                    resolvedSteps = nil
                    resolvedNotes = nil
                    suppressedNotesRewrite = true
                }
            } else if let candidateSteps = report.effectiveBakingSteps, !candidateSteps.isEmpty {
                let stepVector = AuditDecisionVector(
                    input: input,
                    solved: solved,
                    stepsOverride: candidateSteps,
                    context: context
                )
                let noFormulaPatchRemaining = !keptRecommendations.contains(where: { $0.formulaPatch?.hasChanges == true })
                if noFormulaPatchRemaining && StyleDeadbandPolicy.processCoordinatesWithinDeadband(
                    current: currentVector,
                    proposed: stepVector,
                    style: input.breadStyle
                ) {
                    resolvedSteps = nil
                    resolvedNotes = nil
                    suppressedNotesRewrite = true
                }
            }
        }

        // Fixed-point convergence promotion when 0 actionable recommendations remain and math/benchmarks are sound
        let hasOutlierBenchmark = report.benchmarks.contains { $0.status == .outlier }
        var resolvedVerdict = report.verdict
        var promotedToOptimal = false

        if keptRecommendations.isEmpty && report.verdict.mathChecksOut && !hasOutlierBenchmark && !solverHasIssues {
            if resolvedVerdict.viability != .optimal {
                promotedToOptimal = true
                let summary: String
                if !suppressedTitles.isEmpty {
                    summary = "Baker's math, flour rheology, and fermentation kinetics are balanced within optimal style benchmarks following your applied adjustments. No further pre-bake formula changes needed."
                } else {
                    summary = resolvedVerdict.summary
                }
                resolvedVerdict = AuditVerdict(
                    summary: summary,
                    viability: .optimal,
                    mathChecksOut: true,
                    mathVerificationNote: resolvedVerdict.mathVerificationNote,
                    biggestRisk: resolvedVerdict.biggestRisk
                )
            }
        }

        let sanitizedReport = RecipeAuditReport(
            verdict: resolvedVerdict,
            benchmarks: report.benchmarks,
            recommendations: keptRecommendations,
            missingVariables: report.missingVariables,
            revisedBakingSteps: resolvedSteps,
            revisedBakersNotes: resolvedNotes
        )

        return AuditConvergenceOutcome(
            report: sanitizedReport,
            suppressedRecommendationTitles: suppressedTitles,
            dampedParameters: dampedKeys,
            suppressedCosmeticNotesRewrite: suppressedNotesRewrite,
            promotedToOptimal: promotedToOptimal
        )
    }

    // MARK: - Private Formula & Process Damping Helpers

    private static func sanitizeFormulaPatch(
        _ patch: FormulaPatch,
        input: RecipeInput,
        currentVector: AuditDecisionVector,
        hasPriorRuns: Bool,
        reportViability: ViabilityRating,
        solverHasIssues: Bool,
        directionalLocks: [AuditParameterKey: AppliedParameterDelta],
        lockedPrefermentFrom: PrefermentType?,
        seenFormulaKeys: inout Set<AuditParameterKey>
    ) -> (patch: FormulaPatch, dampedKeys: [AuditParameterKey], droppedAny: Bool) {
        var damped: [AuditParameterKey] = []
        var droppedAny = false

        func evaluateField(
            key: AuditParameterKey,
            proposedRaw: Double?,
            currentRaw: Double?,
            roundStep: Double,
            convertProposedForComparison: ((Double) -> Double)? = nil,
            convertBackToPatchSpace: ((Double) -> Double)? = nil
        ) -> Double? {
            guard let proposedRaw else { return nil }
            let curComp = currentVector.numericValue(for: key) ?? currentRaw ?? 0
            let propComp = convertProposedForComparison?(proposedRaw) ?? proposedRaw
            let delta = propComp - curComp

            // Zero-op patch key
            if abs(delta) < 1e-4 {
                droppedAny = true
                return nil
            }

            // Deduplicate lower-priority conflicting patch keys within the same report
            if seenFormulaKeys.contains(key) {
                droppedAny = true
                return nil
            }

            let inSafeEnvelope = StyleDeadbandPolicy.isWithinSafeStyleEnvelope(
                key: key,
                currentVector: currentVector,
                style: input.breadStyle
            )

            // 1. Directional reversal check against prior trajectory moves
            if let lock = directionalLocks[key], lock.delta * delta < 0 {
                if inSafeEnvelope && !solverHasIssues {
                    droppedAny = true
                    return nil
                } else {
                    // Over-shot into an unsafe solver/advisory zone -> damp by 50% so it settles without bouncing back
                    let dampedComp = curComp + 0.5 * delta
                    let rawInPatchSpace = convertBackToPatchSpace?(dampedComp) ?? dampedComp
                    let rounded = (rawInPatchSpace / roundStep).rounded() * roundStep
                    damped.append(key)
                    seenFormulaKeys.insert(key)
                    return rounded
                }
            }

            // 2. Sub-deadband micro-nudge check on iterative re-runs (or when already optimal)
            if (hasPriorRuns || reportViability == .optimal) && inSafeEnvelope && !solverHasIssues {
                let minDelta = StyleDeadbandPolicy.deadband(
                    for: key,
                    currentVector: currentVector,
                    style: input.breadStyle
                )
                if abs(delta) < minDelta {
                    droppedAny = true
                    return nil
                }
            }

            seenFormulaKeys.insert(key)
            return proposedRaw
        }

        var resolvedPrefType = patch.prefermentType
        if let pt = resolvedPrefType {
            if pt == input.prefermentType || seenFormulaKeys.contains(.prefermentType) || (lockedPrefermentFrom != nil && pt == lockedPrefermentFrom) {
                resolvedPrefType = nil
                droppedAny = true
            } else {
                seenFormulaKeys.insert(.prefermentType)
            }
        }

        let newWater = evaluateField(
            key: .waterPercent,
            proposedRaw: patch.waterPercent,
            currentRaw: currentVector.waterPercent,
            roundStep: 0.5
        )
        let newLevain = evaluateField(
            key: .levainPercent,
            proposedRaw: patch.levainPercent,
            currentRaw: currentVector.levainPercent,
            roundStep: 0.5
        )
        let newLevainHydr = evaluateField(
            key: .levainHydration,
            proposedRaw: patch.levainHydration,
            currentRaw: currentVector.levainHydration,
            roundStep: 1.0
        )
        let newSalt = evaluateField(
            key: .saltPercent,
            proposedRaw: patch.saltPercent,
            currentRaw: currentVector.saltPercent,
            roundStep: 0.05
        )
        let newYeast = evaluateField(
            key: .yeastPercent,
            proposedRaw: patch.yeastPercent,
            currentRaw: currentVector.rawYeastPercent,
            roundStep: 0.01,
            convertProposedForComparison: { input.yeastType.convert($0, to: .instantDry) },
            convertBackToPatchSpace: { YeastType.instantDry.convert($0, to: input.yeastType) }
        )
        let newFat = evaluateField(
            key: .fatPercent,
            proposedRaw: patch.fatPercent,
            currentRaw: currentVector.fatPercent,
            roundStep: 0.5
        )
        let newSweet = evaluateField(
            key: .sweetenerPercent,
            proposedRaw: patch.sweetenerPercent,
            currentRaw: currentVector.sweetenerPercent,
            roundStep: 0.5
        )
        let newEgg = evaluateField(
            key: .eggPercent,
            proposedRaw: patch.eggPercent,
            currentRaw: currentVector.eggPercent,
            roundStep: 0.5
        )
        let newDairy = evaluateField(
            key: .dairyPercent,
            proposedRaw: patch.dairyPercent,
            currentRaw: currentVector.dairyPercent,
            roundStep: 0.5
        )

        let rebuilt = FormulaPatch(
            summaryLabel: (droppedAny || !damped.isEmpty) ? nil : patch.summaryLabel,
            waterPercent: newWater,
            levainPercent: newLevain,
            levainHydration: newLevainHydr,
            prefermentType: resolvedPrefType,
            saltPercent: newSalt,
            yeastPercent: newYeast,
            fatPercent: newFat,
            sweetenerPercent: newSweet,
            eggPercent: newEgg,
            dairyPercent: newDairy
        )

        return (rebuilt, damped, droppedAny)
    }

    private static func shouldSuppressProcessRecommendation(
        _ rec: AuditRecommendation,
        currentVector: AuditDecisionVector,
        style: BreadStyleID,
        solverHasIssues: Bool,
        directionalLocks: [AuditParameterKey: AppliedParameterDelta],
        compatibleHistory: [AuditCheckpoint]
    ) -> Bool {
        let targets = AuditProcessExtractor.extractImpliedTargets(fromRecommendation: rec)
        guard !targets.isEmpty else { return false }

        var anyEvaluated = false
        var allSubDeadband = true

        for (key, targetVal) in targets {
            guard let curVal = currentVector.numericValue(for: key) else { continue }
            anyEvaluated = true
            let delta = targetVal - curVal

            // 1. Direct sign-flip reversal against a prior process move
            if let lock = directionalLocks[key], abs(delta) > 1e-4, lock.delta * delta < 0 {
                return true
            }

            // 2. Cycle back to an earlier checkpoint's process value after moving away from it
            let tol = StyleDeadbandPolicy.cycleTolerance(for: key, referenceVector: currentVector)
            for cp in compatibleHistory {
                if let priorVal = cp.submittedVector.numericValue(for: key),
                   abs(curVal - priorVal) > tol,
                   abs(targetVal - priorVal) <= tol {
                    return true
                }
            }

            let minDelta = StyleDeadbandPolicy.deadband(for: key, currentVector: currentVector, style: style)
            if abs(delta) >= minDelta {
                allSubDeadband = false
            }
        }

        // 3. On Run #2+, suppress low-priority sub-deadband process micro-nudges (e.g. 45m -> 50m autolyse)
        if anyEvaluated && allSubDeadband && !solverHasIssues && rec.priority == .low {
            return true
        }
        return false
    }
}
