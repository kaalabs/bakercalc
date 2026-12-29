import Foundation

/// Canonical identifier for BakerCalc's 11 built-in Bread-Style Templates.
public enum BreadStyleID: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case sourdoughBread = "sourdough_bread"
    case regularBread = "regular_bread"
    case sourdoughPizza = "sourdough_pizza"
    case regularPizza = "regular_pizza"
    case focaccia = "focaccia"
    case baguetteAndCiabatta = "baguette_ciabatta"
    case enrichedAndBrioche = "enriched_brioche"
    case panAndSandwich = "pan_sandwich"
    case ryeAndWholeGrain = "rye_whole_grain"
    case bagelsAndPretzels = "bagels_pretzels"
    case flatbreads = "flatbreads"

    public var id: String { rawValue }

    /// Backward-compatible decoder that maps legacy `"pizza"` JSON values cleanly to `.regularPizza`.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        if let exact = BreadStyleID(rawValue: raw) {
            self = exact
            return
        }
        if raw == "pizza" {
            self = .regularPizza
            return
        }
        if let parsed = BreadStyleID.parse(raw) {
            self = parsed
            return
        }
        throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown BreadStyleID: \(raw)")
    }

    /// Quick-access default preferment when constructing a `RecipeInput` with this style.
    public var defaultPrefermentTypeForInit: PrefermentType {
        switch self {
        case .sourdoughBread: return .sourdoughLevain
        case .regularBread: return .straightDough
        case .sourdoughPizza: return .sourdoughLevain
        case .regularPizza: return .straightDough
        case .focaccia: return .straightDough
        case .baguetteAndCiabatta: return .poolish
        case .enrichedAndBrioche: return .straightDough
        case .panAndSandwich: return .straightDough
        case .ryeAndWholeGrain: return .ryeSauerteig
        case .bagelsAndPretzels: return .straightDough
        case .flatbreads: return .straightDough
        }
    }

    public var defaultFatKindForInit: FatKind {
        switch self {
        case .sourdoughPizza, .regularPizza, .focaccia, .sourdoughBread, .baguetteAndCiabatta:
            return .oliveOil
        case .enrichedAndBrioche, .panAndSandwich, .regularBread, .bagelsAndPretzels, .ryeAndWholeGrain:
            return .butter
        case .flatbreads:
            return .gheeOrOil
        }
    }

    public var defaultSweetenerKindForInit: SweetenerKind {
        switch self {
        case .bagelsAndPretzels: return .barleyMaltSyrup
        case .baguetteAndCiabatta: return .diastaticMalt
        case .ryeAndWholeGrain, .panAndSandwich: return .honeyOrSyrup
        default: return .sugar
        }
    }

    public var defaultDairyKindForInit: DairyKind {
        switch self {
        case .flatbreads: return .yogurt
        default: return .wholeMilk
        }
    }

    public var displayName: String {
        BreadStyleRegistry.template(for: self).displayName
    }

    public var shortName: String {
        BreadStyleRegistry.template(for: self).shortName
    }

    public var systemImage: String {
        BreadStyleRegistry.template(for: self).systemImage
    }

    /// Best-effort style inference when decoding legacy `RecipeInput` JSON written before Bread-Style Templates existed.
    public static func inferLegacyStyle(
        hasLevain: Bool,
        hasYeast: Bool,
        hasFat: Bool,
        hasEggs: Bool,
        hasDairy: Bool
    ) -> BreadStyleID {
        if hasEggs || (hasFat && hasDairy) {
            return .enrichedAndBrioche
        }
        if !hasLevain && hasYeast {
            return .regularBread
        }
        return .sourdoughBread
    }

    /// Flexible parser for AI tool calls, proposal schemas, and user queries.
    public static func parse(_ raw: String?) -> BreadStyleID? {
        guard let raw else { return nil }
        let clean = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: "-", with: "_")
            .replacingOccurrences(of: " ", with: "_")
        guard !clean.isEmpty else { return nil }
        if let exact = BreadStyleID(rawValue: clean) { return exact }
        if clean.contains("pizza") || clean.contains("neapolitan") || clean.contains("teglia") || clean.contains("detroit") || clean.contains("canotto") {
            if clean.contains("sourdough") || clean.contains("levain") || clean.contains("lievito") || clean.contains("madre") || clean.contains("wild") {
                return .sourdoughPizza
            }
            return .regularPizza
        }
        if clean.contains("focaccia") || clean.contains("schiacciata") {
            return .focaccia
        }
        if clean.contains("baguette") || clean.contains("ciabatta") || clean.contains("tradition") {
            return .baguetteAndCiabatta
        }
        if clean.contains("brioche") || clean.contains("enriched") || clean.contains("shokupan") || clean.contains("challah") || clean.contains("bun") || clean.contains("viennoiserie") {
            return .enrichedAndBrioche
        }
        if clean.contains("pullman") || clean.contains("sandwich") || clean.contains("tin") || clean.contains("pan_loaf") || clean.contains("pain_de_mie") || clean.contains("pan_and_sandwich") {
            return .panAndSandwich
        }
        if clean.contains("rye") || clean.contains("roggen") || clean.contains("rugbrod") || clean.contains("rugbrød") || clean.contains("whole_grain") || clean.contains("vollkorn") {
            return .ryeAndWholeGrain
        }
        if clean.contains("bagel") || clean.contains("pretzel") || clean.contains("brezel") || clean.contains("laugen") {
            return .bagelsAndPretzels
        }
        if clean.contains("flatbread") || clean.contains("pita") || clean.contains("naan") || clean.contains("lavash") || clean.contains("piadina") {
            return .flatbreads
        }
        if clean.contains("regular") || clean.contains("yeast") || clean.contains("straight") || clean.contains("everyday") {
            return .regularBread
        }
        if clean.contains("sourdough") || clean.contains("country") || clean.contains("levain") || clean.contains("boule") {
            return .sourdoughBread
        }
        return nil
    }
}

/// Per-bread-style saved equipment defaults (vessel, oven setup, and optional preferred pan/ball geometry).
public struct StyleEquipmentDefaults: Codable, Equatable, Hashable, Sendable {
    public var proofingVessel: String
    public var bakingSetup: String
    public var defaultGeometrySpec: BatchGeometrySpec?

    public init(
        proofingVessel: String = "",
        bakingSetup: String = "",
        defaultGeometrySpec: BatchGeometrySpec? = nil
    ) {
        self.proofingVessel = proofingVessel
        self.bakingSetup = bakingSetup
        self.defaultGeometrySpec = defaultGeometrySpec
    }

    public var isEmpty: Bool {
        proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && defaultGeometrySpec == nil
    }
}

/// Style-calibrated range advisories used by `BakerMathSolver`.
public struct BreadStyleAdvisoryProfile: Equatable, Sendable {
    public let hydrationRange: ClosedRange<Double>
    public let useEffectiveLiquidHydration: Bool
    public let saltRange: ClosedRange<Double>
    public let maxPFFPercent: Double
    /// Allowed Instant Dry Yeast % range (converted automatically for ADY/Fresh via 1:1.25:3).
    public let instantYeastRange: ClosedRange<Double>
    /// Optional sugar % threshold above which osmotolerant yeast / sweet levain advisory triggers.
    public let highSugarOsmoticThreshold: Double?
    public let lowHydrationHint: String
    public let highHydrationHint: String
    public let saltRangeHint: String

    public init(
        hydrationRange: ClosedRange<Double>,
        useEffectiveLiquidHydration: Bool = true,
        saltRange: ClosedRange<Double>,
        maxPFFPercent: Double = 40.0,
        instantYeastRange: ClosedRange<Double> = 0.1...1.5,
        highSugarOsmoticThreshold: Double? = nil,
        lowHydrationHint: String,
        highHydrationHint: String,
        saltRangeHint: String
    ) {
        self.hydrationRange = hydrationRange
        self.useEffectiveLiquidHydration = useEffectiveLiquidHydration
        self.saltRange = saltRange
        self.maxPFFPercent = maxPFFPercent
        self.instantYeastRange = instantYeastRange
        self.highSugarOsmoticThreshold = highSugarOsmoticThreshold
        self.lowHydrationHint = lowHydrationHint
        self.highHydrationHint = highHydrationHint
        self.saltRangeHint = saltRangeHint
    }
}

/// Curated quick-select metadata chips for `RecipeMetadataCard` per bread style.
public struct BreadStyleMetadataChips: Equatable, Sendable {
    public let ambientTempPresets: [String]
    public let coldRetardTempPresets: [String]
    public let waterTempPresets: [String]
    public let proofingVessels: [String]
    public let bakingSetups: [String]
    public let flourExamples: [String]
    public let prefermentStates: [String]
    public let targetCrumbs: [String]
    public let targetCrusts: [String]
    public let flavorProfiles: [String]
    public let scheduleConstraints: [String]

    public init(
        ambientTempPresets: [String] = ["18°C", "20°C", "21°C", "23°C", "25°C"],
        coldRetardTempPresets: [String] = ["3°C", "4°C", "6°C", "8°C", "10°C"],
        waterTempPresets: [String] = ["20°C", "28°C", "32°C", "38°C"],
        proofingVessels: [String],
        bakingSetups: [String],
        flourExamples: [String],
        prefermentStates: [String],
        targetCrumbs: [String],
        targetCrusts: [String],
        flavorProfiles: [String],
        scheduleConstraints: [String]
    ) {
        self.ambientTempPresets = ambientTempPresets
        self.coldRetardTempPresets = coldRetardTempPresets
        self.waterTempPresets = waterTempPresets
        self.proofingVessels = proofingVessels
        self.bakingSetups = bakingSetups
        self.flourExamples = flourExamples
        self.prefermentStates = prefermentStates
        self.targetCrumbs = targetCrumbs
        self.targetCrusts = targetCrusts
        self.flavorProfiles = flavorProfiles
        self.scheduleConstraints = scheduleConstraints
    }
}

/// Style-specific post-bake evaluation dimension rendered in `BakeLogSheetView` and `PrintableBenchLogView`.
public struct BreadStyleEvaluationDimension: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let options: [String]
    /// 3 concise checkbox labels for the compact ISO A5 printed Bench Log.
    public let printOptions: [String]

    public init(id: String, title: String, options: [String], printOptions: [String]) {
        self.id = id
        self.title = title
        self.options = options
        self.printOptions = Array(printOptions.prefix(3))
    }
}

/// Curated sub-style starter formula accessible from the Quick Template Picker and Bread-Style Template Bar
/// (kept cleanly separate from the user's personal Saved Recipes library until explicitly saved).
public struct BreadStyleStarterPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let style: BreadStyleID
    public let name: String
    public let tagline: String
    public let input: RecipeInput
    public let loafCount: Int?
    public let notes: String
    public let metadataDefaults: BakingContext

    public init(
        id: String,
        style: BreadStyleID,
        name: String,
        tagline: String,
        input: RecipeInput,
        loafCount: Int? = nil,
        notes: String,
        metadataDefaults: BakingContext = BakingContext()
    ) {
        self.id = id
        self.style = style
        self.name = name
        self.tagline = tagline
        self.input = input
        self.loafCount = loafCount
        self.notes = notes
        self.metadataDefaults = metadataDefaults
    }
}

/// Full definition of a Bread-Style Template driving UI, math advisories, kitchen defaults, logs, print, and AI.
public struct BreadStyleTemplate: Identifiable, Equatable, Sendable {
    public let id: BreadStyleID
    public let displayName: String
    public let shortName: String
    public let tagline: String
    public let highlightSummary: String
    public let systemImage: String
    public let printFormulaHeader: String
    public let unitLabelSingular: String
    public let unitLabelPlural: String

    // Formula & ingredient progressive disclosure
    public let primarySlots: [IngredientSlot]
    public let optionalSlots: [IngredientSlot]
    public let defaultPrefermentType: PrefermentType
    public let supportedPrefermentTypes: [PrefermentType]
    public let defaultFatKind: FatKind
    public let fatQuickPercents: [Double]
    public let defaultSweetenerKind: SweetenerKind
    public let sweetenerQuickPercents: [Double]
    public let defaultEggKind: EggKind
    public let defaultDairyKind: DairyKind
    public let defaultScaldKind: ScaldOrSoakerKind?
    public let defaultSaltQuickPercent: Double

    // Batch & geometry scaling
    public let defaultGeometryMode: BatchGeometryMode
    public let supportedGeometryModes: [BatchGeometryMode]
    public let defaultGeometrySpec: BatchGeometrySpec

    // Equipment & metadata defaults
    public let defaultEquipment: StyleEquipmentDefaults
    public let advisoryProfile: BreadStyleAdvisoryProfile
    public let metadataChips: BreadStyleMetadataChips

    // Process phases & Baker's Log customization
    public let defaultPhases: [String]
    public let phaseSkeleton: [BakingProcessStep]
    /// Optional 6th temperature/bench metric slot in Baker's Log (e.g. "DECK / STONE", "CORE TEMP", "BOIL BATH").
    public let styleMetricLabel: String?
    public let styleMetricPlaceholder: String?
    public let evaluationDimensions: [BreadStyleEvaluationDimension]
    public let photoKindLabels: [BakePhotoKind: String]

    // Sub-style starter presets
    public let starterPresets: [BreadStyleStarterPreset]

    public func unitLabel(for count: Int?) -> String {
        if let count, count == 1 { return unitLabelSingular }
        return unitLabelPlural
    }

    public func photoLabel(for kind: BakePhotoKind) -> String {
        photoKindLabels[kind] ?? kind.displayLabel
    }
}

/// Central registry of all 11 built-in BakerCalc Bread-Style Templates.
public enum BreadStyleRegistry {

    public static func template(for id: BreadStyleID) -> BreadStyleTemplate {
        templatesByID[id] ?? sourdoughBreadTemplate
    }

    public static let allTemplates: [BreadStyleTemplate] = [
        sourdoughBreadTemplate,
        regularBreadTemplate,
        sourdoughPizzaTemplate,
        regularPizzaTemplate,
        focacciaTemplate,
        baguetteAndCiabattaTemplate,
        enrichedAndBriocheTemplate,
        panAndSandwichTemplate,
        ryeAndWholeGrainTemplate,
        bagelsAndPretzelsTemplate,
        flatbreadsTemplate
    ]

    private static let templatesByID: [BreadStyleID: BreadStyleTemplate] = Dictionary(
        uniqueKeysWithValues: allTemplates.map { ($0.id, $0) }
    )

    // MARK: - 1. Sourdough Bread

