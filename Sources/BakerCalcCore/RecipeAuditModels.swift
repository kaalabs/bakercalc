import Foundation

/// Optimal Gemini models available for recipe auditing, chat, and flour research via the Interactions API.
public enum GeminiAuditModel: String, CaseIterable, Identifiable, Codable, Sendable {
    case neon = "gemini-4-neon"
    case helium = "gemini-helium"
    case carbon = "gemini-4-carbon"

    public var id: String { rawValue }

    /// Decodes persisted `UserDefaults` or legacy JSON values, seamlessly upgrading `"gemini-4-hydrogen"` to `.helium`.
    public static func fromPersistedRawValue(_ raw: String) -> GeminiAuditModel? {
        if raw == "gemini-4-hydrogen" {
            return .helium
        }
        return GeminiAuditModel(rawValue: raw)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard let mapped = Self.fromPersistedRawValue(raw) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Unknown GeminiAuditModel raw value: \(raw)"
            )
        }
        self = mapped
    }

    public var displayName: String {
        switch self {
        case .neon: return "Gemini 4 Neon"
        case .helium: return "Gemini Helium"
        case .carbon: return "Gemini 4 Carbon"
        }
    }

    public var badge: String {
        switch self {
        case .neon: return "Recommended"
        case .helium: return "Fast"
        case .carbon: return "Deepest"
        }
    }

    public var subtitle: String {
        switch self {
        case .neon: return "Frontier intelligence with fast end-to-end analysis"
        case .helium: return "Ultra-fast, high-efficiency everyday coaching & research"
        case .carbon: return "Strongest frontier reasoning for complex formula audits"
        }
    }

    /// Optimal thinking level for recipe auditing on each Gemini model.
    public var auditThinkingLevel: String {
        switch self {
        case .neon: return "medium"
        case .helium: return "medium"
        case .carbon: return "medium"
        }
    }

    /// Optimal thinking level for conversational follow-up questions.
    public var followUpThinkingLevel: String {
        switch self {
        case .neon: return "medium"
        case .helium: return "medium"
        case .carbon: return "medium"
        }
    }
}

/// Optional home baking environment, flour composition, equipment, and goals provided by the baker.
/// Mirrors Sections 1–4 of `resources/prompts/user-prompt.md` and serves as first-class recipe metadata.
public struct BakingContext: Codable, Equatable, Sendable {
    // Section 1: Formula specifics not captured by raw weights
    public var flourBlend: [RecipeFlourComponent]
    public var flourDescription: String
    public var waterTemperatureC: String
    public var levainState: String

    // Section 2: Home Environment & Equipment
    public var ambientTempC: String
    public var coldRetardTempC: String
    public var proofingVessel: String
    public var bakingSetup: String

    // Section 3: Goals & Constraints
    public var targetCrumb: String
    public var targetCrust: String
    public var flavorProfile: String
    public var scheduleConstraints: String

    // Section 4: Specific Questions (optional per-audit question)
    public var specificQuestions: String

    public init(
        flourBlend: [RecipeFlourComponent] = [],
        flourDescription: String = "",
        waterTemperatureC: String = "",
        levainState: String = "",
        ambientTempC: String = "",
        coldRetardTempC: String = "",
        proofingVessel: String = "",
        bakingSetup: String = "",
        targetCrumb: String = "",
        targetCrust: String = "",
        flavorProfile: String = "",
        scheduleConstraints: String = "",
        specificQuestions: String = ""
    ) {
        self.flourBlend = flourBlend
        self.flourDescription = flourDescription
        self.waterTemperatureC = waterTemperatureC
        self.levainState = levainState
        self.ambientTempC = ambientTempC
        self.coldRetardTempC = coldRetardTempC
        self.proofingVessel = proofingVessel
        self.bakingSetup = bakingSetup
        self.targetCrumb = targetCrumb
        self.targetCrust = targetCrust
        self.flavorProfile = flavorProfile
        self.scheduleConstraints = scheduleConstraints
        self.specificQuestions = specificQuestions
    }

    private enum CodingKeys: String, CodingKey {
        case flourBlend
        case flourDescription
        case waterTemperatureC
        case levainState
        case ambientTempC
        case coldRetardTempC
        case proofingVessel
        case bakingSetup
        case targetCrumb
        case targetCrust
        case flavorProfile
        case scheduleConstraints
        case specificQuestions
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.flourBlend = try c.decodeIfPresent([RecipeFlourComponent].self, forKey: .flourBlend) ?? []
        self.flourDescription = try c.decodeIfPresent(String.self, forKey: .flourDescription) ?? ""
        self.waterTemperatureC = try c.decodeIfPresent(String.self, forKey: .waterTemperatureC) ?? ""
        self.levainState = try c.decodeIfPresent(String.self, forKey: .levainState) ?? ""
        self.ambientTempC = try c.decodeIfPresent(String.self, forKey: .ambientTempC) ?? ""
        self.coldRetardTempC = try c.decodeIfPresent(String.self, forKey: .coldRetardTempC) ?? ""
        self.proofingVessel = try c.decodeIfPresent(String.self, forKey: .proofingVessel) ?? ""
        self.bakingSetup = try c.decodeIfPresent(String.self, forKey: .bakingSetup) ?? ""
        self.targetCrumb = try c.decodeIfPresent(String.self, forKey: .targetCrumb) ?? ""
        self.targetCrust = try c.decodeIfPresent(String.self, forKey: .targetCrust) ?? ""
        self.flavorProfile = try c.decodeIfPresent(String.self, forKey: .flavorProfile) ?? ""
        self.scheduleConstraints = try c.decodeIfPresent(String.self, forKey: .scheduleConstraints) ?? ""
        self.specificQuestions = try c.decodeIfPresent(String.self, forKey: .specificQuestions) ?? ""
    }

