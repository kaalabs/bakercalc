import Foundation

/// Whether flour & water gram inputs represent the Overall (Total) formula
/// or the Final Mix (Net) weights added to the mixing bowl alongside the levain.
public enum InputBasis: String, CaseIterable, Identifiable, Codable, Sendable {
    case totalFormula = "Total Formula"
    case netMix = "Final Mix (Net)"

    public var id: String { rawValue }

    public var subtitle: String {
        switch self {
        case .totalFormula:
            return "Flour & water inputs include levain's flour & water (SFBI / Master Formula)"
        case .netMix:
            return "Flour & water inputs are bowl weights added alongside the levain"
        }
    }
}

/// Professional yeast types using the standard 1 : 1.25 : 3 conversion ratio.
public enum YeastType: String, CaseIterable, Identifiable, Codable, Sendable {
    case instantDry = "Instant Dry (IDY)"
    case activeDry = "Active Dry (ADY)"
    case fresh = "Fresh / Compressed"

    public var id: String { rawValue }

    public var shortName: String {
        switch self {
        case .instantDry: return "Instant"
        case .activeDry: return "Active Dry"
        case .fresh: return "Fresh"
        }
    }

    /// Conversion factor relative to Instant Dry Yeast = 1.0.
    public var factorFromInstant: Double {
        switch self {
        case .instantDry: return 1.0
        case .activeDry: return 1.25
        case .fresh: return 3.0
        }
    }

    /// Standard professional baker's percentage range (for advisory checks).
    public var typicalRange: ClosedRange<Double> {
        switch self {
        case .instantDry: return 0.1...1.5
        case .activeDry: return 0.15...1.9
        case .fresh: return 0.3...4.5
        }
    }

    public var recommendedRangeDescription: String {
        switch self {
        case .instantDry: return "0.2% – 1.0%"
        case .activeDry: return "0.3% – 1.2%"
        case .fresh: return "0.6% – 3.0%"
        }
    }

    /// Convert a weight (or percentage) from this yeast type to another yeast type.
    public func convert(_ amount: Double, to target: YeastType) -> Double {
        let instantEquivalent = amount / factorFromInstant
        return instantEquivalent * target.factorFromInstant
    }
}

/// Rounding precision for displaying gram weights on recipe sheets.
public enum WeightRoundingMode: String, CaseIterable, Identifiable, Sendable {
    case bakeryPrecision = "0.1 g (Precise)"
    case wholeGrams = "Whole Grams"

    public var id: String { rawValue }

    public func formatGrams(_ value: Double, isMicroIngredient: Bool = false) -> String {
        let cleaned = abs(value) < 0.0005 ? 0.0 : value
        if isMicroIngredient {
            if cleaned > 0 && cleaned < 10 {
                return String(format: "%.2f g", cleaned)
            }
            return String(format: "%.1f g", cleaned)
        }
        switch self {
        case .bakeryPrecision:
            if abs(cleaned.rounded() - cleaned) < 0.05 {
                return String(format: "%.0f g", cleaned)
            }
            return String(format: "%.1f g", cleaned)
        case .wholeGrams:
            return String(format: "%.0f g", cleaned.rounded())
        }
    }

    public static func formatPercent(_ value: Double, isMicroIngredient: Bool = false) -> String {
        let cleaned = abs(value) < 0.0005 ? 0.0 : value
        if isMicroIngredient {
            if cleaned > 0 && cleaned < 1 {
                return String(format: "%.2f%%", cleaned)
            }
            return String(format: "%.1f%%", cleaned)
        }
        if abs(cleaned.rounded() - cleaned) < 0.05 {
            return String(format: "%.0f%%", cleaned)
        }
        return String(format: "%.1f%%", cleaned)
    }
}

/// How two ISO A5 portrait templates are imposed onto a single ISO A4 landscape print sheet.
public enum PrintSheetLayout: String, CaseIterable, Identifiable, Sendable {
    case recipeAndBenchLog = "A5 Recipe + Bench Log"
    case twoUpCopies = "2× A5 Copies"
    case singleLeftHalf = "1× A5 (Left Half)"

    public var id: String { rawValue }
}