    private static let sourdoughBreadTemplate = BreadStyleTemplate(
        id: .sourdoughBread,
        displayName: "Sourdough Bread",
        shortName: "Sourdough",
        tagline: "Naturally leavened country boules, batards & open-crumb artisan loaves",
        highlightSummary: "70–82% hydr · Wild levain · Cold retard · Dutch oven / steel",
        systemImage: "flame.circle.fill",
        printFormulaHeader: "SOURDOUGH FORMULA",
        unitLabelSingular: "loaf",
        unitLabelPlural: "loaves",
        primarySlots: [.preferment, .salt],
        optionalSlots: [.yeast, .fat, .sweetener, .scaldOrSoaker, .inclusions],
        defaultPrefermentType: .sourdoughLevain,
        supportedPrefermentTypes: [.sourdoughLevain, .ryeSauerteig, .straightDough],
        defaultFatKind: .oliveOil,
        fatQuickPercents: [2, 4, 6],
        defaultSweetenerKind: .honeyOrSyrup,
        sweetenerQuickPercents: [2, 4],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: .flourScald,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .pieceCount,
        supportedGeometryModes: [.pieceCount, .tinVolume],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 2, targetPieceWeightGrams: 875),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Cane banneton",
            bakingSetup: "Dutch oven 250°C (20m lid on / 20m off @ 220°C)"
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 62...86,
            useEffectiveLiquidHydration: true,
            saltRange: 1.6...2.5,
            maxPFFPercent: 40,
            instantYeastRange: 0.05...1.0,
            lowHydrationHint: "Sourdough country loaves below 62% hydration tend to have tight crumb unless intentionally stiff.",
            highHydrationHint: "Hydration above 86% requires high-W strong bread flour and careful bassinage.",
            saltRangeHint: "Artisan sourdough typically uses 1.8% – 2.2% salt for flavor and gluten tension."
        ),
        metadataChips: BreadStyleMetadataChips(
            proofingVessels: ["Cane banneton", "Linen-lined bowl", "Oval batard basket"],
            bakingSetups: [
                "Dutch oven 250°C (20m on / 20m off @ 220°C)",
                "Baking steel 250°C + steam tray",
                "Cast-iron combo cooker 250°C"
            ],
            flourExamples: [
                "85% T65 / 15% whole wheat",
                "100% strong bread flour (12.5% prot)",
                "75% bread flour / 20% whole wheat / 5% rye"
            ],
            prefermentStates: ["At peak (2.5–3×)", "Young / rising", "Just past peak"],
            targetCrumbs: ["Open & airy", "Custardy & wild", "Even & tender"],
            targetCrusts: ["Thin & crispy", "Thick & blistered", "Deep mahogany ear"],
            flavorProfiles: ["Mild & lactic", "Balanced tang", "Pronounced sour"],
            scheduleConstraints: ["4h bulk, 14–16h cold retard", "Same-day bake", "18–24h cold retard"]
        ),
        defaultPhases: ["Levain Build", "Autolyse", "Mix", "Bulk Fermentation", "Divide & Preshape", "Shape & Cold Retard", "Score & Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Levain Build", instruction: "Refresh 100% hydration levain 1:2:2 at 25°C for 4.5–5h until domed and tripled."),
            BakingProcessStep(phase: "Autolyse", instruction: "Mix net flour and net water (32°C) and rest covered 45 min."),
            BakingProcessStep(phase: "Mix", instruction: "Incorporate ripe levain and salt (hold back 20 g water if needed); target FDT 25°C."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C to 55–60% rise (~4–4.5h) with 3–4 coil folds spaced 30 min apart."),
            BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide gently into equal portions, preshape into taut rounds, and rest 25 min uncovered."),
            BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Shape into tight batards/boules in bannetons; cold retard 14–16h at 4°C."),
            BakingProcessStep(phase: "Score & Bake", instruction: "Preheat Dutch oven at 250°C for 45 min. Score at 30°, bake 20 min covered + 20 min uncovered at 220°C.")
        ],
        styleMetricLabel: nil,
        styleMetricPlaceholder: nil,
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "crumb", title: "CRUMB STRUCTURE", options: ["Tight", "Even", "Open & Custardy", "Gummy", "Fool's Crumb", "Overproofed"], printOptions: ["Tight", "Even", "Open"]),
            BreadStyleEvaluationDimension(id: "crust", title: "CRUST & EAR", options: ["Thin & Crisp", "Blistered", "Deep Ear", "Weak Ear", "Thick / Tough", "Scorched Base"], printOptions: ["Soft", "Crisp", "Blistered"]),
            BreadStyleEvaluationDimension(id: "acidity", title: "ACIDITY & FLAVOR", options: ["Mild / Sweet", "Lactic / Balanced", "Tangy", "Harsh / Over-Sour"], printOptions: ["Mild", "Balanced", "Tangy"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Crumb Cross-Section",
            .crustAndScore: "Crust & Score / Ear",
            .wholeLoaf: "Whole Loaf Profile",
            .doughInProcess: "Bulk / Dough Texture"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "sourdough-country-75",
                style: .sourdoughBread,
                name: "Country Sourdough (75%)",
                tagline: "Classic 75% hydration · 20% liquid levain · 2% salt",
                input: RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, levainHydration: 100, saltPercent: 2.0, breadStyle: .sourdoughBread, prefermentType: .sourdoughLevain),
                loafCount: 2,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Levain Build", instruction: "Refresh 100% levain 1:2:2 at 25°C for 4.5–5h until tripled and domed."),
                    BakingProcessStep(phase: "Autolyse", instruction: "Hydrate net flour and net water (32°C) for 45 min."),
                    BakingProcessStep(phase: "Mix", instruction: "Mix in ripe levain and salt to medium gluten development (target FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C to 55–60% rise (~4.5h) with 3 coil folds spaced 30 min apart."),
                    BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide into 2 × 885 g loaves, preshape gently, and rest 25 min."),
                    BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Shape taut batards into cane bannetons; cold retard 14–16h at 4°C."),
                    BakingProcessStep(phase: "Score & Bake", instruction: "Bake in preheated 250°C Dutch oven 20 min covered, then 20 min uncovered at 220°C.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Open & airy", targetCrust: "Thin & crispy", flavorProfile: "Balanced tang", scheduleConstraints: "4h bulk, 14–16h cold retard")
            ),
            BreadStyleStarterPreset(
                id: "sourdough-open-82",
                style: .sourdoughBread,
                name: "High-Hydration Open Crumb (82%)",
                tagline: "82% hydration · 18% levain · Bassinage method",
                input: RecipeInput(flourGrams: 500, waterPercent: 82, levainPercent: 18, levainHydration: 100, saltPercent: 2.1, breadStyle: .sourdoughBread, prefermentType: .sourdoughLevain),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Autolyse", instruction: "Hydrate net flour with 90% of net water (30°C) for 60 min, reserving 10% for bassinage."),
                    BakingProcessStep(phase: "Mix & Bassinage", instruction: "Mix in ripe levain, then slowly drizzle reserved water with salt until dough clears bowl (FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment to 50–60% rise (~4h at 24°C) with 1 lamination + 3 gentle coil folds."),
                    BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Preshape lightly (20 min rest), stitch-shape into oval banneton, and cold retard 14–16h at 4°C."),
                    BakingProcessStep(phase: "Score & Bake", instruction: "Bake at 250°C covered 20 min with 2 ice cubes, then 22 min uncovered at 220°C.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Custardy & wild", targetCrust: "Thick & blistered", flavorProfile: "Mild & lactic", scheduleConstraints: "4h bulk, 14–16h cold retard")
            ),
            BreadStyleStarterPreset(
                id: "sourdough-stiff-levain-72",
                style: .sourdoughBread,
                name: "Mild Stiff-Levain Boule (72%)",
                tagline: "72% hydration · 15% stiff levain @ 60% hydr · Creamy lactic flavor",
                input: RecipeInput(flourGrams: 900, waterPercent: 72, levainPercent: 15, levainHydration: 60, saltPercent: 2.0, breadStyle: .sourdoughBread, prefermentType: .sourdoughLevain),
                loafCount: 2,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Stiff Levain Build", instruction: "Build 60% hydration stiff levain at 26°C for 5–6h until 2.5× volume with sweet dairy aroma."),
                    BakingProcessStep(phase: "Autolyse & Mix", instruction: "Autolyse net flour & water 45 min, then tear stiff levain into pieces and mix with salt (FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk ferment 4h at 22°C to 60% rise with 3 stretch-and-folds."),
                    BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Divide, preshape 25 min, shape boules, and cold retard 12–16h at 4°C."),
                    BakingProcessStep(phase: "Score & Bake", instruction: "Bake at 250°C covered 20 min, then 20 min uncovered at 225°C.")
                ]),
                metadataDefaults: BakingContext(levainState: "At peak (2.5–3×)", targetCrumb: "Even & tender", targetCrust: "Thin & crispy", flavorProfile: "Mild & lactic")
            )
        ]
    )

    // MARK: - 2. Regular Bread

    private static let regularBreadTemplate = BreadStyleTemplate(
        id: .regularBread,
        displayName: "Regular Bread",
        shortName: "Regular",
        tagline: "Dependable everyday yeasted, poolish, or hybrid artisan loaves",
        highlightSummary: "65–74% hydr · Yeast or Hybrid · Same-day or overnight",
        systemImage: "birthday.cake.fill",
        printFormulaHeader: "ARTISAN BREAD FORMULA",
        unitLabelSingular: "loaf",
        unitLabelPlural: "loaves",
        primarySlots: [.yeast, .salt],
        optionalSlots: [.preferment, .fat, .sweetener, .dairy, .inclusions],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .poolish, .pateFermentee, .sourdoughLevain, .biga],
        defaultFatKind: .butter,
        fatQuickPercents: [2, 4, 6],
        defaultSweetenerKind: .sugar,
        sweetenerQuickPercents: [1, 2, 4],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: .tangzhong,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .pieceCount,
        supportedGeometryModes: [.pieceCount, .tinVolume],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 2, targetPieceWeightGrams: 800),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Banneton or oiled bowl",
            bakingSetup: "Preheated Dutch oven or stone at 235°C with steam"
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 58...80,
            useEffectiveLiquidHydration: true,
            saltRange: 1.6...2.4,
            maxPFFPercent: 45,
            instantYeastRange: 0.1...1.5,
            lowHydrationHint: "Hydration below 58% yields a dense everyday loaf unless adding milk/fat.",
            highHydrationHint: "Above 80% hydration behaves like ciabatta—ensure strong bread flour and folds.",
            saltRangeHint: "Everyday yeasted breads perform best at 1.8% – 2.2% salt."
        ),
        metadataChips: BreadStyleMetadataChips(
            proofingVessels: ["Banneton", "Linen-lined bowl", "Baking sheet / parchment", "Loaf tin"],
            bakingSetups: [
                "Dutch oven 240°C (18m on / 20m off @ 215°C)",
                "Baking stone 235°C + steam tray",
                "Conventional oven 220°C on sheet pan"
            ],
            flourExamples: [
                "100% bread flour (12% protein)",
                "80% bread flour / 20% whole wheat",
                "100% French T65 or German Type 550"
            ],
            prefermentStates: ["Poolish bubbly & domed", "Pâte fermentée chilled overnight", "Active levain at peak"],
            targetCrumbs: ["Even & tender", "Soft & sliceable", "Light & open"],
            targetCrusts: ["Crisp & golden", "Thin & tender", "Rustic crackly"],
            flavorProfiles: ["Clean & wheaty", "Sweet & malty", "Subtle preferment depth"],
            scheduleConstraints: ["Same-day (4–5h total)", "Overnight poolish", "Overnight cold proof"]
        ),
        defaultPhases: ["Mix & Knead", "Bulk Fermentation", "Divide & Preshape", "Shape & Final Proof", "Score & Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Mix & Knead", instruction: "Combine flour, water (28°C), yeast, and salt; knead 8–10 min to smooth windowpane (target FDT 25°C)."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment covered at 22°C for 1.5–2h until nearly doubled, with 1 fold at 45 min."),
            BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide cleanly into equal pieces, round lightly, and rest 20 min covered."),
            BakingProcessStep(phase: "Shape & Final Proof", instruction: "Shape taut loaves and proof 50–70 min at room temp until poke test springs back slowly."),
            BakingProcessStep(phase: "Score & Bake", instruction: "Score cleanly and bake at 235°C with steam for 15 min, then 20 min at 215°C until golden and hollow-sounding (96°C core).")
        ],
        styleMetricLabel: "CORE TEMP",
        styleMetricPlaceholder: "e.g. 96°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "crumb", title: "CRUMB STRUCTURE", options: ["Even & Soft", "Light & Open", "Tight", "Crumbly / Dry", "Dense"], printOptions: ["Tight", "Even", "Open"]),
            BreadStyleEvaluationDimension(id: "crust", title: "CRUST", options: ["Crisp & Golden", "Soft & Thin", "Thick / Chewy", "Pale"], printOptions: ["Soft", "Golden", "Crisp"]),
            BreadStyleEvaluationDimension(id: "flavor", title: "FLAVOR & AROMA", options: ["Clean & Wheaty", "Rich Preferment", "Bland", "Yeasty"], printOptions: ["Mild", "Wheaty", "Yeasty"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Crumb Slice",
            .crustAndScore: "Crust & Score",
            .wholeLoaf: "Whole Loaf",
            .doughInProcess: "Kneaded / Risen Dough"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "regular-everyday-70",
                style: .regularBread,
                name: "Everyday Crusty Yeasted Loaf (70%)",
                tagline: "70% hydration · 0.6% IDY · 2% salt · Same-day 4.5h",
                input: RecipeInput(flourGrams: 800, waterPercent: 70, yeastPercent: 0.6, yeastType: .instantDry, saltPercent: 2.0, breadStyle: .regularBread, prefermentType: .straightDough),
                loafCount: 2,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Knead", instruction: "Mix flour, 30°C water, instant yeast, and salt; knead 8 min until elastic (FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 1.5–2h at 22°C with 1 stretch-and-fold at 45 min until doubled."),
                    BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide into 2 × 690 g loaves, round gently, and rest 20 min."),
                    BakingProcessStep(phase: "Shape & Final Proof", instruction: "Shape taut oval loaves and proof 55–65 min until puffy."),
                    BakingProcessStep(phase: "Score & Bake", instruction: "Bake at 235°C with steam 15 min, then 20 min at 215°C to 96°C core.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Even & tender", targetCrust: "Crisp & golden", flavorProfile: "Clean & wheaty", scheduleConstraints: "Same-day (4–5h total)")
            ),
            BreadStyleStarterPreset(
                id: "regular-hybrid-72",
                style: .regularBread,
                name: "Hybrid Levain + Yeast Loaf (72%)",
                tagline: "72% hydration · 15% levain + 0.2% IDY · Reliable schedule + sourdough depth",
                input: RecipeInput(flourGrams: 1000, waterPercent: 72, yeastPercent: 0.2, yeastType: .instantDry, levainPercent: 15, levainHydration: 100, saltPercent: 2.0, breadStyle: .regularBread, prefermentType: .sourdoughLevain),
                loafCount: 2,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Autolyse & Mix", instruction: "Rest net flour and net water 30 min, then mix in ripe levain, 0.2% instant yeast, and salt (FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk ferment 2.5–3h at 22°C to 65% rise with 2 folds spaced 40 min apart."),
                    BakingProcessStep(phase: "Divide & Shape", instruction: "Divide into 2 loaves, preshape 20 min, and shape into bannetons."),
                    BakingProcessStep(phase: "Cold Proof", instruction: "Cold retard 10–14h at 4°C (or proof 60 min at room temp for same-day bake)."),
                    BakingProcessStep(phase: "Score & Bake", instruction: "Bake at 245°C covered 20 min, then 18–20 min uncovered at 220°C.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Light & open", targetCrust: "Crisp & golden", flavorProfile: "Subtle preferment depth", scheduleConstraints: "Overnight cold proof")
            )
        ]
    )

    // MARK: - 3. Sourdough Pizza

    private static let sourdoughPizzaTemplate = BreadStyleTemplate(
        id: .sourdoughPizza,
        displayName: "Sourdough Pizza",
        shortName: "Sourdough Pizza",
        tagline: "Naturally leavened Neapolitan, Canotto & Roman Teglia pizza powered by active levain",
        highlightSummary: "62–80% hydr · Levain 10–25% · Dough balls & Ø cm · Wild-ferment cornicione",
        systemImage: "flame.circle.fill",
        printFormulaHeader: "SOURDOUGH PIZZA FORMULA",
        unitLabelSingular: "dough ball",
        unitLabelPlural: "dough balls",
        primarySlots: [.preferment, .salt, .fat],
        optionalSlots: [.yeast, .sweetener, .finishing],
        defaultPrefermentType: .sourdoughLevain,
        supportedPrefermentTypes: [.sourdoughLevain, .straightDough],
        defaultFatKind: .oliveOil,
        fatQuickPercents: [0, 2, 3, 5],
        defaultSweetenerKind: .sugar,
        sweetenerQuickPercents: [1, 2],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: nil,
        defaultSaltQuickPercent: 2.6,
        defaultGeometryMode: .pizzaRound,
        supportedGeometryModes: [.pizzaRound, .pizzaPan, .pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 260, diameterCm: 30, densityFactor: 0.37, wasteMarginPercent: 2.0),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Covered dough ball proofing box",
            bakingSetup: "Baking steel 290°C + broiler (or pizza oven 450°C deck)",
            defaultGeometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 260, diameterCm: 30, densityFactor: 0.37, wasteMarginPercent: 2.0)
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 58...85,
            useEffectiveLiquidHydration: true,
            saltRange: 2.0...3.2,
            maxPFFPercent: 30,
            instantYeastRange: 0.02...0.5,
            lowHydrationHint: "Below 58% hydration makes sourdough pizza stiff to hand-stretch and slows wild levain expansion.",
            highHydrationHint: "Above 85% hydration is ultra-wet (Roman Teglia/Pala); requires strong W 320+ flour and young, low-acid levain.",
            saltRangeHint: "Sourdough pizza doughs perform best at 2.2% – 3.0% salt to strengthen gluten against wild-ferment acidity."
        ),
        metadataChips: BreadStyleMetadataChips(
            ambientTempPresets: ["19°C", "21°C", "23°C", "25°C"],
            coldRetardTempPresets: ["3°C", "4°C", "5°C", "6°C"],
            waterTempPresets: ["18°C", "22°C", "26°C", "30°C"],
            proofingVessels: ["Dough proofing box", "Individual oiled round tubs", "30×40 cm blue-steel teglia pan"],
            bakingSetups: [
                "Pizza oven 450°C deck (60–90 sec)",
                "Home oven 290°C baking steel + top broiler (4–5 min)",
                "Home oven 250°C baking stone (6–7 min)",
                "30×40 cm pan on bottom steel 250°C (12–15 min)"
            ],
            flourExamples: [
                "90% Molino Caputo Nuvola / Cuoco Tipo 00 / 10% Tipo 1 (W 290+)",
                "85% Caputo Pizzeria Tipo 00 / 15% stone-milled whole wheat",
                "90% strong bread flour (W 300+) / 10% semolina rimacinata"
            ],
            prefermentStates: [
                "Young sweet levain @ 2.5× peak (low acid)",
                "Stiff 60% pasta madre / lievito madre @ peak",
                "100% liquid levain 1:2:2 @ 5h (24°C)"
            ],
            targetCrumbs: ["Airy honeycomb cornicione", "Tall puffy canotto rim", "Open blistered Roman teglia"],
            targetCrusts: ["Leopard-spotted & tender", "Crisp charred undercarriage", "Blistered airy pan crust"],
            flavorProfiles: ["Mild sweet wild-ferment", "Complex 24–48h cold retard", "Lactic wheat & toasted char"],
            scheduleConstraints: ["24h cold ferment (recommended)", "48h cold retard (strong W 310+ flour)", "Same-day 10h room ferment"]
        ),
        defaultPhases: ["Levain Build", "Autolyse & Mix", "Bulk Fermentation", "Ball & Box (Staglio)", "Cold Maturation", "Room-Temp Temper", "Stretch, Top & Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Levain Build", instruction: "Refresh levain 1:2:2 (or stiff 60% pasta madre) 4–5h before mixing so it is domed, sweet-smelling, and low in acetic acid."),
            BakingProcessStep(phase: "Autolyse & Mix", instruction: "Autolyse flour and water 30–45 min; incorporate ripe levain, then salt (and optional oil) until smooth (target FDT 24–25°C)."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 3–4h at 22–24°C with 2–3 gentle coil folds spaced 35 min apart until 30–40% risen and airy."),
            BakingProcessStep(phase: "Ball & Box (Staglio)", instruction: "Divide into equal tight dough balls and arrange spaced in a lightly oiled covered proofing box."),
            BakingProcessStep(phase: "Cold Maturation", instruction: "Cold retard 18–36h at 4°C (use strong W 290+ flour so acidity doesn't weaken gluten)."),
            BakingProcessStep(phase: "Room-Temp Temper", instruction: "Temper dough balls 3.5–4.5h at 21–22°C until relaxed, pillowy, and ~19–20°C inside."),
            BakingProcessStep(phase: "Stretch, Top & Bake", instruction: "Hand-stretch on semolina leaving the cornicione untouched, top lightly, and bake 75–90 sec @ 450°C deck (or 4–5 min @ 290°C steel + broiler).")
        ],
        styleMetricLabel: "DECK / STONE",
        styleMetricPlaceholder: "e.g. 430°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "cornicione", title: "CORNICIONE / RIM", options: ["Airy Honeycomb", "Even & Puffy", "Dense / Flat", "Over-Puffed / Hollow"], printOptions: ["Dense", "Airy", "Honeycomb"]),
            BreadStyleEvaluationDimension(id: "undercarriage", title: "UNDERCARRIAGE & CHAR", options: ["Leopard-Spotted", "Crisp Golden", "Pale / Floppy", "Scorched Base"], printOptions: ["Pale", "Crisp", "Leopard"]),
            BreadStyleEvaluationDimension(id: "extensibility", title: "STRETCH & ACIDITY", options: ["Effortless & Mild", "Tight / Snap-Back", "Tearing / Over-Acidic", "Tangy & Balanced"], printOptions: ["Tight", "Balanced", "Acid-Torn"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Cornicione Cross-Section",
            .crustAndScore: "Top & Leoparding",
            .wholeLoaf: "Undercarriage / Base",
            .doughInProcess: "Dough Balls in Box"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "sourdough-pizza-neapolitan-66",
                style: .sourdoughPizza,
                name: "Neapolitan Sourdough Pizza (66% · 15% Levain)",
                tagline: "4 × 260 g balls (Ø 30 cm) · 66% hydr · 15% levain @ 100% · 2.6% salt",
                input: RecipeInput(
                    waterPercent: 66,
                    levainPercent: 15,
                    levainHydration: 100,
                    saltPercent: 2.6,
                    targetDoughWeight: 1061,
                    breadStyle: .sourdoughPizza,
                    prefermentType: .sourdoughLevain,
                    finishingItems: [
                        FinishingSpecItem(name: "Crushed San Marzano Sauce", amountDescription: "~75 g per pizza (300 g total)"),
                        FinishingSpecItem(name: "Fior di Latte Mozzarella", amountDescription: "~85 g per pizza (340 g total)")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 260, diameterCm: 30, densityFactor: 0.37, wasteMarginPercent: 2.0)
                ),
                loafCount: 4,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Levain Build", instruction: "Build 100% liquid levain 1:2:2 for 4–5h at 24°C until domed, aromatic, and sweet (avoid over-ripe acidity)."),
                    BakingProcessStep(phase: "Autolyse & Mix", instruction: "Autolyse Tipo 00/Tipo 1 flour and 24°C water 30 min; mix in 15% ripe levain and 2.6% salt until smooth (FDT 24°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk 3.5h at 22–23°C with 3 coil folds at 30, 60, and 90 min until ~35% risen."),
                    BakingProcessStep(phase: "Ball & Box (Staglio)", instruction: "Divide into 4 × 260 g tight smooth balls and place in lightly oiled proofing box."),
                    BakingProcessStep(phase: "Cold Maturation", instruction: "Cold retard 24h at 4°C."),
                    BakingProcessStep(phase: "Room-Temp Temper", instruction: "Temper at 22°C for 4h until puffy and easily extensible."),
                    BakingProcessStep(phase: "Stretch, Top & Bake", instruction: "Stretch gently to Ø 30 cm, top lightly, bake 75–90 sec at 450°C deck (or 4 min on 290°C baking steel + broiler).")
                ]),
                metadataDefaults: BakingContext(levainState: "Young sweet levain @ 2.5× peak (low acid)", targetCrumb: "Airy honeycomb cornicione", targetCrust: "Leopard-spotted & tender", flavorProfile: "Mild sweet wild-ferment", scheduleConstraints: "24h cold ferment (recommended)")
            ),
            BreadStyleStarterPreset(
                id: "sourdough-pizza-canotto-72",
                style: .sourdoughPizza,
                name: "Contemporary Canotto Sourdough (72% · Stiff Levain)",
                tagline: "4 × 275 g balls (Ø 30 cm) · 72% hydr · 18% stiff levain @ 60% · Tall airy rim",
                input: RecipeInput(
                    waterPercent: 72,
                    levainPercent: 18,
                    levainHydration: 60,
                    saltPercent: 2.6,
                    targetDoughWeight: 1122,
                    breadStyle: .sourdoughPizza,
                    prefermentType: .sourdoughLevain,
                    geometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 275, diameterCm: 30, densityFactor: 0.39, wasteMarginPercent: 2.0)
                ),
                loafCount: 4,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Stiff Levain Build", instruction: "Refresh 60% hydration stiff levain (pasta madre style) 4–5h at 26°C until tripled for lactic sweetness and maximum oven spring."),
                    BakingProcessStep(phase: "Bassinage Mix", instruction: "Mix strong Tipo 00 (W 300+) with 65% cool water and stiff levain; slowly bassinage remaining 7% water with 2.6% salt until silky (FDT 24°C)."),
                    BakingProcessStep(phase: "Bulk & Coil Folds", instruction: "Bulk 3h at 23°C with 3 gentle coil folds spaced 35 min apart."),
                    BakingProcessStep(phase: "Ball & Cold Maturation", instruction: "Divide into 4 × 275 g tight balls; cold retard 24–36h at 4°C."),
                    BakingProcessStep(phase: "Temper & Bake", instruction: "Temper 4h at 22°C; push gas carefully into a wide outer rim and bake 80–90 sec at 440°C deck.")
                ]),
                metadataDefaults: BakingContext(levainState: "Stiff 60% pasta madre / lievito madre @ peak", targetCrumb: "Tall puffy canotto rim", targetCrust: "Leopard-spotted & tender", flavorProfile: "Lactic wheat & toasted char", scheduleConstraints: "24h cold ferment (recommended)")
            ),
            BreadStyleStarterPreset(
                id: "sourdough-pizza-teglia-78",
                style: .sourdoughPizza,
                name: "Sourdough Roman Teglia (78% · 30×40 cm)",
                tagline: "1 × 30×40 cm pan (~700 g) · 78% hydr · 15% levain · 3% EVOO",
                input: RecipeInput(
                    waterPercent: 78,
                    levainPercent: 15,
                    levainHydration: 100,
                    saltPercent: 2.5,
                    targetDoughWeight: 700,
                    breadStyle: .sourdoughPizza,
                    prefermentType: .sourdoughLevain,
                    fatPercent: 3.0,
                    fatKind: .oliveOil,
                    geometrySpec: BatchGeometrySpec(mode: .pizzaPan, unitCount: 1, lengthCm: 40, widthCm: 30, densityFactor: 0.58)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Levain & Bassinage Mix", instruction: "Mix strong W 310+ flour with 70% cool water and 15% young ripe levain; bassinage remaining 8% water, 2.5% salt, then drizzle 3% EVOO."),
                    BakingProcessStep(phase: "Bulk & Cold Retard", instruction: "Perform 3 coil folds over 2.5h at 23°C, then cold mature 24h at 4°C."),
                    BakingProcessStep(phase: "Staglio & Temper", instruction: "Fold gently into a tight rectangle 4–5h before baking and proof at 22°C until doubled and airy."),
                    BakingProcessStep(phase: "Pan Stretch & Bake", instruction: "Press gently into oiled 30×40 cm pan, par-bake 10 min on bottom steel at 250°C with tomato, then 4 min mid-rack with mozzarella.")
                ]),
                metadataDefaults: BakingContext(proofingVessel: "30×40 cm blue-steel teglia pan", bakingSetup: "30×40 cm pan on bottom steel 250°C (12–15 min)", targetCrumb: "Open blistered Roman teglia", targetCrust: "Blistered airy pan crust")
            )
        ]
    )

    // MARK: - 4. Regular Pizza

    private static let regularPizzaTemplate = BreadStyleTemplate(
        id: .regularPizza,
        displayName: "Regular Pizza",
        shortName: "Regular Pizza",
        tagline: "Yeast, Biga & Poolish Neapolitan, NY style & Roman Teglia doughs with ball/pan scaling",
        highlightSummary: "60–80% hydr · Yeast / Biga / Poolish · Dough balls & Ø cm · Cold maturation",
        systemImage: "triangle.circle.fill",
        printFormulaHeader: "PIZZA DOUGH FORMULA",
        unitLabelSingular: "dough ball",
        unitLabelPlural: "dough balls",
        primarySlots: [.yeast, .salt, .fat],
        optionalSlots: [.preferment, .sweetener, .finishing],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .biga, .poolish, .pateFermentee],
        defaultFatKind: .oliveOil,
        fatQuickPercents: [0, 2, 3, 5],
        defaultSweetenerKind: .sugar,
        sweetenerQuickPercents: [1, 2],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: nil,
        defaultSaltQuickPercent: 2.5,
        defaultGeometryMode: .pizzaRound,
        supportedGeometryModes: [.pizzaRound, .pizzaPan, .pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 260, diameterCm: 30, densityFactor: 0.37, wasteMarginPercent: 2.0),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Covered dough ball proofing box",
            bakingSetup: "Baking steel 290°C + broiler (or pizza oven 450°C deck)",
            defaultGeometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 260, diameterCm: 30, densityFactor: 0.37, wasteMarginPercent: 2.0)
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 57...85,
            useEffectiveLiquidHydration: true,
            saltRange: 2.0...3.2,
            maxPFFPercent: 100, // 100% Biga pizza doughs are a classic Italian method!
            instantYeastRange: 0.03...1.2,
            lowHydrationHint: "Below 57% hydration makes hand-stretching stiff and resists cornicione puff.",
            highHydrationHint: "Above 85% hydration is ultra-wet (Roman Pala/Teglia); requires W 320+ flour and chilled water.",
            saltRangeHint: "Pizza doughs traditionally use 2.2% – 3.0% salt (AVPN: 2.8–3.0%) for flavor and gluten tightening."
        ),
        metadataChips: BreadStyleMetadataChips(
            ambientTempPresets: ["18°C", "20°C", "22°C", "24°C"],
            coldRetardTempPresets: ["3°C", "4°C", "5°C", "6°C"],
            waterTempPresets: ["12°C", "16°C", "20°C", "24°C"],
            proofingVessels: ["Dough proofing box", "Individual oiled round tubs", "30×40 cm blue-steel teglia pan"],
            bakingSetups: [
                "Pizza oven 450°C deck (60–90 sec)",
                "Home oven 290°C baking steel + top broiler (4–5 min)",
                "Home oven 250°C baking stone (6–7 min)",
                "30×40 cm pan on bottom steel 250°C (12–15 min)"
            ],
            flourExamples: [
                "100% Molino Caputo Pizzeria Tipo 00 (W 260–270)",
                "100% Caputo Nuvola Super / Cuoco Tipo 00 (W 300+)",
                "90% strong bread flour / 10% semolina rimacinata"
            ],
            prefermentStates: ["Biga 16–24h @ 16–18°C", "Poolish 12–16h @ 4°C", "Straight dough (no preferment)"],
            targetCrumbs: ["Airy honeycomb cornicione", "Thin crisp foldable base", "Tall open Roman teglia"],
            targetCrusts: ["Leopard-spotted & soft", "Crisp golden undercarriage", "Crunchy frico pan edge"],
            flavorProfiles: ["Complex 48–72h cold ferment", "Sweet wheat & charred aroma", "Biga fermented depth"],
            scheduleConstraints: ["24h cold ferment", "48–72h cold maturation", "Same-day 8h room ferment"]
        ),
        defaultPhases: ["Mix & Knead", "Bulk Rest", "Ball & Box (Staglio)", "Cold Maturation", "Room-Temp Temper", "Stretch, Top & Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Mix & Knead", instruction: "Dissolve yeast in cool water (16–20°C), mix flour and salt, knead until smooth & silky (target FDT 22–24°C)."),
            BakingProcessStep(phase: "Bulk Rest", instruction: "Rest covered 1–2h at room temp with 1 slap-and-fold at 20 min until relaxed."),
            BakingProcessStep(phase: "Ball & Box (Staglio)", instruction: "Divide into equal dough balls, form tight smooth spheres, and place spaced in covered proofing box."),
            BakingProcessStep(phase: "Cold Maturation", instruction: "Cold mature 24–48h at 4°C for enzymatic flavor and easy extensibility."),
            BakingProcessStep(phase: "Room-Temp Temper", instruction: "Remove balls from fridge 3–4h before baking so dough reaches 18–20°C and stretches without snapping back."),
            BakingProcessStep(phase: "Stretch, Top & Bake", instruction: "Preheat oven/steel or pizza deck fully. Hand-stretch leaving rim intact, top lightly, and bake 90 sec @ 450°C (or 4–5 min @ 290°C on steel).")
        ],
        styleMetricLabel: "DECK / STONE",
        styleMetricPlaceholder: "e.g. 430°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "cornicione", title: "CORNICIONE / RIM", options: ["Airy Honeycomb", "Even & Puffy", "Dense / Flat", "Over-Puffed / Hollow"], printOptions: ["Dense", "Airy", "Honeycomb"]),
            BreadStyleEvaluationDimension(id: "undercarriage", title: "UNDERCARRIAGE & CHAR", options: ["Leopard-Spotted", "Crisp Golden", "Pale / Floppy", "Scorched Base"], printOptions: ["Pale", "Crisp", "Leopard"]),
            BreadStyleEvaluationDimension(id: "extensibility", title: "STRETCH / EXTENSIBILITY", options: ["Effortless Stretch", "Slight Snap-Back", "Too Elastic / Tight", "Tearing / Overproofed"], printOptions: ["Tight", "Balanced", "Tearing"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Cornicione Cross-Section",
            .crustAndScore: "Top & Leoparding",
            .wholeLoaf: "Undercarriage / Base",
            .doughInProcess: "Dough Balls in Box"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "pizza-neapolitan-65",
                style: .regularPizza,
                name: "Neapolitan Pizza (65% · 48h Cold)",
                tagline: "4 × 260 g balls (Ø 30 cm) · 65% hydr · 2.8% salt · 0.15% IDY",
                input: RecipeInput(
                    waterPercent: 65,
                    yeastPercent: 0.15,
                    yeastType: .instantDry,
                    saltPercent: 2.8,
                    targetDoughWeight: 1061,
                    breadStyle: .regularPizza,
                    prefermentType: .straightDough,
                    finishingItems: [
                        FinishingSpecItem(name: "Crushed San Marzano Sauce", amountDescription: "~75 g per pizza (300 g total)"),
                        FinishingSpecItem(name: "Fior di Latte Mozzarella", amountDescription: "~85 g per pizza (340 g total)")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 4, targetPieceWeightGrams: 260, diameterCm: 30, densityFactor: 0.37, wasteMarginPercent: 2.0)
                ),
                loafCount: 4,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Knead", instruction: "Dissolve 0.15% IDY in 18°C water, mix Tipo 00 flour and 2.8% salt, knead 10 min until smooth (FDT 23°C)."),
                    BakingProcessStep(phase: "Bulk Rest", instruction: "Rest bulk dough 1h at 21°C covered with 1 fold at 20 min."),
                    BakingProcessStep(phase: "Ball & Box (Staglio)", instruction: "Divide into 4 × 260 g tight balls and place in lightly oiled proofing box."),
                    BakingProcessStep(phase: "Cold Maturation", instruction: "Cold ferment 44–48h at 4°C."),
                    BakingProcessStep(phase: "Room-Temp Temper", instruction: "Temper balls at 21°C for 3–4h until relaxed and puffy."),
                    BakingProcessStep(phase: "Stretch, Top & Bake", instruction: "Stretch to Ø 30 cm on semolina, top lightly, bake 75–90 sec at 450°C deck (or 4 min on 290°C steel + broiler).")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Airy honeycomb cornicione", targetCrust: "Leopard-spotted & soft", flavorProfile: "Complex 48–72h cold ferment", scheduleConstraints: "48–72h cold maturation")
            ),
            BreadStyleStarterPreset(
                id: "pizza-ny-style-63",
                style: .regularPizza,
                name: "New York Style Pizza (63% + Oil & Sugar)",
                tagline: "3 × 340 g balls (Ø 35 cm) · 63% hydr · 2.5% EVOO · 1.5% sugar",
                input: RecipeInput(
                    waterPercent: 63,
                    yeastPercent: 0.25,
                    yeastType: .instantDry,
                    saltPercent: 2.3,
                    targetDoughWeight: 1040,
                    breadStyle: .regularPizza,
                    prefermentType: .straightDough,
                    fatPercent: 2.5,
                    fatKind: .oliveOil,
                    sweetenerPercent: 1.5,
                    sweetenerKind: .sugar,
                    geometrySpec: BatchGeometrySpec(mode: .pizzaRound, unitCount: 3, targetPieceWeightGrams: 340, diameterCm: 35, densityFactor: 0.35, wasteMarginPercent: 2.0)
                ),
                loafCount: 3,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Knead", instruction: "Mix bread flour, 18°C water, yeast, sugar, and salt 4 min; drizzle in 2.5% olive oil and knead 6 min until glossy (FDT 23°C)."),
                    BakingProcessStep(phase: "Ball & Cold Maturation", instruction: "Rest 30 min, divide into 3 × 340 g tight balls, and cold ferment 48–72h at 4°C."),
                    BakingProcessStep(phase: "Room-Temp Temper", instruction: "Remove 2.5–3h before baking so dough relaxes to ~19°C."),
                    BakingProcessStep(phase: "Stretch & Bake", instruction: "Stretch to Ø 35 cm, top with sauce & low-moisture mozzarella, bake 5–6 min on preheated 285°C steel.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Thin crisp foldable base", targetCrust: "Crisp golden undercarriage", flavorProfile: "Complex 48–72h cold ferment", scheduleConstraints: "48–72h cold maturation")
            ),
            BreadStyleStarterPreset(
                id: "pizza-roman-teglia-80",
                style: .regularPizza,
                name: "Roman Pizza in Teglia (80% · 30×40 cm)",
                tagline: "1 × 30×40 cm pan (~700 g) · 80% hydr · 3% EVOO · Airy crisp slab",
                input: RecipeInput(
                    waterPercent: 80,
                    yeastPercent: 0.5,
                    yeastType: .instantDry,
                    saltPercent: 2.5,
                    targetDoughWeight: 700,
                    breadStyle: .regularPizza,
                    prefermentType: .straightDough,
                    fatPercent: 3.0,
                    fatKind: .oliveOil,
                    geometrySpec: BatchGeometrySpec(mode: .pizzaPan, unitCount: 1, lengthCm: 40, widthCm: 30, densityFactor: 0.58)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Bassinage", instruction: "Mix strong flour (W 300+) with 70% chilled water (14°C) and yeast; slowly add remaining 10% water, salt, then 3% olive oil."),
                    BakingProcessStep(phase: "Folds & Cold Maturation", instruction: "Perform 3 coil folds over 1h at room temp, then cold mature 24–48h at 4°C."),
                    BakingProcessStep(phase: "Staglio & Temper", instruction: "Fold gently into a tight rectangle 4h before baking and proof at 22°C until doubled and bubbly."),
                    BakingProcessStep(phase: "Pan Stretch & Bake", instruction: "Press gently into oiled 30×40 cm pan, top with tomato, bake 10 min on bottom rack steel at 250°C + 4 min mid-rack with cheese.")
                ]),
                metadataDefaults: BakingContext(proofingVessel: "30×40 cm blue-steel teglia pan", bakingSetup: "30×40 cm pan on bottom steel 250°C (12–15 min)", targetCrumb: "Tall open Roman teglia", targetCrust: "Crisp golden undercarriage")
            )
        ]
    )

    // MARK: - 4. Focaccia

    private static let focacciaTemplate = BreadStyleTemplate(
        id: .focaccia,
        displayName: "Focaccia",
        shortName: "Focaccia",
        tagline: "High-hydration olive-oil pan breads with pan-area scaling & salamoia brine",
        highlightSummary: "72–85% hydr · Olive oil + Brine · Pan area (g/cm²) · Dimple & bake",
        systemImage: "square.grid.3x3.fill",
        printFormulaHeader: "FOCACCIA FORMULA",
        unitLabelSingular: "pan",
        unitLabelPlural: "pans",
        primarySlots: [.yeast, .salt, .fat, .finishing],
        optionalSlots: [.preferment, .sweetener, .inclusions],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .sourdoughLevain, .biga, .poolish],
        defaultFatKind: .oliveOil,
        fatQuickPercents: [4, 6, 8, 10],
        defaultSweetenerKind: .honeyOrSyrup,
        sweetenerQuickPercents: [1, 2],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: nil,
        defaultSaltQuickPercent: 2.3,
        defaultGeometryMode: .focacciaPan,
        supportedGeometryModes: [.focacciaPan, .pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .focacciaPan, unitCount: 1, lengthCm: 40, widthCm: 30, isRoundPan: false, densityFactor: 0.65),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Oiled 30×40 cm aluminum / LloydPan",
            bakingSetup: "230°C bottom-third rack on steel/stone (18–22 min)",
            defaultGeometrySpec: BatchGeometrySpec(mode: .focacciaPan, unitCount: 1, lengthCm: 40, widthCm: 30, isRoundPan: false, densityFactor: 0.65)
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 68...92,
            useEffectiveLiquidHydration: true,
            saltRange: 1.8...2.8,
            maxPFFPercent: 45,
            instantYeastRange: 0.1...1.5,
            lowHydrationHint: "Below 68% hydration yields a denser, bready focaccia rather than an airy, blistered crumb.",
            highHydrationHint: "Above 92% hydration requires W 320+ flour and strong early gluten development before oil addition.",
            saltRangeHint: "Focaccia dough typically uses 2.0% – 2.6% salt (remember salamoia brine or flaky salt adds surface salinity)."
        ),
        metadataChips: BreadStyleMetadataChips(
            proofingVessels: ["Oiled 30×40 cm pan", "23×33 cm (9×13\") pan", "Half-sheet 33×45 cm pan", "Ø 30 cm cast-iron skillet"],
            bakingSetups: [
                "230°C bottom-third rack on steel (18–22 min)",
                "225°C convection middle rack (20–24 min)",
                "240°C deck/stone with direct pan contact (16–18 min)"
            ],
            flourExamples: [
                "100% strong bread flour / Tipo 0 (W 300+)",
                "90% Tipo 00 W300 / 10% semolina rimacinata",
                "85% bread flour / 15% whole wheat or Type 1"
            ],
            prefermentStates: ["At peak (2.5–3×)", "Biga 16h @ 18°C", "Poolish bubbly"],
            targetCrumbs: ["Big wild bubbles", "Soft & pillowy", "Ligurian light & tender"],
            targetCrusts: ["Crisp fried bottom & golden top", "Thin crackly top blisters", "Brine-kissed tender dimples"],
            flavorProfiles: ["Fruity EVOO & sea salt", "Mild lactic sourdough", "Rosemary & olive oil"],
            scheduleConstraints: ["24h cold bulk + 3h pan proof", "Same-day 5h bake", "16h cold pan proof"]
        ),
        defaultPhases: ["Mix & Oil Incorporation", "Bulk & Coil Folds", "Cold Ferment (Optional)", "Pan Transfer & Oil Rest", "Final Pan Proof & Dimple", "Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Mix & Oil Incorporation", instruction: "Mix flour, water (26°C), yeast/levain, and salt until shaggy; rest 20 min, then drizzle in dough olive oil and fold until absorbed."),
            BakingProcessStep(phase: "Bulk & Coil Folds", instruction: "Perform 3–4 gentle coil folds spaced 30 min apart during warm bulk (target FDT 25°C)."),
            BakingProcessStep(phase: "Cold Ferment", instruction: "Cold bulk 16–24h at 4°C for deeper flavor and blistered crust (or continue warm bulk to 75% rise)."),
            BakingProcessStep(phase: "Pan Transfer & Oil Rest", instruction: "Generously oil pan, turn dough in without degassing, fold envelope-style, and rest 30 min before stretching to corners."),
            BakingProcessStep(phase: "Final Pan Proof & Dimple", instruction: "Proof 2–3h at 22–24°C until jiggly and filled with surface bubbles. Drizzle oil/salamoia brine, dimple deeply with oiled fingers, and add flaky salt."),
            BakingProcessStep(phase: "Bake", instruction: "Bake at 230°C on a preheated steel/bottom-third rack for 18–22 min until deep golden with a crisp oil-fried bottom.")
        ],
        styleMetricLabel: "PAN / BASE",
        styleMetricPlaceholder: "e.g. 30×40 cm",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "bubbles", title: "BUBBLE STRUCTURE", options: ["Big Open Bubbles", "Even & Airy", "Tight / Bready", "Collapsed / Overproofed"], printOptions: ["Tight", "Even", "Big Bubbles"]),
            BreadStyleEvaluationDimension(id: "bottom", title: "BOTTOM CRISPNESS", options: ["Shattering Oil-Fried", "Crisp & Golden", "Soft / Pale", "Greasy / Soggy"], printOptions: ["Pale", "Crisp", "Oil-Fried"]),
            BreadStyleEvaluationDimension(id: "surface", title: "TOP & BRINE BALANCE", options: ["Blistered & Balanced", "Tender Brine Dimples", "Too Salty", "Dry Top"], printOptions: ["Dry", "Tender", "Blistered"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Crumb & Bubbles Cut",
            .crustAndScore: "Dimpled Top Crust",
            .wholeLoaf: "Oil-Fried Bottom Base",
            .doughInProcess: "Pan Proof Bubbles"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "focaccia-genovese-74",
                style: .focaccia,
                name: "Ligurian Genovese Focaccia (74% + Salamoia)",
                tagline: "30×40 cm pan (780 g) · 74% hydr · 6% EVOO · Authentic salt-water brine",
                input: RecipeInput(
                    waterPercent: 74,
                    yeastPercent: 0.6,
                    yeastType: .instantDry,
                    saltPercent: 2.2,
                    targetDoughWeight: 780,
                    breadStyle: .focaccia,
                    prefermentType: .straightDough,
                    fatPercent: 6.0,
                    fatKind: .oliveOil,
                    finishingItems: [
                        FinishingSpecItem(name: "Pan Coating Olive Oil", amountDescription: "25 g EVOO evenly across 30×40 cm pan"),
                        FinishingSpecItem(name: "Salamoia Brine Emulsion", amountDescription: "35 g warm water + 25 g EVOO + 4 g sea salt whisked before dimpling")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .focacciaPan, unitCount: 1, lengthCm: 40, widthCm: 30, isRoundPan: false, densityFactor: 0.65)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Oil Incorporation", instruction: "Mix flour, 26°C water, yeast, and salt 5 min; drizzle in 6% EVOO until glossy and supple."),
                    BakingProcessStep(phase: "Bulk & Coil Folds", instruction: "Bulk 2h at 22°C with 3 coil folds spaced 30 min apart (optional 16h cold ferment at 4°C)."),
                    BakingProcessStep(phase: "Pan Transfer & Stretch", instruction: "Turn into oiled 30×40 cm pan, relax 20 min, and gently coax to all corners."),
                    BakingProcessStep(phase: "Final Pan Proof & Dimple", instruction: "Proof 90–120 min until puffy and jiggly. Pour whisked salamoia brine across top and dimple deeply to the pan base."),
                    BakingProcessStep(phase: "Bake", instruction: "Bake at 230°C on bottom-third steel for 18–20 min until crisp golden top and sizzling fried bottom.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Ligurian light & tender", targetCrust: "Brine-kissed tender dimples", flavorProfile: "Fruity EVOO & sea salt", scheduleConstraints: "Same-day 5h bake")
            ),
            BreadStyleStarterPreset(
                id: "focaccia-sourdough-82",
                style: .focaccia,
                name: "Big-Bubble Sourdough Focaccia (82%)",
                tagline: "30×40 cm pan (880 g) · 82% hydr · 20% levain · 5% EVOO · 24h cold bulk",
                input: RecipeInput(
                    waterPercent: 82,
                    levainPercent: 20,
                    levainHydration: 100,
                    saltPercent: 2.4,
                    targetDoughWeight: 880,
                    breadStyle: .focaccia,
                    prefermentType: .sourdoughLevain,
                    fatPercent: 5.0,
                    fatKind: .oliveOil,
                    finishingItems: [
                        FinishingSpecItem(name: "Pan & Top Drizzle EVOO", amountDescription: "30 g pan base + 25 g top drizzle + flaky sea salt & rosemary")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .focacciaPan, unitCount: 1, lengthCm: 40, widthCm: 30, isRoundPan: false, densityFactor: 0.73)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Autolyse & Mix", instruction: "Rest net flour and water 45 min, mix ripe levain and salt, then work in 5% EVOO until smooth."),
                    BakingProcessStep(phase: "Bulk & Coil Folds", instruction: "Ferment 3.5h at 23°C with 4 gentle coil folds spaced 35 min apart."),
                    BakingProcessStep(phase: "Cold Ferment", instruction: "Cold bulk 18–24h at 4°C."),
                    BakingProcessStep(phase: "Pan Proof & Dimple", instruction: "Transfer to oiled 30×40 cm pan, proof 3–4h at 23°C until domed & jiggly, drizzle EVOO, dimple, and sprinkle flaky salt."),
                    BakingProcessStep(phase: "Bake", instruction: "Bake at 230°C on steel 20–24 min until deeply golden and crisp underneath.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Big wild bubbles", targetCrust: "Crisp fried bottom & golden top", flavorProfile: "Mild lactic sourdough", scheduleConstraints: "24h cold bulk + 3h pan proof")
            )
        ]
    )

    // MARK: - 5. Baguette & Ciabatta

    private static let baguetteAndCiabattaTemplate = BreadStyleTemplate(
        id: .baguetteAndCiabatta,
        displayName: "Baguette & Ciabatta",
        shortName: "Baguette",
        tagline: "High-crust lean preferment breads (Poolish / Biga), couche & steam-stone baking",
        highlightSummary: "68–84% hydr · Poolish or Biga · Couche · Stone + heavy steam",
        systemImage: "lines.measurement.horizontal",
        printFormulaHeader: "BAGUETTE / CIABATTA FORMULA",
        unitLabelSingular: "piece",
        unitLabelPlural: "pieces",
        primarySlots: [.preferment, .yeast, .salt],
        optionalSlots: [.fat, .sweetener, .inclusions],
        defaultPrefermentType: .poolish,
        supportedPrefermentTypes: [.poolish, .biga, .sourdoughLevain, .pateFermentee, .straightDough],
        defaultFatKind: .oliveOil,
        fatQuickPercents: [0, 2, 3],
        defaultSweetenerKind: .diastaticMalt,
        sweetenerQuickPercents: [0.3, 0.5],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: nil,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .pieceCount,
        supportedGeometryModes: [.pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 4, targetPieceWeightGrams: 320),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Floured linen baker's couche",
            bakingSetup: "Preheated baking stone/steel 250°C + heavy lava-rock steam"
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 64...88,
            useEffectiveLiquidHydration: true,
            saltRange: 1.8...2.3,
            maxPFFPercent: 60,
            instantYeastRange: 0.1...1.0,
            lowHydrationHint: "Baguettes and ciabatta below 64% hydration struggle to produce irregular open alveoli.",
            highHydrationHint: "Above 88% hydration requires high-W flour and gentle bassinage/folding.",
            saltRangeHint: "French baguettes & Italian ciabatta target 1.9% – 2.2% salt."
        ),
        metadataChips: BreadStyleMetadataChips(
            proofingVessels: ["Floured linen couche", "Perforated baguette tray", "Heavily floured board (ciabatta)"],
            bakingSetups: [
                "Baking steel 250°C + lava-rock steam tray (18–22 min)",
                "Baking stone 245°C + inverted roasting pan dome",
                "Deck oven 250°C w/ 12s steam injection"
            ],
            flourExamples: [
                "100% French Tradition T65 (W 220–250, P/L 0.55)",
                "100% Italian Tipo 0 W 300–320 (Ciabatta)",
                "95% French T65 / 5% stone-milled T80"
            ],
            prefermentStates: ["Poolish 12–16h @ 18°C (domed & bubbly)", "Biga 16–18h @ 16°C (aromatic, 2.5×)", "Liquid levain at peak"],
            targetCrumbs: ["Irregular open alveoli & creamy", "Cavernous ciabatta holes", "Thin-walled crisp & airy"],
            targetCrusts: ["Paper-thin shattering crust", "Pronounced overlapping grignes", "Flour-dusted crisp ciabatta"],
            flavorProfiles: ["Sweet wheat & nutty poolish", "Aromatic Italian biga", "Mild fermented depth"],
            scheduleConstraints: ["Overnight poolish/biga + morning mix", "24h cold bulk (Pointage en Bac)", "Same-day straight dough"]
        ),
        defaultPhases: ["Preferment Build", "Autolyse & Mix", "Bulk Fermentation", "Divide & Preshape", "Shape & Couche Proof", "Score (Grignes) & Steam Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Preferment Build", instruction: "Mix Poolish (100% hydr + 0.1% yeast) or Biga (50% hydr) 14–16h ahead at 17–18°C until domed and fragrant."),
            BakingProcessStep(phase: "Autolyse & Mix", instruction: "Autolyse net flour & water 30 min; mix preferment, remaining yeast, and salt to improved gluten development (FDT 24°C)."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 2–2.5h at 22°C with 2 gentle folds (or cold bulk 16h at 4°C for Pointage en Bac)."),
            BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide cleanly into 320 g pieces, fold gently into loose cylinders, and rest 25 min under linen."),
            BakingProcessStep(phase: "Shape & Couche Proof", instruction: "Roll taut baguettes with tapered ends (or gently cut/dimple ciabatta slippers) and proof 45–60 min on floured couche."),
            BakingProcessStep(phase: "Score & Steam Bake", instruction: "Transfer onto 250°C preheated steel/stone, score 5 overlapping longitudinal grignes, bake 10 min with heavy steam + 10–12 min vented.")
        ],
        styleMetricLabel: "STONE / STEAM",
        styleMetricPlaceholder: "e.g. 250°C + steam",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "alveoli", title: "ALVEOLI & CRUMB", options: ["Irregular & Open", "Cavernous Lace", "Even / Tight", "Gummy"], printOptions: ["Tight", "Open", "Cavernous"]),
            BreadStyleEvaluationDimension(id: "crust_grigne", title: "CRUST & GRIGNE", options: ["Thin & Shattering", "Crisp Blistered", "Opened Grignes", "Torn / Sealed", "Thick / Leathery"], printOptions: ["Soft", "Crisp", "Shattering"]),
            BreadStyleEvaluationDimension(id: "extensibility", title: "SHAPING & TENSION", options: ["Clean Tapered Shape", "Slumped / Flat", "Snapped Back"], printOptions: ["Flat", "Balanced", "Tight"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Alveoli Cross-Section",
            .crustAndScore: "Grignes & Crust Blisters",
            .wholeLoaf: "Full Stick / Slipper",
            .doughInProcess: "Couche Proof"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "baguette-poolish-70",
                style: .baguetteAndCiabatta,
                name: "French Tradition Baguette (Poolish · 70%)",
                tagline: "4 × 320 g baguettes · 70% hydr · 40% poolish (20% PFF) · 0.4% IDY",
                input: RecipeInput(
                    waterPercent: 70,
                    yeastPercent: 0.4,
                    yeastType: .instantDry,
                    levainPercent: 40,
                    levainHydration: 100,
                    saltPercent: 2.0,
                    targetDoughWeight: 1280,
                    breadStyle: .baguetteAndCiabatta,
                    prefermentType: .poolish,
                    prefermentYeastPercent: 0.05,
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 4, targetPieceWeightGrams: 320)
                ),
                loafCount: 4,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Poolish Build", instruction: "Mix 100% hydration poolish with 0.05% IDY 14h ahead at 18°C until domed with fine bubbles."),
                    BakingProcessStep(phase: "Autolyse & Mix", instruction: "Autolyse net T65 flour & net water 30 min; add poolish, remaining yeast, and salt (FDT 24°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk ferment 2h at 22°C with 1 fold at 45 min."),
                    BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide into 4 × 320 g pieces, fold into cylinders, rest 25 min."),
                    BakingProcessStep(phase: "Shape & Couche Proof", instruction: "Shape into 38 cm baguettes on floured couche; proof 45–55 min."),
                    BakingProcessStep(phase: "Score & Steam Bake", instruction: "Score 5 overlapping grignes down center third; bake at 250°C on steel 10 min w/ heavy steam + 10 min vented.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Irregular open alveoli & creamy", targetCrust: "Paper-thin shattering crust", flavorProfile: "Sweet wheat & nutty poolish", scheduleConstraints: "Overnight poolish/biga + morning mix")
            ),
            BreadStyleStarterPreset(
                id: "ciabatta-biga-82",
                style: .baguetteAndCiabatta,
                name: "Italian Ciabatta (Biga · 82%)",
                tagline: "4 × 290 g slippers · 82% hydr · 45% stiff biga @ 50% (30% PFF)",
                input: RecipeInput(
                    waterPercent: 82,
                    yeastPercent: 0.5,
                    yeastType: .instantDry,
                    levainPercent: 45,
                    levainHydration: 50,
                    saltPercent: 2.1,
                    targetDoughWeight: 1160,
                    breadStyle: .baguetteAndCiabatta,
                    prefermentType: .biga,
                    prefermentYeastPercent: 0.1,
                    fatPercent: 2.0,
                    fatKind: .oliveOil,
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 4, targetPieceWeightGrams: 290)
                ),
                loafCount: 4,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Biga Build", instruction: "Mix 50% hydration stiff biga with 0.1% yeast until shaggy; ferment 16h at 16–18°C."),
                    BakingProcessStep(phase: "Mix & Bassinage", instruction: "Mix torn biga, net flour, remaining yeast, and 75% of net water until elastic; slowly bassinage remaining water, salt, and 2% olive oil (FDT 24°C)."),
                    BakingProcessStep(phase: "Bulk & Coil Folds", instruction: "Ferment 2.5h at 23°C in oiled tub with 3 gentle coil folds spaced 35 min apart."),
                    BakingProcessStep(phase: "Cut & Proof", instruction: "Turn gently onto heavily floured bench, cut into 4 slippers without degassing, rest 40 min under linen."),
                    BakingProcessStep(phase: "Steam Bake", instruction: "Slide onto 245°C preheated stone with heavy steam for 12 min, then 10 min vented until hollow and crisp.")
                ]),
                metadataDefaults: BakingContext(proofingVessel: "Heavily floured board (ciabatta)", targetCrumb: "Cavernous ciabatta holes", targetCrust: "Flour-dusted crisp ciabatta", flavorProfile: "Aromatic Italian biga")
            )
        ]
    )

    // MARK: - 6. Enriched & Brioche

    private static let enrichedAndBriocheTemplate = BreadStyleTemplate(
        id: .enrichedAndBrioche,
        displayName: "Enriched & Brioche",
        shortName: "Brioche",
        tagline: "Butter-rich brioche, Shokupan milk bread (Tangzhong), challah & soft buns",
        highlightSummary: "Butter · Eggs · Milk · Sugar · Effective hydration · 90–94°C core",
        systemImage: "sun.max.fill",
        printFormulaHeader: "ENRICHED DOUGH FORMULA",
        unitLabelSingular: "piece",
        unitLabelPlural: "pieces",
        primarySlots: [.yeast, .salt, .fat, .sweetener, .eggs, .dairy],
        optionalSlots: [.preferment, .scaldOrSoaker, .inclusions, .finishing],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .sourdoughLevain, .poolish],
        defaultFatKind: .butter,
        fatQuickPercents: [10, 25, 40, 50],
        defaultSweetenerKind: .sugar,
        sweetenerQuickPercents: [6, 10, 15, 20],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: .tangzhong,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .pieceCount,
        supportedGeometryModes: [.pieceCount, .tinVolume],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 8, targetPieceWeightGrams: 95),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Buttered brioche / Pullman tin or parchment sheet",
            bakingSetup: "180°C conventional (22–28 min to 91–93°C core)"
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 54...76,
            useEffectiveLiquidHydration: true,
            saltRange: 1.5...2.3,
            maxPFFPercent: 35,
            instantYeastRange: 0.4...2.5,
            highSugarOsmoticThreshold: 12.0,
            lowHydrationHint: "Effective liquid hydration below 54% (counting milk, eggs & butter water) may produce a tight, dry enriched crumb.",
            highHydrationHint: "Effective liquid hydration above 76% combined with high fat/eggs demands very strong W 340+ flour.",
            saltRangeHint: "Enriched doughs balance sweetness best at 1.6% – 2.2% salt."
        ),
        metadataChips: BreadStyleMetadataChips(
            ambientTempPresets: ["20°C", "22°C", "24°C", "26°C"],
            coldRetardTempPresets: ["2°C", "4°C", "5°C"],
            waterTempPresets: ["14°C", "20°C", "26°C"],
            proofingVessels: ["Buttered Pullman / brioche tin", "Parchment-lined sheet pan (buns)", "Braided on sheet pan (challah)"],
            bakingSetups: [
                "180°C middle rack, egg wash (25–30 min to 92°C core)",
                "190°C burger buns on parchment (14–16 min to 90°C core)",
                "175°C lidded Pullman tin (30–35 min to 93°C core)"
            ],
            flourExamples: [
                "100% strong bread / Manitoba / French Gruau T45 (W 340+)",
                "100% high-protein bread flour (13% protein)",
                "85% bread flour / 15% pastry flour (soft buns)"
            ],
            prefermentStates: ["Sweet stiff levain @ 50–60% hydr", "Milk sponge risen & frothy"],
            targetCrumbs: ["Featherlight & shredding", "Silky cotton-soft", "Rich custardy brioche"],
            targetCrusts: ["Glossy golden egg-wash", "Paper-thin tender", "Soft butter-brushed"],
            flavorProfiles: ["Cultured butter & vanilla", "Milky sweet Shokupan", "Balanced lightly sweet"],
            scheduleConstraints: ["Overnight cold dough chill before shaping", "Same-day Tangzhong bake (5h)"]
        ),
        defaultPhases: ["Tangzhong (Optional)", "Mix Base Dough", "Butter Incorporation", "Bulk & Cold Chill", "Divide & Shape", "Warm Final Proof", "Glaze & Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Mix Base Dough", instruction: "Mix flour, chilled milk/water, eggs, sugar, yeast, and salt to full smooth windowpane BEFORE adding butter (keep dough <24°C)."),
            BakingProcessStep(phase: "Butter Incorporation", instruction: "Add cool pliable butter (14–16°C) in 3–4 additions on medium speed until dough slaps cleanly off bowl sides with glossy sheen."),
            BakingProcessStep(phase: "Bulk & Cold Chill", instruction: "Bulk ferment 1h at 24°C, then chill 8–16h at 4°C so butter firms up for clean shaping."),
            BakingProcessStep(phase: "Divide & Shape", instruction: "Divide cold dough, shape taut rounds/braids/rolls, and arrange in buttered tins or on parchment."),
            BakingProcessStep(phase: "Warm Final Proof", instruction: "Proof 2–2.5h at 25–27°C (keep below 28°C so butter never melts!) until doubled and jiggly."),
            BakingProcessStep(phase: "Glaze & Bake", instruction: "Brush gently with egg wash and bake at 180°C for 24–28 min until deep golden and 91–93°C internal core temp.")
        ],
        styleMetricLabel: "CORE TEMP",
        styleMetricPlaceholder: "e.g. 92°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "shred", title: "CRUMB SHRED & SOFTNESS", options: ["Cotton-Soft Shred", "Tender & Even", "Dry / Cakey", "Dense / Heavy"], printOptions: ["Dense", "Tender", "Cotton Shred"]),
            BreadStyleEvaluationDimension(id: "emulsion", title: "BUTTER EMULSION", options: ["Clean Emulsion", "Slight Butter Weep", "Greasy / Separated"], printOptions: ["Clean", "Slight Weep", "Greasy"]),
            BreadStyleEvaluationDimension(id: "glaze", title: "CRUST & GLAZE", options: ["Glossy Golden", "Thin & Soft", "Over-Browned", "Pale"], printOptions: ["Pale", "Golden", "Dark"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Crumb Pull / Shred",
            .crustAndScore: "Glossy Glaze & Color",
            .wholeLoaf: "Loaf / Bun Shape",
            .doughInProcess: "Windowpane / Emulsion"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "enriched-brioche-50",
                style: .enrichedAndBrioche,
                name: "Classic Brioche (50% Butter · 50% Eggs)",
                tagline: "2 × 550 g loaves · 50% butter · 50% whole eggs · 12% milk · 12% sugar",
                input: RecipeInput(
                    flourGrams: 500,
                    waterPercent: 0,
                    yeastPercent: 1.5,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    breadStyle: .enrichedAndBrioche,
                    prefermentType: .straightDough,
                    fatPercent: 50,
                    fatKind: .butter,
                    sweetenerPercent: 12,
                    sweetenerKind: .sugar,
                    eggPercent: 50,
                    eggKind: .wholeEgg,
                    dairyPercent: 12,
                    dairyKind: .wholeMilk,
                    finishingItems: [
                        FinishingSpecItem(name: "Egg Wash", amountDescription: "1 egg yolk + 15 g milk + pinch salt")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 2, lengthCm: 21, widthCm: 11, heightCm: 7, densityFactor: 0.34)
                ),
                loafCount: 2,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix Base Dough", instruction: "Mix strong flour (W 340+), chilled milk, cold eggs, sugar, osmotolerant IDY, and salt 10 min until full windowpane (<23°C)."),
                    BakingProcessStep(phase: "Butter Incorporation", instruction: "Add 250 g pliable 15°C butter in 4 additions over 8–10 min until dough is glossy, elastic, and pulls cleanly from the bowl."),
                    BakingProcessStep(phase: "Bulk & Cold Chill", instruction: "Bulk ferment 60 min at 24°C, fold once, and refrigerate overnight (12–16h at 4°C)."),
                    BakingProcessStep(phase: "Divide & Shape", instruction: "Divide cold dough into Nanterre balls or braided loaves in buttered tins."),
                    BakingProcessStep(phase: "Warm Final Proof", instruction: "Proof 2–2.5h at 26°C (never >28°C) until doubled and wobbly."),
                    BakingProcessStep(phase: "Glaze & Bake", instruction: "Brush with egg wash and bake at 180°C for 25–28 min to 92°C internal core temp.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Rich custardy brioche", targetCrust: "Glossy golden egg-wash", flavorProfile: "Cultured butter & vanilla", scheduleConstraints: "Overnight cold dough chill before shaping")
            ),
            BreadStyleStarterPreset(
                id: "enriched-shokupan-tangzhong",
                style: .enrichedAndBrioche,
                name: "Shokupan Milk Bread (Tangzhong)",
                tagline: "1 × 23×10×10 cm Pullman (~520 g) · 6% Tangzhong · Milk + Butter",
                input: RecipeInput(
                    waterPercent: 30,
                    yeastPercent: 1.0,
                    yeastType: .instantDry,
                    saltPercent: 1.8,
                    targetDoughWeight: 520,
                    breadStyle: .enrichedAndBrioche,
                    prefermentType: .straightDough,
                    fatPercent: 10,
                    fatKind: .butter,
                    sweetenerPercent: 8,
                    sweetenerKind: .sugar,
                    eggPercent: 10,
                    eggKind: .wholeEgg,
                    dairyPercent: 42,
                    dairyKind: .wholeMilk,
                    scaldOrSoaker: ScaldOrSoakerInput(kind: .tangzhong, dryPercentOfTotalFlour: 6, liquidRatioPercent: 500),
                    geometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 23, widthCm: 10, heightCm: 10, directVolumeCm3: 2300, densityFactor: 0.23)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Tangzhong", instruction: "Whisk Tangzhong flour & water over medium heat to 65°C pudding paste (2–3 min); cool to room temp."),
                    BakingProcessStep(phase: "Mix Base Dough", instruction: "Combine net flour, cooled Tangzhong, milk, egg, sugar, yeast, and salt to smooth gluten window."),
                    BakingProcessStep(phase: "Butter Incorporation", instruction: "Knead in soft 10% butter 5 min until silky and elastic (FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 60–75 min at 25°C until doubled."),
                    BakingProcessStep(phase: "Roll & Tin Proof", instruction: "Divide into 3 pieces, roll flat, coil tightly into buttered Pullman tin; proof 60–75 min until dough reaches 1.5 cm below rim."),
                    BakingProcessStep(phase: "Bake", instruction: "Slide lid on and bake at 175°C for 30–32 min to 93°C core; unmold immediately onto rack.")
                ]),
                metadataDefaults: BakingContext(proofingVessel: "Buttered Pullman / brioche tin", bakingSetup: "175°C lidded Pullman tin (30–35 min to 93°C core)", targetCrumb: "Featherlight & shredding", flavorProfile: "Milky sweet Shokupan")
            ),
            BreadStyleStarterPreset(
                id: "enriched-burger-buns",
                style: .enrichedAndBrioche,
                name: "Soft Brioche Burger Buns",
                tagline: "8 × 95 g buns · 12% butter · 12% egg · 55% milk · 6% sugar",
                input: RecipeInput(
                    waterPercent: 10,
                    yeastPercent: 1.0,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 760,
                    breadStyle: .enrichedAndBrioche,
                    prefermentType: .straightDough,
                    fatPercent: 12,
                    fatKind: .butter,
                    sweetenerPercent: 6,
                    sweetenerKind: .sugar,
                    eggPercent: 12,
                    eggKind: .wholeEgg,
                    dairyPercent: 55,
                    dairyKind: .wholeMilk,
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 8, targetPieceWeightGrams: 95)
                ),
                loafCount: 8,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Butter", instruction: "Mix flour, warm milk, water, egg, sugar, yeast, and salt 6 min; knead in soft butter 5 min until supple (FDT 26°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk ferment 60–75 min at 24°C until doubled."),
                    BakingProcessStep(phase: "Divide & Shape Buns", instruction: "Divide into 8 × 95 g taut balls, flatten slightly on parchment-lined tray."),
                    BakingProcessStep(phase: "Final Proof & Bake", instruction: "Proof 50–60 min until puffy, brush egg wash + sesame, bake 14–16 min at 190°C to 90°C core.")
                ]),
                metadataDefaults: BakingContext(proofingVessel: "Parchment-lined sheet pan (buns)", bakingSetup: "190°C burger buns on parchment (14–16 min to 90°C core)", targetCrumb: "Silky cotton-soft")
            )
        ]
    )

    // MARK: - 7. Pan & Sandwich Tin Loaves

    private static let panAndSandwichTemplate = BreadStyleTemplate(
        id: .panAndSandwich,
        displayName: "Pan & Sandwich Tin",
        shortName: "Tin Loaf",
        tagline: "Pullman pain de mie, classic sandwich tins & whole-wheat pan loaves",
        highlightSummary: "Tin volume (g/cm³) · Soft sliceable crumb · Butter/Milk · 94–96°C core",
        systemImage: "rectangle.portrait.fill",
        printFormulaHeader: "PAN LOAF FORMULA",
        unitLabelSingular: "tin loaf",
        unitLabelPlural: "tin loaves",
        primarySlots: [.yeast, .salt, .fat, .sweetener, .dairy],
        optionalSlots: [.preferment, .eggs, .scaldOrSoaker, .inclusions],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .poolish, .sourdoughLevain],
        defaultFatKind: .butter,
        fatQuickPercents: [4, 6, 8, 10],
        defaultSweetenerKind: .honeyOrSyrup,
        sweetenerQuickPercents: [3, 5, 7],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: .tangzhong,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .tinVolume,
        supportedGeometryModes: [.tinVolume, .pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 23, widthCm: 10, heightCm: 10, directVolumeCm3: 2300, densityFactor: 0.26),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Greased 23×10×10 cm Pullman / loaf tin",
            bakingSetup: "190°C middle rack (30–35 min to 94–96°C core)",
            defaultGeometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 23, widthCm: 10, heightCm: 10, directVolumeCm3: 2300, densityFactor: 0.26)
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 58...76,
            useEffectiveLiquidHydration: true,
            saltRange: 1.6...2.3,
            maxPFFPercent: 40,
            instantYeastRange: 0.2...1.8,
            highSugarOsmoticThreshold: 12.0,
            lowHydrationHint: "Below 58% effective hydration yields a dry sandwich crumb that stales quickly.",
            highHydrationHint: "Above 76% effective hydration can cause weak tin sidewalls or keyholing after unmolding.",
            saltRangeHint: "Sandwich & Pullman loaves balance best at 1.8% – 2.2% salt."
        ),
        metadataChips: BreadStyleMetadataChips(
            proofingVessels: ["Pullman tin 23×10×10 cm (lidded)", "1-lb loaf tin (21×11×7 cm)", "1.5-lb loaf tin (25×11×8 cm)"],
            bakingSetups: [
                "190°C open tin, middle rack (32–36 min to 95°C core)",
                "185°C lidded Pullman tin (30–35 min to 94°C core)",
                "200°C w/ 5 min steam, then 185°C (35 min)"
            ],
            flourExamples: [
                "100% bread flour (12% protein)",
                "70% bread flour / 30% whole wheat",
                "85% bread flour / 15% stone-milled spelt"
            ],
            prefermentStates: ["Poolish bubbly (overnight)", "Ripe 100% levain at peak"],
            targetCrumbs: ["Fine even sliceability", "Soft plush sandwich", "Moist whole-grain"],
            targetCrusts: ["Soft golden & thin", "Butter-brushed tender", "Crisp domed crown"],
            flavorProfiles: ["Mild milky & buttery", "Lightly honey-sweet", "Nutty whole wheat"],
            scheduleConstraints: ["Same-day bake (4–5h)", "Overnight cold tin proof"]
        ),
        defaultPhases: ["Mix & Knead", "Bulk Fermentation", "Shape & Tin Load", "Tin Final Proof", "Bake & Unmold"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Mix & Knead", instruction: "Mix flour, warm water/milk, yeast, honey/sugar, and salt 5 min; add soft butter and knead to smooth windowpane (FDT 25°C)."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment covered 75–90 min at 23°C until doubled."),
            BakingProcessStep(phase: "Shape & Tin Load", instruction: "Degass gently into a rectangle matching tin length, roll into a tight uniform cylinder, pinch seam, and set seam-down in greased tin."),
            BakingProcessStep(phase: "Tin Final Proof", instruction: "Proof 55–75 min at 24°C until crowned 2 cm above open rim (or 1.5 cm below lid for Pullman)."),
            BakingProcessStep(phase: "Bake & Unmold", instruction: "Bake at 190°C for 32–35 min to 94–96°C core temp. Unmold immediately onto wire rack so steam escapes without softening sidewalls.")
        ],
        styleMetricLabel: "CORE TEMP",
        styleMetricPlaceholder: "e.g. 95°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "sliceability", title: "CRUMB & SLICEABILITY", options: ["Fine & Even", "Plush & Moist", "Crumbly", "Large Air Pockets"], printOptions: ["Crumbly", "Fine Even", "Plush"]),
            BreadStyleEvaluationDimension(id: "sidewalls", title: "DOME & SIDEWALLS", options: ["Tall Even Dome", "Crisp Square Pullman", "Sidewall Cave-In", "Split Side"], printOptions: ["Caved", "Square", "Tall Dome"]),
            BreadStyleEvaluationDimension(id: "crust", title: "CRUST SOFTNESS", options: ["Soft & Thin", "Light Golden Crisp", "Thick / Dry"], printOptions: ["Soft", "Golden", "Thick"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Center Slice Uniformity",
            .crustAndScore: "Crown / Top Crust",
            .wholeLoaf: "Sidewall Profile",
            .doughInProcess: "Tin Proof Height"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "pan-pullman-mie",
                style: .panAndSandwich,
                name: "Pullman Pain de Mie (23×10×10 cm)",
                tagline: "1 × 2300 ml tin (~600 g) · 65% eff. hydr · Milk · 6% butter · 4% sugar",
                input: RecipeInput(
                    waterPercent: 30,
                    yeastPercent: 0.8,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 600,
                    breadStyle: .panAndSandwich,
                    prefermentType: .straightDough,
                    fatPercent: 6.0,
                    fatKind: .butter,
                    sweetenerPercent: 4.0,
                    sweetenerKind: .sugar,
                    dairyPercent: 40,
                    dairyKind: .wholeMilk,
                    geometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 23, widthCm: 10, heightCm: 10, directVolumeCm3: 2300, densityFactor: 0.26)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Knead", instruction: "Mix bread flour, warm water, milk, sugar, yeast, and salt 5 min; knead in 6% butter until smooth windowpane (FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 75 min at 23°C until doubled."),
                    BakingProcessStep(phase: "Shape & Tin Load", instruction: "Roll into a tight cylinder matching tin width and place seam-down in buttered 23×10×10 cm Pullman tin."),
                    BakingProcessStep(phase: "Tin Final Proof", instruction: "Proof 60–70 min until dough sits 1.5 cm below rim; close lid."),
                    BakingProcessStep(phase: "Bake & Unmold", instruction: "Bake at 185°C for 32 min to 94°C core; unmold immediately and cool 2h before slicing.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Fine even sliceability", targetCrust: "Soft golden & thin", flavorProfile: "Mild milky & buttery")
            ),
            BreadStyleStarterPreset(
                id: "pan-honey-wholewheat",
                style: .panAndSandwich,
                name: "Honey Whole-Wheat Sandwich Tin",
                tagline: "1 × 2200 ml tin (~660 g) · 70% hydr · 5% honey · 5% butter",
                input: RecipeInput(
                    waterPercent: 70,
                    yeastPercent: 0.9,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 660,
                    breadStyle: .panAndSandwich,
                    prefermentType: .straightDough,
                    fatPercent: 5.0,
                    fatKind: .butter,
                    sweetenerPercent: 5.0,
                    sweetenerKind: .honeyOrSyrup,
                    geometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 25, widthCm: 11, heightCm: 8, directVolumeCm3: 2200, densityFactor: 0.30)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Soak & Mix", instruction: "Hydrate flour blend with warm water 30 min so bran softens; mix in honey, yeast, salt, and soft butter (FDT 26°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk ferment 60–75 min at 24°C with 1 fold at 30 min."),
                    BakingProcessStep(phase: "Shape & Tin Proof", instruction: "Shape tightly into greased 1.5-lb tin; proof 50–60 min until crowned 2 cm above rim."),
                    BakingProcessStep(phase: "Bake & Unmold", instruction: "Bake at 190°C for 35 min to 96°C core; brush top with butter and cool on rack.")
                ]),
                metadataDefaults: BakingContext(flourDescription: "60% whole wheat / 40% bread flour", targetCrumb: "Moist whole-grain", flavorProfile: "Lightly honey-sweet")
            )
        ]
    )

    // MARK: - 8. Rye & Whole-Grain Specialty

    private static let ryeAndWholeGrainTemplate = BreadStyleTemplate(
        id: .ryeAndWholeGrain,
        displayName: "Rye & Whole-Grain",
        shortName: "Rye",
        tagline: "German Roggenbrot, Mischbrot & Danish Rugbrød with Sauerteig & Scald/Soaker",
        highlightSummary: "75–95% hydr · Rye Sauerteig · Scald/Soaker · 97–98°C core · 24h cure",
        systemImage: "leaf.circle.fill",
        printFormulaHeader: "RYE & WHOLE-GRAIN FORMULA",
        unitLabelSingular: "loaf",
        unitLabelPlural: "loaves",
        primarySlots: [.preferment, .salt, .scaldOrSoaker],
        optionalSlots: [.yeast, .sweetener, .inclusions],
        defaultPrefermentType: .ryeSauerteig,
        supportedPrefermentTypes: [.ryeSauerteig, .sourdoughLevain, .straightDough],
        defaultFatKind: .butter,
        fatQuickPercents: [2, 3],
        defaultSweetenerKind: .honeyOrSyrup,
        sweetenerQuickPercents: [2, 4, 6],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .buttermilk,
        defaultScaldKind: .seedOrGrainSoaker,
        defaultSaltQuickPercent: 2.1,
        defaultGeometryMode: .tinVolume,
        supportedGeometryModes: [.tinVolume, .pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 30, widthCm: 11, heightCm: 8, directVolumeCm3: 2640, densityFactor: 0.45),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Greased 30 cm rye tin or rye-floured banneton",
            bakingSetup: "250°C w/ heavy steam 15 min → 200°C 45–55 min (97–98°C core)",
            defaultGeometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 30, widthCm: 11, heightCm: 8, directVolumeCm3: 2640, densityFactor: 0.45)
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 68...105,
            useEffectiveLiquidHydration: true,
            saltRange: 1.8...2.5,
            maxPFFPercent: 65, // High acidified rye PFF (35–55%) is essential to suppress alpha-amylase!
            instantYeastRange: 0.1...1.5,
            lowHydrationHint: "Rye pentosans absorb far more water than wheat; below 68% hydration produces a dry, cracking rye loaf.",
            highHydrationHint: "Above 105% hydration requires tin support and thorough baking to 98°C core + 24h cure.",
            saltRangeHint: "Rye and whole-grain breads shine at 2.0% – 2.3% salt."
        ),
        metadataChips: BreadStyleMetadataChips(
            ambientTempPresets: ["21°C", "24°C", "26°C", "28°C"],
            coldRetardTempPresets: ["4°C", "10°C", "14°C"],
            waterTempPresets: ["35°C", "40°C", "45°C", "95°C (Scald)"],
            proofingVessels: ["Greased 30 cm rye tin", "Pullman tin (Rugbrød)", "Rye-floured cane banneton (Mischbrot)"],
            bakingSetups: [
                "250°C w/ steam 15 min → 200°C 45–50 min (98°C core)",
                "230°C tin loaf 15 min → 190°C 60 min (Rugbrød 98°C core)",
                "250°C Dutch oven 20 min → 205°C 30 min"
            ],
            flourExamples: [
                "70% German Rye Type 1150 / 30% Wheat Type 1050",
                "100% Stone-Milled Wholegrain Rye (Roggenvollkorn)",
                "80% Whole Rye / 20% Cracked Rye + Seeds"
            ],
            prefermentStates: ["1-stage warm Sauerteig (16h @ 26°C)", "Detmolder 3-stage Sauerteig", "Active 100% rye starter @ peak"],
            targetCrumbs: ["Moist dense & cleanly sliceable", "Aromatic fine-pored Mischbrot", "Seed-packed Danish Rugbrød"],
            targetCrusts: ["Rustic cracked rye crust", "Deep malty mahogany", "Thin dark tin crust"],
            flavorProfiles: ["Warm aromatic sour rye", "Malty & seedy Nordic", "Balanced hearty tang"],
            scheduleConstraints: ["Overnight Sauerteig & Soaker + warm mix", "24h post-bake crumb cure required"]
        ),
        defaultPhases: ["Rye Sauerteig Build", "Scald / Seed Soaker", "Warm Mix", "Short Rest & Pan/Shape", "Warm Proof", "Steam Bake", "16–24h Crumb Cure"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Rye Sauerteig Build", instruction: "Build rye Sauerteig 14–16h ahead at 26–28°C so pH drops cleanly to inhibit starch-attack enzymes."),
            BakingProcessStep(phase: "Scald / Seed Soaker", instruction: "Pour boiling water over cracked grains/seeds (Quellstück) or scald flour (Brühstück) and steep covered overnight."),
            BakingProcessStep(phase: "Warm Mix", instruction: "Mix Sauerteig, net rye/wheat flour, warm water (38–42°C), salt, and cooled soaker 6–8 min (no gluten window needed; target FDT 28–30°C)."),
            BakingProcessStep(phase: "Short Rest & Pan Load", instruction: "Rest 20–30 min, then press wet dough evenly into greased tin with wet spatula (or shape wet-handed Mischbrot into banneton)."),
            BakingProcessStep(phase: "Warm Proof", instruction: "Proof 60–90 min at 26–28°C until surface shows fine 2–3 mm fermentation cracks."),
            BakingProcessStep(phase: "Steam Bake", instruction: "Bake at 250°C with heavy steam for 15 min, drop to 200°C for 45–55 min until internal core reaches 97–98°C."),
            BakingProcessStep(phase: "Crumb Cure", instruction: "Cool completely and wrap in linen/waxed paper for 16–24h before slicing so rye starch gels cleanly without gumminess.")
        ],
        styleMetricLabel: "CORE TEMP",
        styleMetricPlaceholder: "e.g. 98°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "crumb_set", title: "CRUMB SET & SLICEABILITY", options: ["Cleanly Sliceable", "Moist & Tight", "Gummy / Starch Attack", "Dry / Crumbly"], printOptions: ["Gummy", "Clean Cut", "Dry"]),
            BreadStyleEvaluationDimension(id: "crust_crack", title: "CRUST & SURFACE CRACKS", options: ["Even Rustic Cracks", "Deep Malty Crust", "Large Blowout Split", "Pale / Soft"], printOptions: ["Pale", "Rustic", "Blowout"]),
            BreadStyleEvaluationDimension(id: "acidity", title: "RYE ACIDITY", options: ["Balanced Aromatic", "Mild / Under-Acidified", "Sharp / Vinegar"], printOptions: ["Mild", "Balanced", "Sharp"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Post-Cure Crumb Cut",
            .crustAndScore: "Surface Cracks & Crust",
            .wholeLoaf: "Loaf / Tin Profile",
            .doughInProcess: "Sauerteig / Proof Cracks"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "rye-mischbrot-7030",
                style: .ryeAndWholeGrain,
                name: "German Roggenmischbrot (70/30)",
                tagline: "1 × 1,050 g loaf · 76% hydr · 45% Rye Sauerteig · 2.1% salt",
                input: RecipeInput(
                    flourGrams: 600,
                    waterPercent: 76,
                    levainPercent: 45,
                    levainHydration: 100,
                    saltPercent: 2.1,
                    breadStyle: .ryeAndWholeGrain,
                    prefermentType: .ryeSauerteig,
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 1, targetPieceWeightGrams: 1068)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Rye Sauerteig Build", instruction: "Build 100% hydration rye Sauerteig 14–16h ahead at 26°C until bubbly and pleasantly tangy."),
                    BakingProcessStep(phase: "Warm Mix", instruction: "Mix Sauerteig, net rye (70%) + wheat (30%), warm 40°C water, and salt 6 min (target FDT 28°C)."),
                    BakingProcessStep(phase: "Short Rest & Shape", instruction: "Rest 30 min, shape round with wet/rye-dusted hands, place seam-down in floured banneton."),
                    BakingProcessStep(phase: "Warm Proof", instruction: "Proof 60–75 min at 26°C until fine surface cracks appear."),
                    BakingProcessStep(phase: "Steam Bake", instruction: "Bake at 250°C with heavy steam 15 min, then 200°C for 35–40 min to 98°C core."),
                    BakingProcessStep(phase: "Crumb Cure", instruction: "Rest 16–24h wrapped in kitchen towel before slicing.")
                ]),
                metadataDefaults: BakingContext(flourDescription: "70% Rye Type 1150 / 30% Wheat Type 1050", targetCrumb: "Aromatic fine-pored Mischbrot", targetCrust: "Rustic cracked rye crust", flavorProfile: "Warm aromatic sour rye")
            ),
            BreadStyleStarterPreset(
                id: "rye-danish-rugbrod",
                style: .ryeAndWholeGrain,
                name: "Danish Seeded Rugbrød (100% Rye + Soaker)",
                tagline: "30 cm tin (~1,200 g) · 88% hydr · 50% Sauerteig · 25% Seed Soaker",
                input: RecipeInput(
                    waterPercent: 88,
                    levainPercent: 50,
                    levainHydration: 100,
                    saltPercent: 2.2,
                    targetDoughWeight: 950,
                    breadStyle: .ryeAndWholeGrain,
                    prefermentType: .ryeSauerteig,
                    sweetenerPercent: 3.0,
                    sweetenerKind: .barleyMaltSyrup,
                    scaldOrSoaker: ScaldOrSoakerInput(kind: .seedOrGrainSoaker, label: "Cracked Rye & Seed Soaker", dryPercentOfTotalFlour: 25, liquidRatioPercent: 100),
                    geometrySpec: BatchGeometrySpec(mode: .tinVolume, unitCount: 1, lengthCm: 30, widthCm: 11, heightCm: 8, directVolumeCm3: 2640, densityFactor: 0.45)
                ),
                loafCount: 1,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Sauerteig & Seed Soaker", instruction: "Refresh rye Sauerteig 14h @ 26°C. Separately steep cracked rye, sunflower, pumpkin & flax seeds in equal-weight boiling water overnight."),
                    BakingProcessStep(phase: "Warm Mix", instruction: "Stir Sauerteig, whole rye flour, warm water, malt syrup, salt, and drained/soaked seeds until uniform thick paste (FDT 28°C)."),
                    BakingProcessStep(phase: "Tin Load & Warm Proof", instruction: "Pack firmly into greased 30 cm tin eliminating air pockets, smooth wet top, dock 15 holes with skewer, proof 2.5–3.5h at 26°C until domed to rim."),
                    BakingProcessStep(phase: "Bake", instruction: "Bake at 210°C for 15 min, then 185°C for 65–70 min until internal core reaches 98°C."),
                    BakingProcessStep(phase: "Crumb Cure", instruction: "Unmold, cool completely, and wrap tightly 24h before slicing razor-thin.")
                ]),
                metadataDefaults: BakingContext(flourDescription: "100% Wholegrain Rye + Cracked Rye/Seed Soaker", targetCrumb: "Seed-packed Danish Rugbrød", flavorProfile: "Malty & seedy Nordic", scheduleConstraints: "24h post-bake crumb cure required")
            )
        ]
    )

    // MARK: - 9. Bagels & Pretzels

    private static let bagelsAndPretzelsTemplate = BreadStyleTemplate(
        id: .bagelsAndPretzels,
        displayName: "Bagels & Pretzels",
        shortName: "Bagels",
        tagline: "Stiff 50–58% boiled/lye doughs with barley malt, cold retard & blistered skin",
        highlightSummary: "52–58% hydr · Malt/Sugar · Boil or Lye Bath · Chewy blistered crust",
        systemImage: "circle.circle.fill",
        printFormulaHeader: "BAGEL / PRETZEL FORMULA",
        unitLabelSingular: "piece",
        unitLabelPlural: "pieces",
        primarySlots: [.yeast, .salt, .sweetener, .finishing],
        optionalSlots: [.preferment, .fat, .inclusions],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .sourdoughLevain, .biga, .poolish],
        defaultFatKind: .butter,
        fatQuickPercents: [0, 3, 5],
        defaultSweetenerKind: .barleyMaltSyrup,
        sweetenerQuickPercents: [2, 3, 5],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .wholeMilk,
        defaultScaldKind: nil,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .pieceCount,
        supportedGeometryModes: [.pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 8, targetPieceWeightGrams: 115),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Parchment-lined sheet tray (covered cold retard)",
            bakingSetup: "230°C baking stone/steel (or bagel boards 4m flipped + 14m)"
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 49...62,
            useEffectiveLiquidHydration: true,
            saltRange: 1.7...2.4,
            maxPFFPercent: 40,
            instantYeastRange: 0.2...1.5,
            lowHydrationHint: "Below 49% hydration is extremely stiff and strains home mixers during kneading.",
            highHydrationHint: "Above 62% hydration causes bagels and pretzels to flatten or lose clean ring definition in the bath.",
            saltRangeHint: "Bagels & pretzels target 1.8% – 2.2% salt (remember pretzel salt is added externally)."
        ),
        metadataChips: BreadStyleMetadataChips(
            ambientTempPresets: ["19°C", "21°C", "23°C"],
            coldRetardTempPresets: ["3°C", "4°C", "5°C"],
            waterTempPresets: ["20°C", "24°C", "28°C"],
            proofingVessels: ["Covered parchment sheet tray", "Oiled proofing box"],
            bakingSetups: [
                "230°C preheated stone/steel (16–18 min)",
                "235°C burlap bagel boards (4m face down, flip 14m)",
                "220°C convection sheet pan (pretzels 13–15 min)"
            ],
            flourExamples: [
                "100% high-gluten bread flour (13.5–14% protein)",
                "100% strong bread flour (12.5% protein)",
                "100% German Wheat Type 550 (Laugenbrezeln)"
            ],
            prefermentStates: ["Stiff 60% levain @ peak", "Biga 16h @ 18°C"],
            targetCrumbs: ["Dense & chewy NY bagel", "Soft pillowy pretzel interior", "Fine tight crumb"],
            targetCrusts: ["Glossy micro-blistered skin", "Deep mahogany lye sheen", "Crisp seeded exterior"],
            flavorProfiles: ["Sweet barley malt depth", "Authentic alkaline lye", "Mild sourdough tang"],
            scheduleConstraints: ["Shape & cold retard 16–24h, boil & bake AM", "Same-day pretzel bath & bake"]
        ),
        defaultPhases: ["Stiff Mix & Knead", "Short Bulk Rest", "Divide & Shape Rings/Twists", "Cold Retard", "Boil / Lye Bath", "Top & Bake"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Stiff Mix & Knead", instruction: "Mix high-gluten flour, water (24°C), malt/sugar, yeast, and salt; knead 10–12 min until smooth, dense, and silky (FDT 24°C)."),
            BakingProcessStep(phase: "Short Bulk Rest", instruction: "Rest covered 30–45 min at room temp so dough relaxes slightly without over-inflating."),
            BakingProcessStep(phase: "Divide & Shape", instruction: "Divide into equal 115 g pieces, roll taut ropes or poke-and-stretch clean rings/pretzels, and arrange on parchment tray."),
            BakingProcessStep(phase: "Cold Retard", instruction: "Proof 30 min at room temp (until float-test ready), then cold retard covered 14–24h at 4°C for micro-blisters."),
            BakingProcessStep(phase: "Boil / Lye Bath", instruction: "Boil bagels 45–60 sec per side in simmering water + barley malt syrup (or dip chilled pretzels 15–20 sec in 3–4% food-grade lye bath)."),
            BakingProcessStep(phase: "Top & Bake", instruction: "Dip wet bagels in seeds (or slash pretzel bellies + coarse salt) and bake at 230°C on steel/stone 16–18 min until deep mahogany.")
        ],
        styleMetricLabel: "BATH TIME/°C",
        styleMetricPlaceholder: "e.g. 45s/side boil",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "chew", title: "CHEW & CRUMB DENSITY", options: ["Classic NY Chew", "Tender Pretzel", "Too Bready / Airy", "Tough / Rubber"], printOptions: ["Bready", "Chewy", "Tough"]),
            BreadStyleEvaluationDimension(id: "skin", title: "SKIN SHEEN & BLISTERS", options: ["Glossy Micro-Blisters", "Deep Mahogany Lye", "Dull / Matte", "Wrinkled Skin"], printOptions: ["Matte", "Glossy", "Blistered"]),
            BreadStyleEvaluationDimension(id: "shape", title: "RING / BELLY SHAPE", options: ["Clean Plump Ring", "High Pretzel Belly", "Collapsed / Flat", "Closed Hole"], printOptions: ["Flat", "Plump", "High Belly"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Ring / Belly Crumb Cut",
            .crustAndScore: "Glossy Blistered Skin",
            .wholeLoaf: "Whole Batch Shape",
            .doughInProcess: "Float Test / Bath"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "bagels-ny-malt-55",
                style: .bagelsAndPretzels,
                name: "NY Malt-Boiled Bagels (55%)",
                tagline: "8 × 115 g bagels · 55% hydr · 3% barley malt · 0.5% IDY · 18h cold retard",
                input: RecipeInput(
                    waterPercent: 55,
                    yeastPercent: 0.5,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 920,
                    breadStyle: .bagelsAndPretzels,
                    prefermentType: .straightDough,
                    sweetenerPercent: 3.0,
                    sweetenerKind: .barleyMaltSyrup,
                    finishingItems: [
                        FinishingSpecItem(name: "Simmering Malt Boil Bath", amountDescription: "3 L water + 30 g barley malt syrup (45 sec per side)")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 8, targetPieceWeightGrams: 115)
                ),
                loafCount: 8,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Stiff Mix & Knead", instruction: "Mix high-gluten flour (13.5%+), 24°C water, 3% barley malt syrup, yeast, and salt; knead 10–12 min until dense and smooth (FDT 24°C)."),
                    BakingProcessStep(phase: "Short Bulk Rest", instruction: "Rest covered 30 min at 21°C."),
                    BakingProcessStep(phase: "Divide & Shape Rings", instruction: "Divide into 8 × 115 g pieces, roll 22 cm ropes, lock ends around palm, and proof 30–40 min until one passes float test."),
                    BakingProcessStep(phase: "Cold Retard", instruction: "Cover tightly and cold retard 16–20h at 4°C."),
                    BakingProcessStep(phase: "Malt Boil Bath", instruction: "Boil cold bagels 45 sec per side in simmering water with 30 g barley malt syrup; drain on rack."),
                    BakingProcessStep(phase: "Seed & Bake", instruction: "Dip in sesame/everything seeds and bake at 230°C on steel 16–18 min until deeply blistered and mahogany.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Dense & chewy NY bagel", targetCrust: "Glossy micro-blistered skin", flavorProfile: "Sweet barley malt depth")
            ),
            BreadStyleStarterPreset(
                id: "pretzels-bavarian-54",
                style: .bagelsAndPretzels,
                name: "Bavarian Laugenbrezeln (54% + 4% Butter)",
                tagline: "8 × 90 g pretzels · 54% hydr · 4% butter · 1% malt · 3.5% lye dip",
                input: RecipeInput(
                    waterPercent: 54,
                    yeastPercent: 0.7,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 720,
                    breadStyle: .bagelsAndPretzels,
                    prefermentType: .straightDough,
                    fatPercent: 4.0,
                    fatKind: .butter,
                    sweetenerPercent: 1.0,
                    sweetenerKind: .barleyMaltSyrup,
                    finishingItems: [
                        FinishingSpecItem(name: "Alkaline Lye Bath (Lauge)", amountDescription: "3.5% food-grade NaOH solution (15–20 sec dip, wear gloves) + coarse pretzel salt")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 8, targetPieceWeightGrams: 90)
                ),
                loafCount: 8,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Stiff Mix & Knead", instruction: "Mix Type 550 flour, cool 20°C water, yeast, malt, salt, and 4% soft butter 8 min until smooth and firm (FDT 23°C)."),
                    BakingProcessStep(phase: "Short Rest & Twist", instruction: "Rest 20 min, divide 8 × 90 g, roll 55 cm tapered ropes with thick belly, twist into pretzels."),
                    BakingProcessStep(phase: "Proof & Chill Skin", instruction: "Proof 30 min at room temp, then chill uncovered 45 min at 4°C so a dry skin forms for dipping."),
                    BakingProcessStep(phase: "Lye Bath & Slash", instruction: "Dip cold pretzels 15–20 sec in 3.5% cold lye bath (gloves!), drain on parchment, slash belly deeply, sprinkle pretzel salt."),
                    BakingProcessStep(phase: "Bake", instruction: "Bake at 220°C for 13–15 min until deep chestnut mahogany with bright white belly burst.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Soft pillowy pretzel interior", targetCrust: "Deep mahogany lye sheen", flavorProfile: "Authentic alkaline lye")
            )
        ]
    )

    // MARK: - 10. Flatbreads

    private static let flatbreadsTemplate = BreadStyleTemplate(
        id: .flatbreads,
        displayName: "Flatbreads",
        shortName: "Flatbreads",
        tagline: "Pocket pita, yogurt-ghee skillet naan & crisp lavash with high-heat puff workflow",
        highlightSummary: "62–72% eff. hydr · Yogurt/Oil · Roll thin · High-heat skillet / stone",
        systemImage: "circle.dashed.inset.filled",
        printFormulaHeader: "FLATBREAD FORMULA",
        unitLabelSingular: "flatbread",
        unitLabelPlural: "flatbreads",
        primarySlots: [.yeast, .salt, .fat, .dairy],
        optionalSlots: [.preferment, .sweetener, .finishing],
        defaultPrefermentType: .straightDough,
        supportedPrefermentTypes: [.straightDough, .sourdoughLevain],
        defaultFatKind: .gheeOrOil,
        fatQuickPercents: [3, 5, 8],
        defaultSweetenerKind: .sugar,
        sweetenerQuickPercents: [1, 2, 3],
        defaultEggKind: .wholeEgg,
        defaultDairyKind: .yogurt,
        defaultScaldKind: nil,
        defaultSaltQuickPercent: 2.0,
        defaultGeometryMode: .pieceCount,
        supportedGeometryModes: [.pieceCount],
        defaultGeometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 6, targetPieceWeightGrams: 95),
        defaultEquipment: StyleEquipmentDefaults(
            proofingVessel: "Covered dough tray / kitchen towel",
            bakingSetup: "260°C preheated cast-iron skillet or baking steel (2–3 min)"
        ),
        advisoryProfile: BreadStyleAdvisoryProfile(
            hydrationRange: 56...76,
            useEffectiveLiquidHydration: true,
            saltRange: 1.5...2.3,
            maxPFFPercent: 35,
            instantYeastRange: 0.2...1.8,
            lowHydrationHint: "Below 56% effective hydration resists rolling thin and inhibits steam-pocket puffing.",
            highHydrationHint: "Above 76% effective hydration becomes sticky to roll on the bench without excessive dusting flour.",
            saltRangeHint: "Flatbreads balance best at 1.6% – 2.2% salt."
        ),
        metadataChips: BreadStyleMetadataChips(
            ambientTempPresets: ["20°C", "22°C", "24°C", "26°C"],
            coldRetardTempPresets: ["4°C", "6°C"],
            waterTempPresets: ["28°C", "34°C", "38°C"],
            proofingVessels: ["Covered bowl & floured towel", "Oiled dough box"],
            bakingSetups: [
                "260°C preheated steel/stone (2–3 min full pocket puff)",
                "Smoking-hot cast-iron skillet (60–90 sec/side)",
                "Pizza oven 380°C deck (60–90 sec)"
            ],
            flourExamples: [
                "100% all-purpose / Tipo 0 (11–11.5% protein)",
                "80% bread flour / 20% whole wheat",
                "100% French T55 / German Type 550"
            ],
            prefermentStates: ["Active 100% levain", "Unfed sourdough discard"],
            targetCrumbs: ["Full hollow steam pocket", "Soft pillowy blistered naan", "Thin pliable wrap"],
            targetCrusts: ["Blistered & leopard-charred", "Soft & foldable (towel-wrapped)", "Crisp golden edges"],
            flavorProfiles: ["Tangy yogurt & charred ghee", "Clean toasted wheat", "Garlic & herb butter finish"],
            scheduleConstraints: ["Same-day quick (2–3h total)", "Overnight cold dough rest"]
        ),
        defaultPhases: ["Mix & Knead", "Warm Bulk", "Ball & Bench Rest", "Roll Thin & Short Rest", "High-Heat Bake / Skillet", "Towel Steam Rest"],
        phaseSkeleton: [
            BakingProcessStep(phase: "Mix & Knead", instruction: "Mix flour, warm liquid (32°C), yogurt/oil if used, yeast, and salt; knead 6–8 min until smooth and extensible (FDT 26°C)."),
            BakingProcessStep(phase: "Warm Bulk", instruction: "Ferment covered 60–90 min at 24°C until doubled."),
            BakingProcessStep(phase: "Ball & Bench Rest", instruction: "Divide into equal 95 g balls, round smoothly, and rest 20 min covered so gluten relaxes completely."),
            BakingProcessStep(phase: "Roll Thin & Short Rest", instruction: "Roll evenly to 3–4 mm discs without tearing skin; rest 10–15 min under a clean towel (critical for pita pocket puff)."),
            BakingProcessStep(phase: "High-Heat Bake", instruction: "Place directly onto blazing-hot 260°C steel/stone or cast-iron skillet for 60–90 sec per side until puffed and blistered."),
            BakingProcessStep(phase: "Towel Steam Rest", instruction: "Stack hot flatbreads wrapped in a clean kitchen towel for 5 min (brushing naan with melted ghee) to keep them supple.")
        ],
        styleMetricLabel: "SKILLET / DECK",
        styleMetricPlaceholder: "e.g. 265°C",
        evaluationDimensions: [
            BreadStyleEvaluationDimension(id: "puff", title: "POCKET PUFF / BLISTERS", options: ["Full Hollow Pocket", "Pillowy Char Blisters", "Partial Puff", "Flat / Unpuffed"], printOptions: ["Flat", "Blistered", "Full Pocket"]),
            BreadStyleEvaluationDimension(id: "pliability", title: "PLIABILITY & TENDERNESS", options: ["Soft & Foldable", "Tender Bite", "Brittle / Cracker-Dry", "Doughy / Underbaked"], printOptions: ["Dry", "Foldable", "Doughy"]),
            BreadStyleEvaluationDimension(id: "char", title: "CHAR & AROMA", options: ["Balanced Char Spots", "Light Golden", "Pale", "Burnt"], printOptions: ["Pale", "Golden", "Charred"])
        ],
        photoKindLabels: [
            .crumbCrossSection: "Pocket / Interior Cut",
            .crustAndScore: "Char Blisters & Top",
            .wholeLoaf: "Fold Test / Stack",
            .doughInProcess: "Rolled Discs / Puff"
        ],
        starterPresets: [
            BreadStyleStarterPreset(
                id: "flatbread-pita-65",
                style: .flatbreads,
                name: "Pocket Pita Bread (65% + 3% EVOO)",
                tagline: "6 × 95 g pitas · 65% hydr · 3% olive oil · 260°C steel puff",
                input: RecipeInput(
                    waterPercent: 65,
                    yeastPercent: 0.8,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 570,
                    breadStyle: .flatbreads,
                    prefermentType: .straightDough,
                    fatPercent: 3.0,
                    fatKind: .oliveOil,
                    sweetenerPercent: 1.0,
                    sweetenerKind: .sugar,
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 6, targetPieceWeightGrams: 95)
                ),
                loafCount: 6,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Knead", instruction: "Mix AP/bread flour, 32°C water, yeast, sugar, salt, and 3% olive oil; knead 7 min until supple."),
                    BakingProcessStep(phase: "Warm Bulk", instruction: "Ferment covered 75 min at 24°C until doubled."),
                    BakingProcessStep(phase: "Ball & Roll", instruction: "Divide into 6 × 95 g balls, rest 20 min, roll evenly to 3–4 mm discs (Ø 18 cm), and rest 15 min under towel."),
                    BakingProcessStep(phase: "High-Heat Bake", instruction: "Bake directly on preheated 260°C baking steel for 2.5–3 min until fully inflated into balloons."),
                    BakingProcessStep(phase: "Towel Steam Rest", instruction: "Transfer immediately into a folded kitchen towel so pitas deflate softly and stay pliable.")
                ]),
                metadataDefaults: BakingContext(targetCrumb: "Full hollow steam pocket", targetCrust: "Soft & foldable (towel-wrapped)", flavorProfile: "Clean toasted wheat")
            ),
            BreadStyleStarterPreset(
                id: "flatbread-naan-yogurt",
                style: .flatbreads,
                name: "Yogurt-Ghee Skillet Naan",
                tagline: "6 × 100 g naan · 25% yogurt · 45% water · 5% ghee · 2% sugar",
                input: RecipeInput(
                    waterPercent: 45,
                    yeastPercent: 0.9,
                    yeastType: .instantDry,
                    saltPercent: 2.0,
                    targetDoughWeight: 600,
                    breadStyle: .flatbreads,
                    prefermentType: .straightDough,
                    fatPercent: 5.0,
                    fatKind: .gheeOrOil,
                    sweetenerPercent: 2.0,
                    sweetenerKind: .sugar,
                    dairyPercent: 25,
                    dairyKind: .yogurt,
                    finishingItems: [
                        FinishingSpecItem(name: "Garlic-Ghee Brush", amountDescription: "30 g melted ghee + crushed garlic & cilantro brushed hot off skillet")
                    ],
                    geometrySpec: BatchGeometrySpec(mode: .pieceCount, unitCount: 6, targetPieceWeightGrams: 100)
                ),
                loafCount: 6,
                notes: BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Mix & Knead", instruction: "Mix flour, warm water, room-temp yogurt, melted ghee, sugar, yeast, and salt 6 min until soft and tacky."),
                    BakingProcessStep(phase: "Warm Bulk", instruction: "Ferment 75–90 min at 24°C until doubled and airy."),
                    BakingProcessStep(phase: "Divide & Roll", instruction: "Divide into 6 × 100 g balls, rest 20 min, stretch/roll into teardrop ovals ~3 mm thick."),
                    BakingProcessStep(phase: "Cast-Iron Skillet Bake", instruction: "Cook on smoking-hot dry cast-iron skillet 75–90 sec until puffed with dark blisters, flip 45–60 sec."),
                    BakingProcessStep(phase: "Ghee Finish", instruction: "Brush immediately with melted garlic ghee and keep wrapped in a warm towel.")
                ]),
                metadataDefaults: BakingContext(bakingSetup: "Smoking-hot cast-iron skillet (60–90 sec/side)", targetCrumb: "Soft pillowy blistered naan", targetCrust: "Blistered & leopard-charred", flavorProfile: "Tangy yogurt & charred ghee")
            )
        ]
    )
}