    private static func isFilled(_ s: String) -> Bool {
        !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// True when either structured database flour(s) or a free-text flour description is provided.
    public var hasFlourInfo: Bool {
        !flourBlend.isEmpty || Self.isFilled(flourDescription)
    }

    /// Aggregate weighted technical properties across selected database flours.
    public var flourBlendMetrics: FlourBlendMetrics {
        FlourBlendMetrics.compute(for: flourBlend)
    }

    /// Concise display description combining selected database flours and any custom flour notes.
    public var effectiveFlourDescription: String {
        let blendText = flourBlendMetrics.conciseSummary
        let notesText = flourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
        if !blendText.isEmpty && !notesText.isEmpty {
            return "\(blendText) — \(notesText)"
        }
        return !blendText.isEmpty ? blendText : notesText
    }

    /// Number of populated fields in Section 2 (Home Environment & Equipment): 0...4
    public var environmentFilledCount: Int {
        [ambientTempC, coldRetardTempC, proofingVessel, bakingSetup].filter(Self.isFilled).count
    }

    /// Number of populated fields in Section 3 (Goals & Constraints): 0...4
    public var goalsFilledCount: Int {
        [targetCrumb, targetCrust, flavorProfile, scheduleConstraints].filter(Self.isFilled).count
    }

    /// Number of populated formula-specific metadata fields (Flour, Water Temp, Levain State): 0...3
    public var formulaMetadataFilledCount: Int {
        (hasFlourInfo ? 1 : 0) + [waterTemperatureC, levainState].filter(Self.isFilled).count
    }

    /// Total populated fields across Sections 2 & 3 (0...8).
    public var envAndGoalsFilledCount: Int {
        environmentFilledCount + goalsFilledCount
    }

    public static let envAndGoalsTotalCount: Int = 8

    public var filledFieldCount: Int {
        formulaMetadataFilledCount + environmentFilledCount + goalsFilledCount + (Self.isFilled(specificQuestions) ? 1 : 0)
    }

    /// Readiness fraction (0.0...1.0) across the core metadata fields (Flour + Section 2 + Section 3 = 9 fields).
    public var aiReadinessFraction: Double {
        let filled = (hasFlourInfo ? 1 : 0) + environmentFilledCount + goalsFilledCount
        return Double(filled) / 9.0
    }

    /// High-impact fermentation & baking variables that are still blank.
    public var missingCriticalFields: [String] {
        var missing: [String] = []
        if !Self.isFilled(ambientTempC) { missing.append("Ambient Room Temp") }
        if !Self.isFilled(coldRetardTempC) { missing.append("Cold Retard Temp") }
        if !hasFlourInfo { missing.append("Flour Blend / Protein %") }
        if !Self.isFilled(bakingSetup) { missing.append("Baking Setup") }
        if !Self.isFilled(targetCrumb) { missing.append("Target Crumb") }
        if !Self.isFilled(targetCrust) { missing.append("Target Crust") }
        if !Self.isFilled(flavorProfile) { missing.append("Flavor Profile") }
        return missing
    }

    /// True when the highest-impact temperature variables (ambient + cold retard) are both known.
    public var hasCoreTemperatures: Bool {
        Self.isFilled(ambientTempC) && Self.isFilled(coldRetardTempC)
    }

    /// Normalizes a Celsius temperature string (e.g. `"21"` -> `"21°C"`, `"4°C fridge"` -> `"4°C fridge"`).
    public static func formatTemperatureDisplay(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.contains("°") || trimmed.lowercased().contains("c") || trimmed.lowercased().contains("f") {
            return trimmed
        }
        return "\(trimmed)°C"
    }

    /// Applies recipe-specific defaults (flour, levain state, target crumb/crust/flavor) while preserving
    /// the baker's home kitchen environment (ambient temp, fridge temp, proofing vessel, baking setup).
    public mutating func applyRecipeMetadataDefaults(from defaults: BakingContext) {
        if !defaults.flourBlend.isEmpty { flourBlend = defaults.flourBlend }
        if Self.isFilled(defaults.flourDescription) { flourDescription = defaults.flourDescription }
        if Self.isFilled(defaults.waterTemperatureC) { waterTemperatureC = defaults.waterTemperatureC }
        if Self.isFilled(defaults.levainState) { levainState = defaults.levainState }
        if Self.isFilled(defaults.targetCrumb) { targetCrumb = defaults.targetCrumb }
        if Self.isFilled(defaults.targetCrust) { targetCrust = defaults.targetCrust }
        if Self.isFilled(defaults.flavorProfile) { flavorProfile = defaults.flavorProfile }
        if Self.isFilled(defaults.scheduleConstraints) { scheduleConstraints = defaults.scheduleConstraints }
    }

    /// Replaces all recipe-specific metadata fields (flour, water temp, levain state, goals/schedule)
    /// while preserving the baker's home kitchen environment (Section 2).
    public mutating func replaceRecipeMetadata(from metadata: BakingContext) {
        flourBlend = metadata.flourBlend
        flourDescription = metadata.flourDescription
        waterTemperatureC = metadata.waterTemperatureC
        levainState = metadata.levainState
        targetCrumb = metadata.targetCrumb
        targetCrust = metadata.targetCrust
        flavorProfile = metadata.flavorProfile
        scheduleConstraints = metadata.scheduleConstraints
        specificQuestions = ""
    }

    /// Returns a copy containing only recipe-specific metadata (Section 1 extra + Section 3),
    /// excluding Section 2 home kitchen environment and transient AI questions.
    public var recipeMetadataOnly: BakingContext {
        BakingContext(
            flourBlend: flourBlend,
            flourDescription: flourDescription,
            waterTemperatureC: waterTemperatureC,
            levainState: levainState,
            targetCrumb: targetCrumb,
            targetCrust: targetCrust,
            flavorProfile: flavorProfile,
            scheduleConstraints: scheduleConstraints
        )
    }
}

/// Persisted kitchen environment profile (legacy flat Section 2 model, retained for backward compatibility).
public struct KitchenEnvironmentProfile: Codable, Equatable, Sendable {
    public var ambientTempC: String
    public var coldRetardTempC: String
    public var proofingVessel: String
    public var bakingSetup: String

    public init(
        ambientTempC: String = "",
        coldRetardTempC: String = "",
        proofingVessel: String = "",
        bakingSetup: String = ""
    ) {
        self.ambientTempC = ambientTempC
        self.coldRetardTempC = coldRetardTempC
        self.proofingVessel = proofingVessel
        self.bakingSetup = bakingSetup
    }

    public init(from context: BakingContext) {
        self.ambientTempC = context.ambientTempC
        self.coldRetardTempC = context.coldRetardTempC
        self.proofingVessel = context.proofingVessel
        self.bakingSetup = context.bakingSetup
    }

    public func apply(to context: inout BakingContext) {
        context.ambientTempC = ambientTempC
        context.coldRetardTempC = coldRetardTempC
        context.proofingVessel = proofingVessel
        context.bakingSetup = bakingSetup
    }
}

/// Two-layer Kitchen Defaults profile:
/// - **Shared Layer:** Home room (`ambientTempC`) and fridge (`coldRetardTempC`) temperatures.
/// - **Per-Style Layer:** Equipment (`proofingVessel`, `bakingSetup`) and preferred pan/ball geometry per `BreadStyleID`.
public struct KitchenDefaultsProfile: Codable, Equatable, Sendable {
    public var ambientTempC: String
    public var coldRetardTempC: String
    public var styleEquipment: [BreadStyleID: StyleEquipmentDefaults]

    public init(
        ambientTempC: String = "",
        coldRetardTempC: String = "",
        styleEquipment: [BreadStyleID: StyleEquipmentDefaults] = [:]
    ) {
        self.ambientTempC = ambientTempC
        self.coldRetardTempC = coldRetardTempC
        self.styleEquipment = styleEquipment
    }

    private enum CodingKeys: String, CodingKey {
        case ambientTempC
        case coldRetardTempC
        case styleEquipment
    }

    /// Custom decoder that losslessly migrates legacy `"pizza"` equipment defaults into both `.regularPizza` and `.sourdoughPizza`.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ambientTempC = try c.decodeIfPresent(String.self, forKey: .ambientTempC) ?? ""
        self.coldRetardTempC = try c.decodeIfPresent(String.self, forKey: .coldRetardTempC) ?? ""
        let rawMap = try c.decodeIfPresent([String: StyleEquipmentDefaults].self, forKey: .styleEquipment) ?? [:]
        var resolved: [BreadStyleID: StyleEquipmentDefaults] = [:]
        for (key, value) in rawMap {
            if key == "pizza" {
                if resolved[.regularPizza] == nil { resolved[.regularPizza] = value }
                if resolved[.sourdoughPizza] == nil { resolved[.sourdoughPizza] = value }
            } else if let style = BreadStyleID(rawValue: key) ?? BreadStyleID.parse(key) {
                resolved[style] = value
            }
        }
        self.styleEquipment = resolved
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(ambientTempC, forKey: .ambientTempC)
        try c.encode(coldRetardTempC, forKey: .coldRetardTempC)
        var rawMap: [String: StyleEquipmentDefaults] = [:]
        for (style, value) in styleEquipment {
            rawMap[style.rawValue] = value
        }
        try c.encode(rawMap, forKey: .styleEquipment)
    }