/// Raw optional inputs supplied by the baker. Any nil field will be calculated if mathematically determined.
public struct RecipeInput: Codable, Equatable, Sendable {
    public var inputBasis: InputBasis
    public var flourGrams: Double?
    public var waterGrams: Double?
    public var waterPercent: Double?
    public var yeastGrams: Double?
    public var yeastPercent: Double?
    public var yeastType: YeastType
    public var levainGrams: Double?
    public var levainPercent: Double?
    public var levainHydration: Double
    public var saltGrams: Double?
    public var saltPercent: Double?
    public var targetDoughWeight: Double?

    public init(
        inputBasis: InputBasis = .totalFormula,
        flourGrams: Double? = nil,
        waterGrams: Double? = nil,
        waterPercent: Double? = nil,
        yeastGrams: Double? = nil,
        yeastPercent: Double? = nil,
        yeastType: YeastType = .instantDry,
        levainGrams: Double? = nil,
        levainPercent: Double? = nil,
        levainHydration: Double = 100.0,
        saltGrams: Double? = nil,
        saltPercent: Double? = nil,
        targetDoughWeight: Double? = nil
    ) {
        self.inputBasis = inputBasis
        self.flourGrams = flourGrams
        self.waterGrams = waterGrams
        self.waterPercent = waterPercent
        self.yeastGrams = yeastGrams
        self.yeastPercent = yeastPercent
        self.yeastType = yeastType
        self.levainGrams = levainGrams
        self.levainPercent = levainPercent
        self.levainHydration = levainHydration
        self.saltGrams = saltGrams
        self.saltPercent = saltPercent
        self.targetDoughWeight = targetDoughWeight
    }
}

/// Tracks whether a solved quantity came directly from the user, was calculated, or defaulted to zero.
public enum ValueOrigin: Equatable, Sendable {
    case userInput
    case calculated
    case defaultZero
}

/// A solved scalar quantity with its provenance.
public struct SolvedValue: Equatable, Sendable {
    public let value: Double
    public let origin: ValueOrigin

    public init(_ value: Double, origin: ValueOrigin) {
        self.value = value
        self.origin = origin
    }
}

/// Decomposed flour & water inside the levain/preferment.
public struct LevainBreakdown: Equatable, Sendable {
    public let totalGrams: Double
    public let flourGrams: Double
    public let waterGrams: Double
    public let hydrationPercent: Double
    /// Levain weight as % of Total Flour (inoculation % by weight).
    public let levainPercent: Double
    /// Pre-Fermented Flour % (SFBI / Hamelman standard: Levain Flour / Total Flour * 100).
    public let prefermentedFlourPercent: Double

    public init(
        totalGrams: Double,
        flourGrams: Double,
        waterGrams: Double,
        hydrationPercent: Double,
        levainPercent: Double,
        prefermentedFlourPercent: Double
    ) {
        self.totalGrams = totalGrams
        self.flourGrams = flourGrams
        self.waterGrams = waterGrams
        self.hydrationPercent = hydrationPercent
        self.levainPercent = levainPercent
        self.prefermentedFlourPercent = prefermentedFlourPercent
    }
}

public enum IssueSeverity: Equatable, Sendable {
    case error
    case warning
    case info
}

public struct ValidationIssue: Identifiable, Equatable, Sendable {
    public let id: String
    public let severity: IssueSeverity
    public let title: String
    public let detail: String

    public init(id: String = UUID().uuidString, severity: IssueSeverity, title: String, detail: String) {
        self.id = id
        self.severity = severity
        self.title = title
        self.detail = detail
    }
}

public enum SolveStatus: Equatable, Sendable {
    /// All weights and baker's percentages are solved cleanly with no conflicts.
    case solved
    /// Baker's percentages are known, but no gram weight anchor was entered to scale the batch.
    case needsWeightAnchor
    /// Not enough information yet to solve the full recipe.
    case incomplete
    /// Conflicting or physically impossible constraints (e.g., negative net water or contradictory inputs).
    case invalid
}

/// Full output of the baker's math solver.
public struct SolvedRecipe: Equatable, Sendable {
    public let status: SolveStatus
    public let inputBasis: InputBasis
    public let yeastType: YeastType

