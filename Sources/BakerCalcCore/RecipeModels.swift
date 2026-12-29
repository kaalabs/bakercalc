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

/// Preferment / starter method used by a formula (generalizes sourdough levain to poolish, biga, pâte fermentée, and rye sauerteig).
public enum PrefermentType: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case straightDough = "none"
    case sourdoughLevain = "sourdough_levain"
    case poolish = "poolish"
    case biga = "biga"
    case pateFermentee = "pate_fermentee"
    case ryeSauerteig = "rye_sauerteig"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .straightDough: return "None (Straight Dough)"
        case .sourdoughLevain: return "Sourdough Levain"
        case .poolish: return "Poolish"
        case .biga: return "Biga"
        case .pateFermentee: return "Pâte Fermentée"
        case .ryeSauerteig: return "Rye Sauerteig"
        }
    }

    public var shortName: String {
        switch self {
        case .straightDough: return "None"
        case .sourdoughLevain: return "Levain"
        case .poolish: return "Poolish"
        case .biga: return "Biga"
        case .pateFermentee: return "Old Dough"
        case .ryeSauerteig: return "Sauerteig"
        }
    }

    public var defaultHydration: Double {
        switch self {
        case .straightDough: return 100.0
        case .sourdoughLevain: return 100.0
        case .poolish: return 100.0
        case .biga: return 50.0
        case .pateFermentee: return 65.0
        case .ryeSauerteig: return 100.0
        }
    }

    public var hydrationQuickPills: [Int] {
        switch self {
        case .straightDough: return [100]
        case .sourdoughLevain: return [50, 60, 100, 125]
        case .poolish: return [100]
        case .biga: return [45, 50, 55, 60]
        case .pateFermentee: return [60, 65, 70]
        case .ryeSauerteig: return [80, 100, 120]
        }
    }

    public var isWildFermented: Bool {
        self == .sourdoughLevain || self == .ryeSauerteig
    }

    public var usesCommercialYeastInPreferment: Bool {
        self == .poolish || self == .biga || self == .pateFermentee
    }

    public static func parse(_ raw: String?) -> PrefermentType? {
        guard let raw else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return nil }
        if let exact = PrefermentType(rawValue: clean) { return exact }
        if clean.contains("none") || clean.contains("straight") { return .straightDough }
        if clean.contains("poolish") { return .poolish }
        if clean.contains("biga") { return .biga }
        if clean.contains("pate") || clean.contains("pâte") || clean.contains("old dough") { return .pateFermentee }
        if clean.contains("sauerteig") || clean.contains("rye") { return .ryeSauerteig }
        if clean.contains("levain") || clean.contains("sourdough") || clean.contains("starter") || clean.contains("lievito") {
            return .sourdoughLevain
        }
        return nil
    }
}

/// Fat or oil enrichment type with scientific water-content fraction for effective liquid hydration.
public enum FatKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case oliveOil = "olive_oil"
    case butter = "butter"
    case gheeOrOil = "ghee_or_oil"
    case lard = "lard"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .oliveOil: return "Olive Oil (EVOO)"
        case .butter: return "Butter (Unsalted)"
        case .gheeOrOil: return "Oil / Ghee"
        case .lard: return "Lard / Shortening"
        }
    }

    public var shortName: String {
        switch self {
        case .oliveOil: return "Olive Oil"
        case .butter: return "Butter"
        case .gheeOrOil: return "Oil / Ghee"
        case .lard: return "Lard"
        }
    }

    /// Fraction of weight that is free water (unsalted butter ≈ 16% water; oils/ghee/lard = 0%).
    public var waterContentFraction: Double {
        switch self {
        case .butter: return 0.16
        case .oliveOil, .gheeOrOil, .lard: return 0.0
        }
    }

    public static func parse(_ raw: String?) -> FatKind? {
        guard let raw else { return nil }
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = FatKind(rawValue: lower) { return exact }
        if lower.contains("butter") { return .butter }
        if lower.contains("olive") || lower.contains("evoo") { return .oliveOil }
        if lower.contains("lard") || lower.contains("shortening") { return .lard }
        if lower.contains("ghee") || lower.contains("oil") { return .gheeOrOil }
        return nil
    }
}