    /// Migrates a legacy single-profile `KitchenEnvironmentProfile` losslessly into the two-layer structure.
    public init(migrating legacy: KitchenEnvironmentProfile, defaultStyle: BreadStyleID = .sourdoughBread) {
        self.ambientTempC = legacy.ambientTempC
        self.coldRetardTempC = legacy.coldRetardTempC
        let equip = StyleEquipmentDefaults(
            proofingVessel: legacy.proofingVessel,
            bakingSetup: legacy.bakingSetup
        )
        self.styleEquipment = equip.isEmpty ? [:] : [defaultStyle: equip]
    }

    /// Returns the baker's saved equipment for `style` if configured, or `nil` if none saved for this style yet.
    public func savedEquipment(for style: BreadStyleID) -> StyleEquipmentDefaults? {
        guard let equip = styleEquipment[style], !equip.isEmpty else { return nil }
        return equip
    }

    /// Returns saved equipment for `style`, falling back to the template's curated defaults when unset.
    public func effectiveEquipment(for style: BreadStyleID) -> StyleEquipmentDefaults {
        if let saved = savedEquipment(for: style) {
            return saved
        }
        return BreadStyleRegistry.template(for: style).defaultEquipment
    }

    /// Applies shared room/fridge temps plus this style's saved equipment (or template defaults when `fallbackToTemplateDefaults` is true).
    public func apply(
        to context: inout BakingContext,
        for style: BreadStyleID,
        fallbackToTemplateDefaults: Bool = false
    ) {
        if !ambientTempC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            context.ambientTempC = ambientTempC
        }
        if !coldRetardTempC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            context.coldRetardTempC = coldRetardTempC
        }
        if let saved = savedEquipment(for: style) {
            if !saved.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                context.proofingVessel = saved.proofingVessel
            }
            if !saved.bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                context.bakingSetup = saved.bakingSetup
            }
        } else if fallbackToTemplateDefaults {
            let def = BreadStyleRegistry.template(for: style).defaultEquipment
            context.proofingVessel = def.proofingVessel
            context.bakingSetup = def.bakingSetup
        }
    }

    /// Returns an updated copy saving shared room/fridge temps and `style`'s equipment & optional pan/ball geometry.
    public func updating(
        from context: BakingContext,
        geometry: BatchGeometrySpec? = nil,
        for style: BreadStyleID
    ) -> KitchenDefaultsProfile {
        var copy = self
        copy.ambientTempC = context.ambientTempC
        copy.coldRetardTempC = context.coldRetardTempC
        var equip = copy.styleEquipment[style] ?? StyleEquipmentDefaults()
        equip.proofingVessel = context.proofingVessel
        equip.bakingSetup = context.bakingSetup
        if let geometry {
            equip.defaultGeometrySpec = geometry
        }
        copy.styleEquipment[style] = equip
        return copy
    }

    /// Legacy flat projection for interoperability with older APIs.
    public func legacyProjection(for style: BreadStyleID = .sourdoughBread) -> KitchenEnvironmentProfile {
        let equip = savedEquipment(for: style) ?? StyleEquipmentDefaults()
        return KitchenEnvironmentProfile(
            ambientTempC: ambientTempC,
            coldRetardTempC: coldRetardTempC,
            proofingVessel: equip.proofingVessel,
            bakingSetup: equip.bakingSetup
        )
    }
}

// MARK: - Structured AI Audit Report

public enum ViabilityRating: String, Codable, Equatable, Sendable {
    case optimal
    case viableWithTweaks = "viable_with_tweaks"
    case needsAdjustment = "needs_adjustment"
    case highRisk = "high_risk"

    public var displayLabel: String {
        switch self {
        case .optimal: return "Optimal Formula"
        case .viableWithTweaks: return "Viable with Tweaks"
        case .needsAdjustment: return "Needs Adjustment"
        case .highRisk: return "High Risk"
        }
    }
}

public struct AuditVerdict: Codable, Equatable, Sendable {
    public let summary: String
    public let viability: ViabilityRating
    public let mathChecksOut: Bool
    public let mathVerificationNote: String
    public let biggestRisk: String

    public init(
        summary: String,
        viability: ViabilityRating,
        mathChecksOut: Bool,
        mathVerificationNote: String = "",
        biggestRisk: String = ""
    ) {
        self.summary = summary
        self.viability = viability
        self.mathChecksOut = mathChecksOut
        self.mathVerificationNote = mathVerificationNote
        self.biggestRisk = biggestRisk
    }

    enum CodingKeys: String, CodingKey {
        case summary
        case viability
        case mathChecksOut = "math_checks_out"
        case mathVerificationNote = "math_verification_note"
        case biggestRisk = "biggest_risk"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.summary = try c.decode(String.self, forKey: .summary)
        self.viability = try c.decode(ViabilityRating.self, forKey: .viability)
        self.mathChecksOut = try c.decode(Bool.self, forKey: .mathChecksOut)
        self.mathVerificationNote = try c.decodeIfPresent(String.self, forKey: .mathVerificationNote) ?? ""
        self.biggestRisk = try c.decodeIfPresent(String.self, forKey: .biggestRisk) ?? ""
    }
}

public enum BenchmarkStatus: String, Codable, Equatable, Sendable {
    case onTarget = "on_target"
    case caution
    case outlier

    public var displayLabel: String {
        switch self {
        case .onTarget: return "On Target"
        case .caution: return "Watch"
        case .outlier: return "Outlier"
        }
    }
}

public struct BenchmarkComparison: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(metric)-\(submittedValue)" }

    public let metric: String
    public let submittedValue: String
    public let benchmarkRange: String
    public let referenceSource: String
    public let status: BenchmarkStatus
    public let note: String

    public init(
        metric: String,
        submittedValue: String,
        benchmarkRange: String,
        referenceSource: String,
        status: BenchmarkStatus,
        note: String = ""
    ) {
        self.metric = metric
        self.submittedValue = submittedValue
        self.benchmarkRange = benchmarkRange
        self.referenceSource = referenceSource
        self.status = status
        self.note = note
    }

    enum CodingKeys: String, CodingKey {
        case metric
        case submittedValue = "submitted_value"
        case benchmarkRange = "benchmark_range"
        case referenceSource = "reference_source"
        case status
        case note
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.metric = try c.decode(String.self, forKey: .metric)
        self.submittedValue = try c.decode(String.self, forKey: .submittedValue)
        self.benchmarkRange = try c.decode(String.self, forKey: .benchmarkRange)
        self.referenceSource = try c.decode(String.self, forKey: .referenceSource)
        self.status = try c.decode(BenchmarkStatus.self, forKey: .status)
        self.note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
    }
}

public enum RecommendationPriority: String, Codable, Equatable, Sendable {
    case high
    case medium
    case low

    public var displayLabel: String {
        switch self {
        case .high: return "HIGH PRIORITY"
        case .medium: return "MEDIUM"
        case .low: return "FINE-TUNE"
        }
    }