    // Total Formula (Master Formula, Total Flour = 100%)
    public let totalFlour: SolvedValue?
    public let totalWater: SolvedValue?
    public let trueHydrationPercent: SolvedValue?

    // Net / Final Mix Dosages (after distributing levain's flour & water)
    public let netFlour: SolvedValue?
    public let netWater: SolvedValue?
    /// Net Water / Net Flour * 100 (differs from True Hydration when levain hydration != true hydration).
    public let mixHydrationPercent: Double?

    // Levain
    public let levainGrams: SolvedValue?
    public let levainPercent: SolvedValue?
    public let levainHydration: Double
    public let levainBreakdown: LevainBreakdown?
    public let prefermentedFlourPercent: Double?

    // Yeast & Salt
    public let yeastGrams: SolvedValue?
    public let yeastPercent: SolvedValue?
    public let saltGrams: SolvedValue?
    public let saltPercent: SolvedValue?

    // Totals
    /// Total Dough Weight = Total Flour + Total Water + Yeast + Salt (= Net Flour + Net Water + Levain + Yeast + Salt).
    public let totalDoughWeight: SolvedValue?
    /// Total mass baker's % = 100% + True Hydration % + Yeast % + Salt % (excludes levain to prevent double-counting).
    public let totalMassPercent: Double?

    public let issues: [ValidationIssue]

    public var hasLevain: Bool {
        (levainGrams?.value ?? 0) > 0.0001 || (levainPercent?.value ?? 0) > 0.0001
    }

    public var hasYeast: Bool {
        (yeastGrams?.value ?? 0) > 0.0001 || (yeastPercent?.value ?? 0) > 0.0001
    }

    public var hasSalt: Bool {
        (saltGrams?.value ?? 0) > 0.0001 || (saltPercent?.value ?? 0) > 0.0001
    }

    public var isPrintable: Bool {
        status == .solved && totalFlour != nil && totalWater != nil && totalDoughWeight != nil
    }

    public var errors: [ValidationIssue] {
        issues.filter { $0.severity == .error }
    }

    public var warnings: [ValidationIssue] {
        issues.filter { $0.severity == .warning }
    }

    public var infos: [ValidationIssue] {
        issues.filter { $0.severity == .info }
    }
}