/// Sugar, honey, or malt sweetener type with liquid-content awareness.
public enum SweetenerKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case sugar = "sugar"
    case honeyOrSyrup = "honey_or_syrup"
    case barleyMaltSyrup = "barley_malt_syrup"
    case diastaticMalt = "diastatic_malt"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sugar: return "Sugar"
        case .honeyOrSyrup: return "Honey / Syrup"
        case .barleyMaltSyrup: return "Barley Malt Syrup"
        case .diastaticMalt: return "Diastatic Malt Powder"
        }
    }

    public var shortName: String {
        switch self {
        case .sugar: return "Sugar"
        case .honeyOrSyrup: return "Honey"
        case .barleyMaltSyrup: return "Barley Malt"
        case .diastaticMalt: return "Diastatic Malt"
        }
    }

    /// Liquid sweeteners contain ~18% water; dry sugar/malt powder = 0%.
    public var waterContentFraction: Double {
        switch self {
        case .honeyOrSyrup, .barleyMaltSyrup: return 0.18
        case .sugar, .diastaticMalt: return 0.0
        }
    }

    public var isMicroIngredient: Bool {
        self == .diastaticMalt
    }

    public static func parse(_ raw: String?) -> SweetenerKind? {
        guard let raw else { return nil }
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = SweetenerKind(rawValue: lower) { return exact }
        if lower.contains("diastatic") { return .diastaticMalt }
        if lower.contains("malt") { return .barleyMaltSyrup }
        if lower.contains("honey") || lower.contains("syrup") || lower.contains("maple") || lower.contains("molasses") {
            return .honeyOrSyrup
        }
        if lower.contains("sugar") { return .sugar }
        return nil
    }
}

/// Egg enrichment type with standard bakery hydration water-content fractions.
public enum EggKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case wholeEgg = "whole_egg"
    case eggYolk = "egg_yolk"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wholeEgg: return "Whole Eggs"
        case .eggYolk: return "Egg Yolks"
        }
    }

    public var shortName: String {
        switch self {
        case .wholeEgg: return "Eggs"
        case .eggYolk: return "Yolks"
        }
    }

    /// Standard bakery hydration water content (Whole Egg ≈ 75%, Egg Yolk ≈ 50%).
    public var waterContentFraction: Double {
        switch self {
        case .wholeEgg: return 0.75
        case .eggYolk: return 0.50
        }
    }

    /// Approximate weight per large egg / yolk in grams for helpful bench counts.
    public var approxGramsPerUnit: Double {
        switch self {
        case .wholeEgg: return 50.0
        case .eggYolk: return 18.0
        }
    }

    public static func parse(_ raw: String?) -> EggKind? {
        guard let raw else { return nil }
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = EggKind(rawValue: lower) { return exact }
        if lower.contains("yolk") { return .eggYolk }
        if lower.contains("egg") { return .wholeEgg }
        return nil
    }
}

/// Dairy enrichment type with water-content fractions for effective liquid hydration.
public enum DairyKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case wholeMilk = "whole_milk"
    case buttermilk = "buttermilk"
    case yogurt = "yogurt"
    case dryMilkPowder = "dry_milk_powder"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .wholeMilk: return "Whole Milk"
        case .buttermilk: return "Buttermilk"
        case .yogurt: return "Yogurt"
        case .dryMilkPowder: return "Dry Milk Powder"
        }
    }

    public var shortName: String {
        switch self {
        case .wholeMilk: return "Milk"
        case .buttermilk: return "Buttermilk"
        case .yogurt: return "Yogurt"
        case .dryMilkPowder: return "Milk Powder"
        }
    }

    /// Standard liquid water fraction (Whole Milk ≈ 87%, Buttermilk ≈ 90%, Yogurt ≈ 85%, Powder = 0%).
    public var waterContentFraction: Double {
        switch self {
        case .wholeMilk: return 0.87
        case .buttermilk: return 0.90
        case .yogurt: return 0.85
        case .dryMilkPowder: return 0.0
        }
    }

    public static func parse(_ raw: String?) -> DairyKind? {
        guard let raw else { return nil }
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = DairyKind(rawValue: lower) { return exact }
        if lower.contains("powder") || lower.contains("dry") { return .dryMilkPowder }
        if lower.contains("buttermilk") { return .buttermilk }
        if lower.contains("yogurt") || lower.contains("yoghurt") { return .yogurt }
        if lower.contains("milk") { return .wholeMilk }
        return nil
    }
}