    public var sortRank: Int {
        switch self {
        case .high: return 0
        case .medium: return 1
        case .low: return 2
        }
    }
}

/// Optional concrete baker's-percentage adjustments that can be applied directly to BakerCalc in one click.
public struct FormulaPatch: Codable, Equatable, Sendable {
    public let summaryLabel: String?
    public let waterPercent: Double?
    public let levainPercent: Double?
    public let levainHydration: Double?
    public let prefermentType: PrefermentType?
    public let saltPercent: Double?
    public let yeastPercent: Double?
    public let fatPercent: Double?
    public let sweetenerPercent: Double?
    public let eggPercent: Double?
    public let dairyPercent: Double?

    public init(
        summaryLabel: String? = nil,
        waterPercent: Double? = nil,
        levainPercent: Double? = nil,
        levainHydration: Double? = nil,
        prefermentType: PrefermentType? = nil,
        saltPercent: Double? = nil,
        yeastPercent: Double? = nil,
        fatPercent: Double? = nil,
        sweetenerPercent: Double? = nil,
        eggPercent: Double? = nil,
        dairyPercent: Double? = nil
    ) {
        self.summaryLabel = summaryLabel
        self.waterPercent = waterPercent
        self.levainPercent = levainPercent
        self.levainHydration = levainHydration
        self.prefermentType = prefermentType
        self.saltPercent = saltPercent
        self.yeastPercent = yeastPercent
        self.fatPercent = fatPercent
        self.sweetenerPercent = sweetenerPercent
        self.eggPercent = eggPercent
        self.dairyPercent = dairyPercent
    }

    public var hasChanges: Bool {
        waterPercent != nil || levainPercent != nil || levainHydration != nil || prefermentType != nil
            || saltPercent != nil || yeastPercent != nil || fatPercent != nil || sweetenerPercent != nil
            || eggPercent != nil || dairyPercent != nil
    }

    public var autoSummary: String {
        if let label = summaryLabel?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty {
            return label
        }
        var parts: [String] = []
        if let w = waterPercent { parts.append("Hydration \(WeightRoundingMode.formatPercent(w))") }
        if let pt = prefermentType { parts.append("Preferment \(pt.shortName)") }
        if let l = levainPercent { parts.append("Preferment \(WeightRoundingMode.formatPercent(l))") }
        if let lh = levainHydration { parts.append("Pref. Hydr. \(WeightRoundingMode.formatPercent(lh))") }
        if let s = saltPercent { parts.append("Salt \(WeightRoundingMode.formatPercent(s, isMicroIngredient: true))") }
        if let y = yeastPercent { parts.append("Yeast \(WeightRoundingMode.formatPercent(y, isMicroIngredient: true))") }
        if let f = fatPercent { parts.append("Fat/Oil \(WeightRoundingMode.formatPercent(f))") }
        if let sw = sweetenerPercent { parts.append("Sweetener \(WeightRoundingMode.formatPercent(sw))") }
        if let e = eggPercent { parts.append("Eggs \(WeightRoundingMode.formatPercent(e))") }
        if let d = dairyPercent { parts.append("Dairy \(WeightRoundingMode.formatPercent(d))") }
        return parts.joined(separator: " · ")
    }

    /// Computes exact `before → after` percentage and recalculated gram diffs against `currentInput` / `currentSolved`.
    public func diffItems(
        currentInput: RecipeInput,
        currentSolved: SolvedRecipe
    ) -> [ChangeDiffItem] {
        guard hasChanges else { return [] }
        let simulatedInput = applying(to: currentInput)
        let simulatedSolved = BakerMathSolver.solve(simulatedInput)

        func fmtPctGrams(_ pct: Double?, _ grams: Double?, micro: Bool = false) -> String? {
            guard let pct else { return nil }
            let pText = WeightRoundingMode.formatPercent(pct, isMicroIngredient: micro)
            if let grams {
                let gText = WeightRoundingMode.bakeryPrecision.formatGrams(grams, isMicroIngredient: micro)
                return "\(pText) (\(gText))"
            }
            return pText
        }

        var items: [ChangeDiffItem] = []

        if let water = waterPercent {
            let curPct = currentSolved.trueHydrationPercent?.value ?? currentInput.waterPercent
            if curPct == nil || abs((curPct ?? 0) - water) > 0.04 {
                items.append(ChangeDiffItem(
                    id: "patch-water",
                    label: "Hydration",
                    before: fmtPctGrams(curPct, currentSolved.totalWater?.value),
                    after: fmtPctGrams(water, simulatedSolved.totalWater?.value) ?? WeightRoundingMode.formatPercent(water),
                    category: .formula
                ))
            }
        }

        if let pt = prefermentType, pt != currentInput.prefermentType {
            items.append(ChangeDiffItem(
                id: "patch-preferment-type",
                label: "Preferment",
                before: currentInput.prefermentType.shortName,
                after: pt.shortName,
                category: .formula
            ))
        }

        if let levain = levainPercent {
            let curPct = currentInput.prefermentType == .straightDough
                ? 0.0
                : (currentSolved.levainPercent?.value ?? currentInput.levainPercent ?? 0.0)
            if abs(curPct - levain) > 0.04 {
                let curGrams: Double? = currentInput.prefermentType == .straightDough
                    ? (currentSolved.totalFlour != nil ? 0.0 : nil)
                    : currentSolved.levainBreakdown?.totalGrams
                let newGrams: Double? = levain <= 0.0001
                    ? (simulatedSolved.totalFlour != nil ? 0.0 : nil)
                    : simulatedSolved.levainBreakdown?.totalGrams
                let prefLabel = (prefermentType ?? currentInput.prefermentType) == .straightDough
                    ? "Preferment"
                    : (prefermentType ?? currentInput.prefermentType).shortName
                items.append(ChangeDiffItem(
                    id: "patch-levain",
                    label: prefLabel,
                    before: fmtPctGrams(curPct, curGrams),
                    after: fmtPctGrams(levain, newGrams) ?? WeightRoundingMode.formatPercent(levain),
                    category: .formula
                ))
            }
        }

        if let lh = levainHydration, abs(currentInput.levainHydration - lh) > 0.04 {
            items.append(ChangeDiffItem(
                id: "patch-levain-hydration",
                label: "Pref. Hydr.",
                before: WeightRoundingMode.formatPercent(currentInput.levainHydration),
                after: WeightRoundingMode.formatPercent(lh),
                category: .formula
            ))
        }

        if let salt = saltPercent {
            let curPct = currentSolved.saltPercent?.value ?? currentInput.saltPercent ?? 0.0
            if abs(curPct - salt) > 0.005 {
                items.append(ChangeDiffItem(
                    id: "patch-salt",
                    label: "Salt",
                    before: fmtPctGrams(curPct, currentSolved.saltGrams?.value, micro: true),
                    after: fmtPctGrams(salt, simulatedSolved.saltGrams?.value, micro: true) ?? WeightRoundingMode.formatPercent(salt, isMicroIngredient: true),
                    category: .formula
                ))
            }
        }

        if let yeast = yeastPercent {
            let curPct = currentSolved.yeastPercent?.value ?? currentInput.yeastPercent ?? 0.0
            if abs(curPct - yeast) > 0.004 {
                items.append(ChangeDiffItem(
                    id: "patch-yeast",
                    label: "Yeast (\(currentInput.yeastType.shortName))",
                    before: fmtPctGrams(curPct, currentSolved.yeastGrams?.value, micro: true),
                    after: fmtPctGrams(yeast, simulatedSolved.yeastGrams?.value, micro: true) ?? WeightRoundingMode.formatPercent(yeast, isMicroIngredient: true),
                    category: .formula
                ))
            }
        }

        if let fat = fatPercent {
            let curPct = currentSolved.fatPercent?.value ?? currentInput.fatPercent ?? 0.0
            if abs(curPct - fat) > 0.04 {
                items.append(ChangeDiffItem(
                    id: "patch-fat",
                    label: currentInput.fatKind.shortName,
                    before: fmtPctGrams(curPct, currentSolved.fatGrams?.value),
                    after: fmtPctGrams(fat, simulatedSolved.fatGrams?.value) ?? WeightRoundingMode.formatPercent(fat),
                    category: .formula
                ))
            }
        }

        if let sweet = sweetenerPercent {
            let curPct = currentSolved.sweetenerPercent?.value ?? currentInput.sweetenerPercent ?? 0.0
            let isMicro = currentInput.sweetenerKind.isMicroIngredient
            if abs(curPct - sweet) > (isMicro ? 0.005 : 0.04) {
                items.append(ChangeDiffItem(
                    id: "patch-sweetener",
                    label: currentInput.sweetenerKind.shortName,
                    before: fmtPctGrams(curPct, currentSolved.sweetenerGrams?.value, micro: isMicro),
                    after: fmtPctGrams(sweet, simulatedSolved.sweetenerGrams?.value, micro: isMicro) ?? WeightRoundingMode.formatPercent(sweet, isMicroIngredient: isMicro),
                    category: .formula
                ))
            }
        }

        if let eggs = eggPercent {
            let curPct = currentSolved.eggPercent?.value ?? currentInput.eggPercent ?? 0.0
            if abs(curPct - eggs) > 0.04 {
                items.append(ChangeDiffItem(
                    id: "patch-eggs",
                    label: currentInput.eggKind.shortName,
                    before: fmtPctGrams(curPct, currentSolved.eggGrams?.value),
                    after: fmtPctGrams(eggs, simulatedSolved.eggGrams?.value) ?? WeightRoundingMode.formatPercent(eggs),
                    category: .formula
                ))
            }
        }

        if let dairy = dairyPercent {
            let curPct = currentSolved.dairyPercent?.value ?? currentInput.dairyPercent ?? 0.0
            if abs(curPct - dairy) > 0.04 {
                items.append(ChangeDiffItem(
                    id: "patch-dairy",
                    label: currentInput.dairyKind.shortName,
                    before: fmtPctGrams(curPct, currentSolved.dairyGrams?.value),
                    after: fmtPctGrams(dairy, simulatedSolved.dairyGrams?.value) ?? WeightRoundingMode.formatPercent(dairy),
                    category: .formula
                ))
            }
        }

        return items
    }