/// User-saved bread recipe available in the recipe picker.
public struct RecipePreset: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let subtitle: String
    public let notes: String
    public let input: RecipeInput
    public let loafCount: Int?
    public let metadataDefaults: BakingContext
    public let isBuiltIn: Bool
    public let savedAt: Date?

    public init(
        id: String,
        name: String,
        subtitle: String,
        notes: String,
        input: RecipeInput,
        loafCount: Int? = nil,
        metadataDefaults: BakingContext = BakingContext(),
        isBuiltIn: Bool = false,
        savedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.notes = notes
        self.input = input
        self.loafCount = loafCount
        self.metadataDefaults = metadataDefaults
        self.isBuiltIn = isBuiltIn
        self.savedAt = savedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case subtitle
        case notes
        case input
        case loafCount
        case metadataDefaults
        case isBuiltIn
        case savedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(String.self, forKey: .id)
        self.name = try container.decode(String.self, forKey: .name)
        self.subtitle = try container.decodeIfPresent(String.self, forKey: .subtitle) ?? ""
        self.notes = try container.decodeIfPresent(String.self, forKey: .notes) ?? ""
        self.input = try container.decode(RecipeInput.self, forKey: .input)
        self.loafCount = try container.decodeIfPresent(Int.self, forKey: .loafCount)
        self.metadataDefaults = try container.decodeIfPresent(BakingContext.self, forKey: .metadataDefaults) ?? BakingContext()
        self.isBuiltIn = try container.decodeIfPresent(Bool.self, forKey: .isBuiltIn) ?? false
        self.savedAt = try container.decodeIfPresent(Date.self, forKey: .savedAt)
    }

    /// Creates a user-saved recipe entry with an auto-generated subtitle when none is explicitly provided.
    public static func makeSaved(
        id: String = UUID().uuidString,
        name: String,
        subtitle: String? = nil,
        notes: String,
        input: RecipeInput,
        loafCount: Int? = nil,
        metadataDefaults: BakingContext = BakingContext(),
        savedAt: Date = Date()
    ) -> RecipePreset {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmedName.isEmpty ? "Untitled Bread Formula" : trimmedName
        let trimmedSubtitle = subtitle?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let finalSubtitle = trimmedSubtitle.isEmpty ? generateSubtitle(for: input) : trimmedSubtitle
        return RecipePreset(
            id: id,
            name: finalName,
            subtitle: finalSubtitle,
            notes: notes,
            input: input,
            loafCount: loafCount,
            metadataDefaults: metadataDefaults.recipeMetadataOnly,
            isBuiltIn: false,
            savedAt: savedAt
        )
    }

    /// Formats percentages cleanly for recipe picker subtitles (e.g. 2.0 -> "2%", 0.5 -> "0.5%", 0.15 -> "0.15%").
    private static func formatSubtitlePercent(_ value: Double) -> String {
        let cleaned = abs(value) < 0.0005 ? 0.0 : value
        if abs(cleaned.rounded() - cleaned) < 0.005 {
            return String(format: "%.0f%%", cleaned)
        }
        var formatted = String(format: "%.2f", cleaned)
        while formatted.last == "0" { formatted.removeLast() }
        if formatted.last == "." { formatted.removeLast() }
        return "\(formatted)%"
    }

    /// Generates a concise bakery-style summary line (e.g. "75% hydration · 20% levain · 2% salt").
    public static func generateSubtitle(for input: RecipeInput, solved: SolvedRecipe? = nil) -> String {
        let solvedRecipe = solved ?? BakerMathSolver.solve(input)
        var parts: [String] = []

        // If scaled backwards from a target dough weight with no explicit flour anchor, highlight that first.
        if let targetDough = input.targetDoughWeight, targetDough > 0, input.flourGrams == nil {
            parts.append("\(WeightRoundingMode.wholeGrams.formatGrams(targetDough)) target dough")
        }

        // True hydration %
        if let hydration = solvedRecipe.trueHydrationPercent?.value ?? input.waterPercent, hydration > 0 {
            parts.append("\(formatSubtitlePercent(hydration)) hydration")
        }

        // Levain %
        let levainPct = solvedRecipe.levainPercent?.value ?? input.levainPercent
        if let levainPct, levainPct > 0.0001 {
            let hydr = input.levainHydration
            if abs(hydr - 100.0) < 0.05 {
                parts.append("\(formatSubtitlePercent(levainPct)) levain")
            } else {
                let kind = hydr < 80 ? "stiff levain" : "levain"
                parts.append("\(formatSubtitlePercent(levainPct)) \(kind) (\(formatSubtitlePercent(hydr)) hydr)")
            }
        } else if let levainGrams = input.levainGrams, levainGrams > 0.0001 {
            parts.append("\(WeightRoundingMode.bakeryPrecision.formatGrams(levainGrams)) levain")
        }

        // Yeast %
        let yeastPct = solvedRecipe.yeastPercent?.value ?? input.yeastPercent
        if let yeastPct, yeastPct > 0.0001 {
            parts.append("\(formatSubtitlePercent(yeastPct)) \(input.yeastType.shortName.lowercased()) yeast")
        } else if let yeastGrams = input.yeastGrams, yeastGrams > 0.0001 {
            parts.append("\(WeightRoundingMode.bakeryPrecision.formatGrams(yeastGrams, isMicroIngredient: true)) \(input.yeastType.shortName.lowercased()) yeast")
        }

        // Salt %
        let saltPct = solvedRecipe.saltPercent?.value ?? input.saltPercent
        if let saltPct, saltPct > 0.0001, parts.count < 3 {
            parts.append("\(formatSubtitlePercent(saltPct)) salt")
        }

        if parts.isEmpty {
            if let flour = input.flourGrams, flour > 0 {
                parts.append("\(WeightRoundingMode.bakeryPrecision.formatGrams(flour)) flour")
            } else if let water = input.waterGrams, water > 0 {
                parts.append("\(WeightRoundingMode.bakeryPrecision.formatGrams(water)) water")
            } else {
                return "Custom bread formula"
            }
        }

        return parts.joined(separator: " · ")
    }
}