/// Pre-gelatinized flour cook (Tangzhong / Yudane / Rye Scald) or Seed/Grain Soaker (Quellstück).
public enum ScaldOrSoakerKind: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case tangzhong = "tangzhong"
    case yudane = "yudane"
    case flourScald = "flour_scald"
    case seedOrGrainSoaker = "seed_or_grain_soaker"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .tangzhong: return "Tangzhong (1:5 Roux)"
        case .yudane: return "Yudane (1:1 Scald)"
        case .flourScald: return "Flour Scald (Brühstück)"
        case .seedOrGrainSoaker: return "Seed / Grain Soaker (Quellstück)"
        }
    }

    public var shortName: String {
        switch self {
        case .tangzhong: return "Tangzhong"
        case .yudane: return "Yudane"
        case .flourScald: return "Scald"
        case .seedOrGrainSoaker: return "Soaker"
        }
    }

    /// True when the solids are part of the 100% Total Flour baseline (and subtracted from Net Flour & Net Water).
    /// False for seed/cracked-grain soakers whose dry seeds and bound soaking water sit outside base flour.
    public var isPartOfTotalFlour: Bool {
        switch self {
        case .tangzhong, .yudane, .flourScald: return true
        case .seedOrGrainSoaker: return false
        }
    }

    public var defaultDryPercent: Double {
        switch self {
        case .tangzhong: return 6.0
        case .yudane: return 20.0
        case .flourScald: return 15.0
        case .seedOrGrainSoaker: return 15.0
        }
    }

    /// Water-to-solids hydration ratio % (e.g. Tangzhong 1:5 = 500%, Yudane 1:1 = 100%, Flour Scald 1:2 = 200%, Seed Soaker 1:1 = 100%).
    public var defaultLiquidRatioPercent: Double {
        switch self {
        case .tangzhong: return 500.0
        case .yudane: return 100.0
        case .flourScald: return 200.0
        case .seedOrGrainSoaker: return 100.0
        }
    }
}

/// Optional Tangzhong, Yudane, Flour Scald (Brühstück), or Seed/Grain Soaker (Quellstück).
public struct ScaldOrSoakerInput: Codable, Equatable, Hashable, Sendable {
    public var kind: ScaldOrSoakerKind
    public var label: String
    /// Percentage of Total Flour (for flour scalds, this share of flour is subtracted from Net Flour;
    /// for seed soakers, this is dry seed/grain weight as % of Total Flour).
    public var dryPercentOfTotalFlour: Double
    /// Liquid weight relative to the scald/soaker dry solids (e.g., 500% for 1:5 Tangzhong, 100% for 1:1 Yudane/Soaker).
    public var liquidRatioPercent: Double

    public init(
        kind: ScaldOrSoakerKind,
        label: String = "",
        dryPercentOfTotalFlour: Double? = nil,
        liquidRatioPercent: Double? = nil
    ) {
        self.kind = kind
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
        self.dryPercentOfTotalFlour = max(0, dryPercentOfTotalFlour ?? kind.defaultDryPercent)
        self.liquidRatioPercent = max(0, liquidRatioPercent ?? kind.defaultLiquidRatioPercent)
    }

    public var effectiveLabel: String {
        label.isEmpty ? kind.shortName : label
    }
}