    enum CodingKeys: String, CodingKey {
        case summaryLabel = "summary_label"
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
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.summaryLabel = try c.decodeIfPresent(String.self, forKey: .summaryLabel)
        self.waterPercent = try c.decodeIfPresent(Double.self, forKey: .waterPercent)
        self.levainPercent = try c.decodeIfPresent(Double.self, forKey: .levainPercent)
        self.levainHydration = try c.decodeIfPresent(Double.self, forKey: .levainHydration)
        if let rawPref = try c.decodeIfPresent(String.self, forKey: .prefermentType) {
            self.prefermentType = PrefermentType.parse(rawPref)
        } else {
            self.prefermentType = nil
        }
        self.saltPercent = try c.decodeIfPresent(Double.self, forKey: .saltPercent)
        self.yeastPercent = try c.decodeIfPresent(Double.self, forKey: .yeastPercent)
        self.fatPercent = try c.decodeIfPresent(Double.self, forKey: .fatPercent)
        self.sweetenerPercent = try c.decodeIfPresent(Double.self, forKey: .sweetenerPercent)
        self.eggPercent = try c.decodeIfPresent(Double.self, forKey: .eggPercent)
        self.dairyPercent = try c.decodeIfPresent(Double.self, forKey: .dairyPercent)
    }
}

public struct AuditRecommendation: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(priority.rawValue)-\(category)-\(title)" }

    public let priority: RecommendationPriority
    public let category: String
    public let title: String
    public let whyItMatters: String
    public let actionableAlternative: String
    public let formulaPatch: FormulaPatch?

    public init(
        priority: RecommendationPriority,
        category: String,
        title: String,
        whyItMatters: String,
        actionableAlternative: String,
        formulaPatch: FormulaPatch? = nil
    ) {
        self.priority = priority
        self.category = category
        self.title = title
        self.whyItMatters = whyItMatters
        self.actionableAlternative = actionableAlternative
        self.formulaPatch = formulaPatch
    }

    enum CodingKeys: String, CodingKey {
        case priority
        case category
        case title
        case whyItMatters = "why_it_matters"
        case actionableAlternative = "actionable_alternative"
        case formulaPatch = "formula_patch"
    }
}

public struct MissingVariableAssumption: Codable, Equatable, Identifiable, Sendable {
    public var id: String { variable }

    public let variable: String
    public let assumedValue: String
    public let impactIfDifferent: String

    public init(variable: String, assumedValue: String, impactIfDifferent: String) {
        self.variable = variable
        self.assumedValue = assumedValue
        self.impactIfDifferent = impactIfDifferent
    }

    enum CodingKeys: String, CodingKey {
        case variable
        case assumedValue = "assumed_value"
        case impactIfDifferent = "impact_if_different"
    }
}

/// A single formal baking step/phase in revised baker's notes (e.g., Autolyse, Mix, Bulk Fermentation, Bake).
public struct BakingProcessStep: Codable, Equatable, Identifiable, Sendable {
    public var id: String { "\(phase)-\(instruction)" }

    public let phase: String
    public let instruction: String

    public init(phase: String, instruction: String) {
        self.phase = phase
        self.instruction = instruction
    }

    /// Formats ordered baking steps into clean, numbered multi-line plain text
    /// suitable for Baker's Notes, recipe saving, and A5 bench-sheet printing.
    public static func formatAsPlainText(_ steps: [BakingProcessStep]) -> String {
        let cleaned: [(phase: String, instruction: String)] = steps.compactMap { step in
            let p = cleanPhaseTitle(step.phase)
            let inst = cleanInstruction(step.instruction)
            guard !inst.isEmpty else { return nil }
            return (p, inst)
        }
        guard !cleaned.isEmpty else { return "" }
        return cleaned.enumerated().map { idx, item in
            if item.phase.isEmpty {
                return "\(idx + 1). \(item.instruction)"
            }
            return "\(idx + 1). \(item.phase): \(item.instruction)"
        }.joined(separator: "\n")
    }

    /// Formats ordered baking steps as numbered Markdown items with bold phase titles.
    public static func formatAsMarkdown(_ steps: [BakingProcessStep]) -> String {
        let cleaned: [(phase: String, instruction: String)] = steps.compactMap { step in
            let p = cleanPhaseTitle(step.phase)
            let inst = cleanInstruction(step.instruction)
            guard !inst.isEmpty else { return nil }
            return (p, inst)
        }
        guard !cleaned.isEmpty else { return "" }
        return cleaned.enumerated().map { idx, item in
            if item.phase.isEmpty {
                return "\(idx + 1). \(item.instruction)"
            }
            return "\(idx + 1). **\(item.phase):** \(item.instruction)"
        }.joined(separator: "\n")
    }

    /// Attempts to parse numbered/structured phase lines (e.g. `1. Autolyse: ...` or `- **Mix:** ...`)
    /// from plain-text baker's notes. Returns `nil` for ordinary free-form prose paragraphs.
    public static func parse(from rawNotes: String) -> [BakingProcessStep]? {
        let lines = rawNotes
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard lines.count >= 2 else { return nil }

        var parsed: [BakingProcessStep] = []
        var phaseMatchedCount = 0

        for line in lines {
            // Strip leading numbering ("1. ", "1) ") or bullets ("- ", "• ", "* ")
            var body = line
            if let range = body.range(of: #"^(?:\d+[\.\)]\s+|[-•*]\s+)"#, options: .regularExpression) {
                body = String(body[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            } else {
                // Non-list line -> not a structured step list
                return nil
            }

            // Strip surrounding Markdown bold markers around the phase label if present
            body = body.replacingOccurrences(of: "**", with: "")

            if let colonIndex = body.firstIndex(of: ":") {
                let rawPhase = String(body[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
                let rawInstruction = String(body[body.index(after: colonIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawPhase.isEmpty && rawPhase.count <= 42 && !rawInstruction.isEmpty {
                    phaseMatchedCount += 1
                    parsed.append(BakingProcessStep(phase: rawPhase, instruction: rawInstruction))
                    continue
                }
            }

            if !body.isEmpty {
                parsed.append(BakingProcessStep(phase: "", instruction: body))
            }
        }

        // Treat as structured formal baking phases only when at least 2 lines have explicit "Phase: instruction"
        guard parsed.count >= 2, phaseMatchedCount >= 2 else { return nil }
        return parsed
    }

    private static func cleanPhaseTitle(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.replacingOccurrences(of: "**", with: "")
        if let range = s.range(of: #"^\d+[\.\)]\s*"#, options: .regularExpression) {
            s = String(s[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while s.hasSuffix(":") {
            s.removeLast()
            s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s
    }

    private static func cleanInstruction(_ raw: String) -> String {
        raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "\n", with: " ")
    }
}

/// Complete structured recipe audit report matching the 5 output sections of `system-prompt.md`.
public struct RecipeAuditReport: Codable, Equatable, Sendable {
    public let verdict: AuditVerdict
    public let benchmarks: [BenchmarkComparison]
    public let recommendations: [AuditRecommendation]
    public let missingVariables: [MissingVariableAssumption]
    public let revisedBakingSteps: [BakingProcessStep]?
    public let revisedBakersNotes: String?

    public init(
        verdict: AuditVerdict,
        benchmarks: [BenchmarkComparison],
        recommendations: [AuditRecommendation],
        missingVariables: [MissingVariableAssumption] = [],
        revisedBakingSteps: [BakingProcessStep]? = nil,
        revisedBakersNotes: String? = nil
    ) {
        self.verdict = verdict
        self.benchmarks = benchmarks
        self.recommendations = recommendations
        self.missingVariables = missingVariables
        self.revisedBakingSteps = revisedBakingSteps
        self.revisedBakersNotes = revisedBakersNotes
    }

    enum CodingKeys: String, CodingKey {
        case verdict
        case benchmarks
        case recommendations
        case missingVariables = "missing_variables"
        case revisedBakingSteps = "revised_baking_steps"
        case revisedBakersNotes = "revised_bakers_notes"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.verdict = try container.decode(AuditVerdict.self, forKey: .verdict)
        self.benchmarks = try container.decode([BenchmarkComparison].self, forKey: .benchmarks)
        self.recommendations = try container.decode([AuditRecommendation].self, forKey: .recommendations)
        self.missingVariables = try container.decodeIfPresent([MissingVariableAssumption].self, forKey: .missingVariables) ?? []
        self.revisedBakingSteps = try container.decodeIfPresent([BakingProcessStep].self, forKey: .revisedBakingSteps)
        self.revisedBakersNotes = try container.decodeIfPresent(String.self, forKey: .revisedBakersNotes)
    }

    public var sortedRecommendations: [AuditRecommendation] {
        recommendations.sorted { $0.priority.sortRank < $1.priority.sortRank }
    }

    /// Structured formal baking steps, sourced from `revisedBakingSteps` or parsed from `revisedBakersNotes`.
    public var effectiveBakingSteps: [BakingProcessStep]? {
        if let steps = revisedBakingSteps?.filter({ !$0.instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
           !steps.isEmpty {
            return steps
        }
        if let raw = revisedBakersNotes?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return BakingProcessStep.parse(from: raw)
        }
        return nil
    }

    /// Clean, ready-to-use Baker's Notes text formatted in distinct numbered baking phases whenever available.
    public var formattedRevisedBakersNotes: String? {
        if let steps = effectiveBakingSteps {
            let formatted = BakingProcessStep.formatAsPlainText(steps)
            return formatted.isEmpty ? nil : formatted
        }
        if let raw = revisedBakersNotes?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            return raw
        }
        return nil
    }

    /// Exports the structured report to concise, shareable Markdown.
    public func toMarkdown(recipeName: String) -> String {
        var lines: [String] = []
        lines.append("# AI Recipe Check: \(recipeName.isEmpty ? "Untitled Formula" : recipeName)")
        lines.append("")
        lines.append("## Verdict — \(verdict.viability.displayLabel)")
        lines.append(verdict.summary)
        let trimmedRisk = verdict.biggestRisk.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedMathNote = verdict.mathVerificationNote.trimmingCharacters(in: .whitespacesAndNewlines)
        if !verdict.mathChecksOut {
            let suffix = trimmedMathNote.isEmpty ? "" : " — \(trimmedMathNote)"
            lines.append("- **Math Discrepancy:** Flagged\(suffix)")
        }
        if !trimmedRisk.isEmpty && trimmedRisk.lowercased() != "none" {
            lines.append("- **Watch:** \(trimmedRisk)")
        }
        lines.append("")

        if !benchmarks.isEmpty {
            lines.append("## Benchmarks")
            lines.append("| Metric | Yours | Target | Status | Note |")
            lines.append("| :--- | :--- | :--- | :--- | :--- |")
            for row in benchmarks {
                let noteCell = row.status == .onTarget ? "—" : (row.note.isEmpty ? "—" : row.note)
                lines.append("| \(row.metric) | \(row.submittedValue) | \(row.benchmarkRange) (\(row.referenceSource)) | \(row.status.displayLabel) | \(noteCell) |")
            }
            lines.append("")
        }

        if !recommendations.isEmpty {
            lines.append("## Conclusions")
            for rec in sortedRecommendations {
                let patchTag = rec.formulaPatch.flatMap { $0.hasChanges ? " · `\($0.autoSummary)`" : nil } ?? ""
                lines.append("- **[\(rec.priority.displayLabel)] \(rec.title)**\(patchTag) — \(rec.whyItMatters) \(rec.actionableAlternative)")
            }
            lines.append("")
        }

        if let steps = effectiveBakingSteps {
            lines.append("## Revised Baker's Notes")
            lines.append(BakingProcessStep.formatAsMarkdown(steps))
            lines.append("")
        } else if let notes = revisedBakersNotes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
            lines.append("## Revised Baker's Notes")
            lines.append(notes)
            lines.append("")
        }

        return lines.joined(separator: "\n")
    }

    /// Compact summary Markdown (~350-550 tokens) for seeding cross-model follow-up Q&A
    /// without re-prefilling raw JSON schemas or verbose benchmark prose.
    public func toCompactSummaryMarkdown(recipeName: String) -> String {
        var lines: [String] = [
            "Audit (\(recipeName.isEmpty ? "Recipe" : recipeName)) — \(verdict.viability.displayLabel): \(verdict.summary)",
            "Biggest risk: \(verdict.biggestRisk)"
        ]
        let topRecs = sortedRecommendations.prefix(5)
        if !topRecs.isEmpty {
            lines.append("Recommendations:")
            for rec in topRecs {
                let patchNote = rec.formulaPatch.flatMap { $0.hasChanges ? " [\($0.autoSummary)]" : nil } ?? ""
                lines.append("- [\(rec.priority.rawValue)] \(rec.title): \(rec.actionableAlternative)\(patchNote)")
            }
        }
        if let steps = effectiveBakingSteps, !steps.isEmpty {
            lines.append("Revised Steps:\n" + BakingProcessStep.formatAsPlainText(steps))
        }
        return lines.joined(separator: "\n")
    }

    /// JSON Schema for Gemini Interactions API `response_format` structured output (ultra-dense, zero-bloat).
    public static var jsonSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "verdict": [
                    "type": "object",
                    "properties": [
                        "summary": [
                            "type": "string",
                            "description": "1-2 decisive, authoritative sentences (<=30 words). Deliver the bottom-line diagnosis with zero hedging or arithmetic echo."
                        ],
                        "viability": [
                            "type": "string",
                            "enum": ["optimal", "viable_with_tweaks", "needs_adjustment", "high_risk"]
                        ],
                        "math_checks_out": ["type": "boolean"],
                        "biggest_risk": [
                            "type": "string",
                            "description": "Primary technical failure mode or bench cue in <=14 words; empty string \"\" when optimal with no risk."
                        ]
                    ],
                    "required": ["summary", "viability", "math_checks_out", "biggest_risk"]
                ],
                "benchmarks": [
                    "type": "array",
                    "description": "5-6 benchmark rows (Hydration, Preferment/PFF or Yeast, Salt, Batch Scale, Bulk, Cold Retard).",
                    "items": [
                        "type": "object",
                        "properties": [
                            "metric": ["type": "string"],
                            "submitted_value": ["type": "string"],
                            "benchmark_range": ["type": "string"],
                            "reference_source": ["type": "string"],
                            "status": ["type": "string", "enum": ["on_target", "caution", "outlier"]],
                            "note": [
                                "type": "string",
                                "description": "Empty string \"\" when status is on_target. Max 8-word diagnostic tag ONLY when status is caution or outlier."
                            ]
                        ],
                        "required": ["metric", "submitted_value", "benchmark_range", "reference_source", "status", "note"]
                    ]
                ],
                "recommendations": [
                    "type": "array",
                    "description": "0-4 dense conclusions ordered highest impact first. Return [] when optimal or converged within style & flour deadbands — NEVER invent marginal or stylistic tweaks.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "priority": ["type": "string", "enum": ["high", "medium", "low"]],
                            "category": ["type": "string"],
                            "title": [
                                "type": "string",
                                "description": "Direct imperative conclusion with target metric in <=8 words (e.g. 'Drop hydration to 71% (710 g)')."
                            ],
                            "why_it_matters": [
                                "type": "string",
                                "description": "Single causal dough-physics or fermentation-kinetics clause in <=15 words. Zero preamble or hedging."
                            ],
                            "actionable_alternative": [
                                "type": "string",
                                "description": "Single concrete directive in <=18 words with exact metric weights (g), °C, durations, and % rise targets."
                            ],
                            "formula_patch": [
                                "type": ["object", "null"],
                                "description": "Only when changing BakerCalc formula percentages; include ONLY changed keys. Null otherwise.",
                                "properties": [
                                    "summary_label": ["type": ["string", "null"]],
                                    "water_percent": ["type": ["number", "null"]],
                                    "levain_percent": ["type": ["number", "null"]],
                                    "levain_hydration": ["type": ["number", "null"]],
                                    "preferment_type": ["type": ["string", "null"], "enum": ["none", "sourdough_levain", "poolish", "biga", "pate_fermentee", "rye_sauerteig", NSNull()]],
                                    "salt_percent": ["type": ["number", "null"]],
                                    "yeast_percent": ["type": ["number", "null"]],
                                    "fat_percent": ["type": ["number", "null"]],
                                    "sweetener_percent": ["type": ["number", "null"]],
                                    "egg_percent": ["type": ["number", "null"]],
                                    "dairy_percent": ["type": ["number", "null"]]
                                ]
                            ]
                        ],
                        "required": ["priority", "category", "title", "why_it_matters", "actionable_alternative", "formula_patch"]
                    ]
                ],
                "revised_baking_steps": [
                    "type": ["array", "null"],
                    "description": "4-7 concise formal baking phases (1 crisp bench-sheet sentence each) ONLY when substantive process updates are needed, or null if current Baker's Notes already align.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "phase": [
                                "type": "string",
                                "description": "Clean phase title without numbering/colon (e.g. Autolyse, Mix, Bulk Fermentation, Bake)."
                            ],
                            "instruction": [
                                "type": "string",
                                "description": "1 crisp bench-ready sentence with metric weights (g), °C, % volume-rise targets, and timing."
                            ]
                        ],
                        "required": ["phase", "instruction"]
                    ]
                ]
            ],
            "required": ["verdict", "benchmarks", "recommendations", "revised_baking_steps"]
        ]
    }
}

/// Minimal targeted patch emitted by Stage 3 consistency refinement so BakerCalc updates only
/// the flagged sections instead of regenerating the entire `RecipeAuditReport` JSON.
public struct RecipeAuditRefinementPatch: Codable, Equatable, Sendable {
    public let verdictSummary: String?
    public let revisedBakingSteps: [BakingProcessStep]?