/// Resolved weights for a Tangzhong, Yudane, Flour Scald, or Seed Soaker.
public struct ScaldOrSoakerBreakdown: Equatable, Sendable {
    public let kind: ScaldOrSoakerKind
    public let label: String
    public let dryGrams: Double
    public let liquidGrams: Double
    public let totalGrams: Double
    public let dryPercentOfTotalFlour: Double
    public let liquidPercentOfTotalFlour: Double
    public let isSubtractedFromNetMix: Bool

    public init(
        kind: ScaldOrSoakerKind,
        label: String,
        dryGrams: Double,
        liquidGrams: Double,
        dryPercentOfTotalFlour: Double,
        liquidPercentOfTotalFlour: Double,
        isSubtractedFromNetMix: Bool
    ) {
        self.kind = kind
        self.label = label
        self.dryGrams = dryGrams
        self.liquidGrams = liquidGrams
        self.totalGrams = dryGrams + liquidGrams
        self.dryPercentOfTotalFlour = dryPercentOfTotalFlour
        self.liquidPercentOfTotalFlour = liquidPercentOfTotalFlour
        self.isSubtractedFromNetMix = isSubtractedFromNetMix
    }
}

/// Optional mix-in folded into the dough (e.g. seeds, olives, walnuts, chocolate, cheese).
/// Tracked cleanly alongside base dough math so hydration/fermentation % are never distorted.
public struct DoughInclusionItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var grams: Double?
    public var percent: Double?

    public init(
        id: String = UUID().uuidString,
        name: String,
        grams: Double? = nil,
        percent: Double? = nil
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.grams = grams
        self.percent = percent
    }
}

/// Resolved mix-in weight and Baker's %.
public struct SolvedInclusionItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let name: String
    public let grams: Double
    public let percent: Double

    public init(id: String, name: String, grams: Double, percent: Double) {
        self.id = id
        self.name = name
        self.grams = grams
        self.percent = percent
    }
}

/// Optional non-dough bench prep / surface topping (e.g., Focaccia salamoia brine, Bagel boil bath, Pizza sauce/cheese).
public struct FinishingSpecItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var amountDescription: String

    public init(
        id: String = UUID().uuidString,
        name: String,
        amountDescription: String
    ) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.amountDescription = amountDescription.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Identifiable ingredient slots controlled by progressive disclosure per `BreadStyleTemplate`.
public enum IngredientSlot: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case preferment
    case yeast
    case salt
    case fat
    case sweetener
    case eggs
    case dairy
    case scaldOrSoaker
    case inclusions
    case finishing

    public var id: String { rawValue }
}

/// Raw optional inputs supplied by the baker. Any nil field will be calculated if mathematically determined.
public struct RecipeInput: Codable, Equatable, Sendable {
    public var breadStyle: BreadStyleID
    public var inputBasis: InputBasis
    public var flourGrams: Double?
    public var waterGrams: Double?
    public var waterPercent: Double?
    public var yeastGrams: Double?
    public var yeastPercent: Double?
    public var yeastType: YeastType
    public var prefermentType: PrefermentType
    public var levainGrams: Double?
    public var levainPercent: Double?
    public var levainHydration: Double
    /// Optional portion of commercial yeast placed inside a Poolish / Biga preferment (% of Total Flour).
    public var prefermentYeastPercent: Double?
    public var saltGrams: Double?
    public var saltPercent: Double?
    public var targetDoughWeight: Double?

    // Style-aware enrichments (bidirectional grams <-> Baker's %)
    public var fatGrams: Double?
    public var fatPercent: Double?
    public var fatKind: FatKind
    public var sweetenerGrams: Double?
    public var sweetenerPercent: Double?
    public var sweetenerKind: SweetenerKind
    public var eggGrams: Double?
    public var eggPercent: Double?
    public var eggKind: EggKind
    public var dairyGrams: Double?
    public var dairyPercent: Double?
    public var dairyKind: DairyKind