    public init(verdictSummary: String? = nil, revisedBakingSteps: [BakingProcessStep]? = nil) {
        self.verdictSummary = verdictSummary
        self.revisedBakingSteps = revisedBakingSteps
    }

    enum CodingKeys: String, CodingKey {
        case verdictSummary = "verdict_summary"
        case revisedBakingSteps = "revised_baking_steps"
    }

    /// Merges patched fields into the verified Stage 1 report while preserving math, benchmarks, and recommendations.
    public func applying(to report: RecipeAuditReport) -> RecipeAuditReport {
        let updatedSummary = verdictSummary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let mergedVerdict = AuditVerdict(
            summary: (updatedSummary?.isEmpty == false) ? updatedSummary! : report.verdict.summary,
            viability: report.verdict.viability,
            mathChecksOut: report.verdict.mathChecksOut,
            mathVerificationNote: report.verdict.mathVerificationNote,
            biggestRisk: report.verdict.biggestRisk
        )
        let mergedSteps = (revisedBakingSteps?.isEmpty == false) ? revisedBakingSteps : report.revisedBakingSteps
        return RecipeAuditReport(
            verdict: mergedVerdict,
            benchmarks: report.benchmarks,
            recommendations: report.recommendations,
            missingVariables: report.missingVariables,
            revisedBakingSteps: mergedSteps,
            revisedBakersNotes: report.revisedBakersNotes
        )
    }

    public static func jsonSchema(includeVerdictSummary: Bool, includeRevisedSteps: Bool) -> [String: Any] {
        var props: [String: Any] = [:]
        var required: [String] = []
        if includeVerdictSummary {
            props["verdict_summary"] = [
                "type": "string",
                "description": "Updated 1-2 decisive, authoritative sentences (<=30 words) directly answering the baker's specific questions."
            ]
            required.append("verdict_summary")
        }
        if includeRevisedSteps {
            props["revised_baking_steps"] = [
                "type": "array",
                "description": "Updated 4-7 ordered formal baking phases reflecting every high-priority recommendation.",
                "items": [
                    "type": "object",
                    "properties": [
                        "phase": ["type": "string"],
                        "instruction": ["type": "string"]
                    ],
                    "required": ["phase", "instruction"]
                ]
            ]
            required.append("revised_baking_steps")
        }
        return [
            "type": "object",
            "properties": props,
            "required": required
        ]
    }
}

// MARK: - Usage & Interaction Metadata

public struct AuditUsageStats: Equatable, Sendable {
    public let inputTokens: Int
    public let outputTokens: Int
    public let thoughtTokens: Int
    public let cachedTokens: Int
    public let toolUseTokens: Int
    public let totalTokens: Int

    public init(
        inputTokens: Int,
        outputTokens: Int,
        thoughtTokens: Int,
        totalTokens: Int,
        cachedTokens: Int = 0,
        toolUseTokens: Int = 0
    ) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.thoughtTokens = thoughtTokens
        self.cachedTokens = cachedTokens
        self.toolUseTokens = toolUseTokens
        self.totalTokens = totalTokens
    }

    /// Uncached input tokens billed at the standard input rate.
    public var uncachedInputTokens: Int {
        max(0, inputTokens - cachedTokens)
    }

    /// Compact human-readable token summary (e.g., `"4,120 tok (1,800 cached)"`).
    public var compactSummary: String {
        let base = "\(Self.formatInt(totalTokens)) tok"
        var badges: [String] = []
        if cachedTokens > 0 {
            badges.append("\(Self.formatInt(cachedTokens)) cached")
        }
        if toolUseTokens > 0 {
            badges.append("\(Self.formatInt(toolUseTokens)) tools")
        }
        return badges.isEmpty ? base : "\(base) (\(badges.joined(separator: " · ")))"
    }

    /// Multi-metric breakdown suitable for tooltips and diagnostics.
    public var detailedBreakdown: String {
        var parts: [String] = ["Input: \(Self.formatInt(inputTokens))"]
        if cachedTokens > 0 {
            let pct = inputTokens > 0 ? Int((Double(cachedTokens) / Double(inputTokens) * 100.0).rounded()) : 0
            parts.append("Cached: \(Self.formatInt(cachedTokens)) (\(pct)%)")
        }
        if toolUseTokens > 0 {
            parts.append("Tool input: \(Self.formatInt(toolUseTokens))")
        }
        if thoughtTokens > 0 {
            parts.append("Thinking: \(Self.formatInt(thoughtTokens))")
        }
        parts.append("Output: \(Self.formatInt(outputTokens))")
        parts.append("Total: \(Self.formatInt(totalTokens))")
        return parts.joined(separator: " · ")
    }

    /// Estimates Standard Paid Tier USD cost for this usage record on the given Gemini model code.
    public func estimatedCostUSD(forModelCode modelCode: String) -> Double {
        let rates: (input: Double, output: Double, cached: Double)
        switch modelCode {
        case GeminiAuditModel.carbon.rawValue:
            rates = (4.00, 20.00, 0.20)
        case GeminiAuditModel.neon.rawValue:
            rates = (3.00, 15.00, 0.15)
        case GeminiAuditModel.helium.rawValue, "gemini-4-hydrogen":
            rates = (1.50, 7.50, 0.075)
        case GeminiSpecializedModel.flashLite:
            rates = (0.30, 2.50, 0.03)
        case GeminiSpecializedModel.decision2, GeminiSpecializedModel.decision1:
            rates = (0.10, 0.00, 0.10)
        default:
            rates = (1.50, 7.50, 0.075)
        }

        let billableUncachedIn = Double(uncachedInputTokens + toolUseTokens)
        let billableCachedIn = Double(cachedTokens)
        let billableOut = Double(outputTokens + thoughtTokens)
        return (billableUncachedIn * rates.input + billableCachedIn * rates.cached + billableOut * rates.output) / 1_000_000.0
    }

    public static func formatCostUSD(_ usd: Double) -> String {
        if usd < 0.0005 {
            return "<$0.001"
        } else if usd < 0.01 {
            return String(format: "$%.4f", usd)
        } else {
            return String(format: "$%.3f", usd)
        }
    }

    private static func formatInt(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = ","
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}

public struct RecipeAuditResult: Equatable, Sendable {
    public let interactionId: String
    public let status: String
    public let model: GeminiAuditModel
    public let report: RecipeAuditReport
    public let thoughtSummary: String?
    public let usage: AuditUsageStats?
    public let elapsedSeconds: Double
    public let modelTrace: WorkflowModelTrace
    public let wasRefinedForConsistency: Bool
    public let convergenceOutcome: AuditConvergenceOutcome?

    public var isCompleted: Bool {
        status == "completed" && !interactionId.isEmpty
    }

    public var isConvergedOptimal: Bool {
        report.verdict.viability == .optimal && report.recommendations.isEmpty
    }

    public init(
        interactionId: String,
        status: String = "completed",
        model: GeminiAuditModel,
        report: RecipeAuditReport,
        thoughtSummary: String?,
        usage: AuditUsageStats?,
        elapsedSeconds: Double,
        modelTrace: WorkflowModelTrace? = nil,
        wasRefinedForConsistency: Bool = false,
        convergenceOutcome: AuditConvergenceOutcome? = nil
    ) {
        self.interactionId = interactionId
        self.status = status
        self.model = model
        self.report = report
        self.thoughtSummary = thoughtSummary
        self.usage = usage
        self.elapsedSeconds = elapsedSeconds
        self.modelTrace = modelTrace ?? WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Audit", modelName: model.displayName, modelCode: model.rawValue)
        ])
        self.wasRefinedForConsistency = wasRefinedForConsistency
        self.convergenceOutcome = convergenceOutcome
    }
}

public struct FollowUpResult: Equatable, Sendable {
    public let interactionId: String
    public let status: String
    public let text: String
    public let thoughtSummary: String?
    public let usage: AuditUsageStats?
    public let model: GeminiAuditModel?

    public var isCompleted: Bool {
        status == "completed" && !interactionId.isEmpty
    }

    public init(
        interactionId: String,
        status: String = "completed",
        text: String,
        thoughtSummary: String?,
        usage: AuditUsageStats?,
        model: GeminiAuditModel? = nil
    ) {
        self.interactionId = interactionId
        self.status = status
        self.text = text
        self.thoughtSummary = thoughtSummary
        self.usage = usage
        self.model = model
    }
}