    // Optional pre-gelatinized flour / grain soaker, dough mix-ins, surface finishing, and pan/ball geometry
    public var scaldOrSoaker: ScaldOrSoakerInput?
    public var inclusions: [DoughInclusionItem]
    public var finishingItems: [FinishingSpecItem]
    public var geometrySpec: BatchGeometrySpec?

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
        targetDoughWeight: Double? = nil,
        breadStyle: BreadStyleID = .sourdoughBread,
        prefermentType: PrefermentType? = nil,
        prefermentYeastPercent: Double? = nil,
        fatGrams: Double? = nil,
        fatPercent: Double? = nil,
        fatKind: FatKind? = nil,
        sweetenerGrams: Double? = nil,
        sweetenerPercent: Double? = nil,
        sweetenerKind: SweetenerKind? = nil,
        eggGrams: Double? = nil,
        eggPercent: Double? = nil,
        eggKind: EggKind? = nil,
        dairyGrams: Double? = nil,
        dairyPercent: Double? = nil,
        dairyKind: DairyKind? = nil,
        scaldOrSoaker: ScaldOrSoakerInput? = nil,
        inclusions: [DoughInclusionItem] = [],
        finishingItems: [FinishingSpecItem] = [],
        geometrySpec: BatchGeometrySpec? = nil
    ) {
        self.breadStyle = breadStyle
        self.inputBasis = inputBasis
        self.flourGrams = flourGrams
        self.waterGrams = waterGrams
        self.waterPercent = waterPercent
        self.yeastGrams = yeastGrams
        self.yeastPercent = yeastPercent
        self.yeastType = yeastType
        if let explicitPref = prefermentType {
            self.prefermentType = explicitPref
        } else if (levainGrams ?? 0) > 0.0001 || (levainPercent ?? 0) > 0.0001 {
            self.prefermentType = breadStyle == .ryeAndWholeGrain ? .ryeSauerteig : .sourdoughLevain
        } else {
            self.prefermentType = breadStyle.defaultPrefermentTypeForInit
        }
        self.levainGrams = levainGrams
        self.levainPercent = levainPercent
        self.levainHydration = levainHydration
        self.prefermentYeastPercent = prefermentYeastPercent
        self.saltGrams = saltGrams
        self.saltPercent = saltPercent
        self.targetDoughWeight = targetDoughWeight
        self.fatGrams = fatGrams
        self.fatPercent = fatPercent
        self.fatKind = fatKind ?? breadStyle.defaultFatKindForInit
        self.sweetenerGrams = sweetenerGrams
        self.sweetenerPercent = sweetenerPercent
        self.sweetenerKind = sweetenerKind ?? breadStyle.defaultSweetenerKindForInit
        self.eggGrams = eggGrams
        self.eggPercent = eggPercent
        self.eggKind = eggKind ?? .wholeEgg
        self.dairyGrams = dairyGrams
        self.dairyPercent = dairyPercent
        self.dairyKind = dairyKind ?? breadStyle.defaultDairyKindForInit
        self.scaldOrSoaker = scaldOrSoaker
        self.inclusions = inclusions
        self.finishingItems = finishingItems
        self.geometrySpec = geometrySpec
    }

    private enum CodingKeys: String, CodingKey {
        case breadStyle
        case inputBasis
        case flourGrams
        case waterGrams
        case waterPercent
        case yeastGrams
        case yeastPercent
        case yeastType
        case prefermentType
        case levainGrams
        case levainPercent
        case levainHydration
        case prefermentYeastPercent
        case saltGrams
        case saltPercent
        case targetDoughWeight
        case fatGrams
        case fatPercent
        case fatKind
        case sweetenerGrams
        case sweetenerPercent
        case sweetenerKind
        case eggGrams
        case eggPercent
        case eggKind
        case dairyGrams
        case dairyPercent
        case dairyKind
        case scaldOrSoaker
        case inclusions
        case finishingItems
        case geometrySpec
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let basis = try c.decodeIfPresent(InputBasis.self, forKey: .inputBasis) ?? .totalFormula
        let fg = try c.decodeIfPresent(Double.self, forKey: .flourGrams)
        let wg = try c.decodeIfPresent(Double.self, forKey: .waterGrams)
        let wp = try c.decodeIfPresent(Double.self, forKey: .waterPercent)
        let yg = try c.decodeIfPresent(Double.self, forKey: .yeastGrams)
        let yp = try c.decodeIfPresent(Double.self, forKey: .yeastPercent)
        let yt = try c.decodeIfPresent(YeastType.self, forKey: .yeastType) ?? .instantDry
        let lg = try c.decodeIfPresent(Double.self, forKey: .levainGrams)
        let lp = try c.decodeIfPresent(Double.self, forKey: .levainPercent)
        let lh = try c.decodeIfPresent(Double.self, forKey: .levainHydration) ?? 100.0
        let pyp = try c.decodeIfPresent(Double.self, forKey: .prefermentYeastPercent)
        let sg = try c.decodeIfPresent(Double.self, forKey: .saltGrams)
        let sp = try c.decodeIfPresent(Double.self, forKey: .saltPercent)
        let td = try c.decodeIfPresent(Double.self, forKey: .targetDoughWeight)
        let fatG = try c.decodeIfPresent(Double.self, forKey: .fatGrams)
        let fatP = try c.decodeIfPresent(Double.self, forKey: .fatPercent)
        let sweetG = try c.decodeIfPresent(Double.self, forKey: .sweetenerGrams)
        let sweetP = try c.decodeIfPresent(Double.self, forKey: .sweetenerPercent)
        let eggG = try c.decodeIfPresent(Double.self, forKey: .eggGrams)
        let eggP = try c.decodeIfPresent(Double.self, forKey: .eggPercent)
        let dairyG = try c.decodeIfPresent(Double.self, forKey: .dairyGrams)
        let dairyP = try c.decodeIfPresent(Double.self, forKey: .dairyPercent)
        let scald = try c.decodeIfPresent(ScaldOrSoakerInput.self, forKey: .scaldOrSoaker)
        let incl = try c.decodeIfPresent([DoughInclusionItem].self, forKey: .inclusions) ?? []
        let finish = try c.decodeIfPresent([FinishingSpecItem].self, forKey: .finishingItems) ?? []
        let geom = try c.decodeIfPresent(BatchGeometrySpec.self, forKey: .geometrySpec)

        let rawStyleString = try c.decodeIfPresent(String.self, forKey: .breadStyle)
        let decodedPref = try c.decodeIfPresent(PrefermentType.self, forKey: .prefermentType)
        let hasLevainInput = (lg ?? 0) > 0.0001 || (lp ?? 0) > 0.0001

        let decodedStyle: BreadStyleID? = {
            guard let rawStyleString else { return nil }
            if rawStyleString == "pizza" {
                let usesSourdough = decodedPref == .sourdoughLevain
                    || (decodedPref == nil && hasLevainInput)
                return usesSourdough ? .sourdoughPizza : .regularPizza
            }
            return BreadStyleID(rawValue: rawStyleString) ?? BreadStyleID.parse(rawStyleString)
        }()

        let resolvedStyle: BreadStyleID = decodedStyle ?? BreadStyleID.inferLegacyStyle(
            hasLevain: hasLevainInput,
            hasYeast: (yg ?? 0) > 0.0001 || (yp ?? 0) > 0.0001,
            hasFat: (fatG ?? 0) > 0.0001 || (fatP ?? 0) > 0.0001,
            hasEggs: (eggG ?? 0) > 0.0001 || (eggP ?? 0) > 0.0001,
            hasDairy: (dairyG ?? 0) > 0.0001 || (dairyP ?? 0) > 0.0001
        )
        let resolvedPref: PrefermentType = decodedPref ?? {
            if hasLevainInput {
                return resolvedStyle == .ryeAndWholeGrain ? .ryeSauerteig : .sourdoughLevain
            }
            return resolvedStyle.defaultPrefermentTypeForInit
        }()

        self.init(
            inputBasis: basis,
            flourGrams: fg,
            waterGrams: wg,
            waterPercent: wp,
            yeastGrams: yg,
            yeastPercent: yp,
            yeastType: yt,
            levainGrams: lg,
            levainPercent: lp,
            levainHydration: lh,
            saltGrams: sg,
            saltPercent: sp,
            targetDoughWeight: td,
            breadStyle: resolvedStyle,
            prefermentType: resolvedPref,
            prefermentYeastPercent: pyp,
            fatGrams: fatG,
            fatPercent: fatP,
            fatKind: try c.decodeIfPresent(FatKind.self, forKey: .fatKind),
            sweetenerGrams: sweetG,
            sweetenerPercent: sweetP,
            sweetenerKind: try c.decodeIfPresent(SweetenerKind.self, forKey: .sweetenerKind),
            eggGrams: eggG,
            eggPercent: eggP,
            eggKind: try c.decodeIfPresent(EggKind.self, forKey: .eggKind),
            dairyGrams: dairyG,
            dairyPercent: dairyP,
            dairyKind: try c.decodeIfPresent(DairyKind.self, forKey: .dairyKind),
            scaldOrSoaker: scald,
            inclusions: incl,
            finishingItems: finish,
            geometrySpec: geom
        )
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
    public let breadStyle: BreadStyleID
    public let inputBasis: InputBasis
    public let yeastType: YeastType
    public let prefermentType: PrefermentType

    // Total Formula (Master Formula, Total Flour = 100%)
    public let totalFlour: SolvedValue?
    public let totalWater: SolvedValue?
    public let trueHydrationPercent: SolvedValue?
    /// Effective Liquid Hydration % factoring in water content of milk, yogurt, eggs, butter, and liquid sweeteners.
    /// Equals `trueHydrationPercent.value` when no liquid-bearing enrichments are present.
    public let effectiveLiquidHydrationPercent: Double?

    // Net / Final Mix Dosages (after distributing preferment & flour-part scald/tangzhong)
    public let netFlour: SolvedValue?
    public let netWater: SolvedValue?
    /// Net Water / Net Flour * 100 (differs from True Hydration when preferment/scald hydration != true hydration).
    public let mixHydrationPercent: Double?

    // Levain / Preferment
    public let levainGrams: SolvedValue?
    public let levainPercent: SolvedValue?
    public let levainHydration: Double
    public let levainBreakdown: LevainBreakdown?
    public let prefermentedFlourPercent: Double?
    public let prefermentYeastGrams: Double?

    // Yeast & Salt
    public let yeastGrams: SolvedValue?
    public let yeastPercent: SolvedValue?
    public let saltGrams: SolvedValue?
    public let saltPercent: SolvedValue?

    // Style-Aware Enrichments
    public let fatGrams: SolvedValue?
    public let fatPercent: SolvedValue?
    public let fatKind: FatKind
    public let sweetenerGrams: SolvedValue?
    public let sweetenerPercent: SolvedValue?
    public let sweetenerKind: SweetenerKind
    public let eggGrams: SolvedValue?
    public let eggPercent: SolvedValue?
    public let eggKind: EggKind
    public let dairyGrams: SolvedValue?
    public let dairyPercent: SolvedValue?
    public let dairyKind: DairyKind

    // Scald / Tangzhong / Soaker, Inclusions & Finishing
    public let scaldBreakdown: ScaldOrSoakerBreakdown?
    public let solvedInclusions: [SolvedInclusionItem]
    public let totalInclusionsGrams: Double
    public let totalInclusionsPercent: Double
    public let finishingItems: [FinishingSpecItem]

    // Totals
    /// Base Dough Weight = Total Flour + Total Water + Yeast + Salt + Fat + Sweetener + Eggs + Dairy.
    /// (Preferment and flour-part scald/tangzhong are never double-counted.)
    public let totalDoughWeight: SolvedValue?
    /// Total mass baker's % of the base dough (excludes preferment/scald and separate mix-ins).
    public let totalMassPercent: Double?
    /// Total batch weight including folded-in inclusions and non-flour seed soakers (equals `totalDoughWeight` when none).
    public let totalBatchWeightWithInclusions: Double?

    public let issues: [ValidationIssue]

    public var hasLevain: Bool {
        prefermentType != .straightDough && ((levainGrams?.value ?? 0) > 0.0001 || (levainPercent?.value ?? 0) > 0.0001)
    }

    public var hasYeast: Bool {
        (yeastGrams?.value ?? 0) > 0.0001 || (yeastPercent?.value ?? 0) > 0.0001
    }

    public var hasSalt: Bool {
        (saltGrams?.value ?? 0) > 0.0001 || (saltPercent?.value ?? 0) > 0.0001
    }

    public var hasFat: Bool {
        (fatGrams?.value ?? 0) > 0.0001 || (fatPercent?.value ?? 0) > 0.0001
    }

    public var hasSweetener: Bool {
        (sweetenerGrams?.value ?? 0) > 0.0001 || (sweetenerPercent?.value ?? 0) > 0.0001
    }

    public var hasEggs: Bool {
        (eggGrams?.value ?? 0) > 0.0001 || (eggPercent?.value ?? 0) > 0.0001
    }

    public var hasDairy: Bool {
        (dairyGrams?.value ?? 0) > 0.0001 || (dairyPercent?.value ?? 0) > 0.0001
    }

    public var hasEnrichments: Bool {
        hasFat || hasSweetener || hasEggs || hasDairy
    }

    public var hasLiquidBearingEnrichments: Bool {
        (hasDairy && dairyKind.waterContentFraction > 0)
            || hasEggs
            || (hasFat && fatKind.waterContentFraction > 0)
            || (hasSweetener && sweetenerKind.waterContentFraction > 0)
    }

    public var totalEnrichmentPercent: Double {
        (fatPercent?.value ?? 0)
            + (sweetenerPercent?.value ?? 0)
            + (eggPercent?.value ?? 0)
            + (dairyPercent?.value ?? 0)
    }

    public var hasScaldOrSoaker: Bool {
        scaldBreakdown != nil
    }

    public var hasInclusions: Bool {
        !solvedInclusions.isEmpty && totalInclusionsGrams > 0.0001
    }

    public var hasFinishingItems: Bool {
        !finishingItems.isEmpty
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

        // True hydration % (or effective liquid hydration when dairy/eggs supply primary hydration)
        if solvedRecipe.hasLiquidBearingEnrichments,
           let eff = solvedRecipe.effectiveLiquidHydrationPercent, eff > 0 {
            parts.append("\(formatSubtitlePercent(eff)) eff. hydration")
        } else if let hydration = solvedRecipe.trueHydrationPercent?.value ?? input.waterPercent, hydration > 0 {
            parts.append("\(formatSubtitlePercent(hydration)) hydration")
        }

        // Preferment / Levain %
        let levainPct = solvedRecipe.levainPercent?.value ?? input.levainPercent
        if input.prefermentType != .straightDough, let levainPct, levainPct > 0.0001 {
            let hydr = input.levainHydration
            let prefName = input.prefermentType.shortName.lowercased()
            if input.prefermentType == .sourdoughLevain {
                if abs(hydr - 100.0) < 0.05 {
                    parts.append("\(formatSubtitlePercent(levainPct)) levain")
                } else {
                    let kind = hydr < 80 ? "stiff levain" : "levain"
                    parts.append("\(formatSubtitlePercent(levainPct)) \(kind) (\(formatSubtitlePercent(hydr)) hydr)")
                }
            } else {
                parts.append("\(formatSubtitlePercent(levainPct)) \(prefName)")
            }
        } else if input.prefermentType != .straightDough, let levainGrams = input.levainGrams, levainGrams > 0.0001 {
            parts.append("\(WeightRoundingMode.bakeryPrecision.formatGrams(levainGrams)) \(input.prefermentType.shortName.lowercased())")
        }

        // Fat / Oil enrichment when notable
        let fatPct = solvedRecipe.fatPercent?.value ?? input.fatPercent
        if let fatPct, fatPct > 0.0001, parts.count < 3 {
            parts.append("\(formatSubtitlePercent(fatPct)) \(input.fatKind.shortName.lowercased())")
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
