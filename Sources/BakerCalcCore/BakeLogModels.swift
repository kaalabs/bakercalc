import Foundation

// MARK: - Multimodal Image Payload for Gemini Interactions API

/// Inline base64-encoded image attachment sent in a Gemini Interactions API (`v1`) `input` content array.
public struct InteractionInputImage: Equatable, Sendable {
    public let mimeType: String
    public let base64Data: String
    public let label: String

    public init(mimeType: String = "image/jpeg", base64Data: String, label: String = "") {
        self.mimeType = mimeType
        self.base64Data = base64Data
        self.label = label.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Immutable As-Baked Recipe Snapshot

/// Captures the exact formula, planned process notes, and kitchen/flour metadata at the time of a bake
/// so future coaching tweaks to the saved recipe never overwrite historical "planned vs. actual" baselines.
public struct BakedRecipeSnapshot: Codable, Equatable, Sendable {
    public var recipeName: String
    public var subtitle: String
    public var input: RecipeInput
    public var loafCount: Int?
    public var bakerNotes: String
    public var bakingContext: BakingContext

    public init(
        recipeName: String,
        subtitle: String = "",
        input: RecipeInput,
        loafCount: Int? = nil,
        bakerNotes: String = "",
        bakingContext: BakingContext = BakingContext()
    ) {
        self.recipeName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSub = subtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        self.subtitle = trimmedSub.isEmpty ? RecipePreset.generateSubtitle(for: input) : trimmedSub
        self.input = input
        self.loafCount = loafCount
        self.bakerNotes = bakerNotes
        self.bakingContext = bakingContext
    }

    /// Creates an as-baked snapshot from a saved `RecipePreset`, optionally merging live kitchen temperatures/setup.
    public init(preset: RecipePreset, kitchenContext: BakingContext? = nil) {
        var mergedContext = kitchenContext ?? BakingContext()
        mergedContext.replaceRecipeMetadata(from: preset.metadataDefaults)
        // If preset itself stored any ambient/retard/setup values and kitchenContext was blank, retain them
        if mergedContext.ambientTempC.isEmpty { mergedContext.ambientTempC = preset.metadataDefaults.ambientTempC }
        if mergedContext.coldRetardTempC.isEmpty { mergedContext.coldRetardTempC = preset.metadataDefaults.coldRetardTempC }
        if mergedContext.proofingVessel.isEmpty { mergedContext.proofingVessel = preset.metadataDefaults.proofingVessel }
        if mergedContext.bakingSetup.isEmpty { mergedContext.bakingSetup = preset.metadataDefaults.bakingSetup }

        self.init(
            recipeName: preset.name,
            subtitle: preset.subtitle,
            input: preset.input,
            loafCount: preset.loafCount,
            bakerNotes: preset.notes,
            bakingContext: mergedContext
        )
    }

    public var breadStyle: BreadStyleID {
        input.breadStyle
    }

    public var breadStyleTemplate: BreadStyleTemplate {
        BreadStyleRegistry.template(for: input.breadStyle)
    }

    public var solved: SolvedRecipe {
        BakerMathSolver.solve(input)
    }

    public var parsedSteps: [BakingProcessStep]? {
        let trimmed = bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return BakingProcessStep.parse(from: trimmed)
    }

    public var plannedTimeline: BakingProcessTimeline {
        BakingProcessTimeline.build(from: parsedSteps ?? [])
    }
}

// MARK: - Temperatures Strip (1:1 Bench Log Parity)

/// Logged bench temperatures matching the columns of BakerCalc's A5 `PrintableBenchLogView`,
/// plus an optional style-specific 6th bench metric (e.g. Deck/Stone °C for Pizza, Core Temp °C for Brioche/Rye, Boil Bath for Bagels).
public struct BakeTemperaturesLog: Codable, Equatable, Sendable {
    public var ambientTempC: String
    public var flourTempC: String
    public var waterTempC: String
    /// Final Dough Temperature (FDT) right after mixing — primary fermentation kinetics anchor.
    public var finalDoughTempC: String
    public var coldRetardTempC: String
    /// Style-specific critical bench metric (Deck °C, Core Crumb °C, Boil/Lye Bath, Pan Size).
    public var styleMetricValue: String

    public init(
        ambientTempC: String = "",
        flourTempC: String = "",
        waterTempC: String = "",
        finalDoughTempC: String = "",
        coldRetardTempC: String = "",
        styleMetricValue: String = ""
    ) {
        self.ambientTempC = ambientTempC
        self.flourTempC = flourTempC
        self.waterTempC = waterTempC
        self.finalDoughTempC = finalDoughTempC
        self.coldRetardTempC = coldRetardTempC
        self.styleMetricValue = styleMetricValue
    }

    private enum CodingKeys: String, CodingKey {
        case ambientTempC, flourTempC, waterTempC, finalDoughTempC, coldRetardTempC, styleMetricValue
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.ambientTempC = try c.decodeIfPresent(String.self, forKey: .ambientTempC) ?? ""
        self.flourTempC = try c.decodeIfPresent(String.self, forKey: .flourTempC) ?? ""
        self.waterTempC = try c.decodeIfPresent(String.self, forKey: .waterTempC) ?? ""
        self.finalDoughTempC = try c.decodeIfPresent(String.self, forKey: .finalDoughTempC) ?? ""
        self.coldRetardTempC = try c.decodeIfPresent(String.self, forKey: .coldRetardTempC) ?? ""
        self.styleMetricValue = try c.decodeIfPresent(String.self, forKey: .styleMetricValue) ?? ""
    }

    public var filledCount: Int {
        [ambientTempC, flourTempC, waterTempC, finalDoughTempC, coldRetardTempC, styleMetricValue]
            .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .count
    }

    public var hasAnyValue: Bool {
        filledCount > 0
    }

    public func normalized() -> BakeTemperaturesLog {
        BakeTemperaturesLog(
            ambientTempC: BakingContext.formatTemperatureDisplay(ambientTempC),
            flourTempC: BakingContext.formatTemperatureDisplay(flourTempC),
            waterTempC: BakingContext.formatTemperatureDisplay(waterTempC),
            finalDoughTempC: BakingContext.formatTemperatureDisplay(finalDoughTempC),
            coldRetardTempC: BakingContext.formatTemperatureDisplay(coldRetardTempC),
            styleMetricValue: styleMetricValue.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

// MARK: - Production Timeline Stage Log (1:1 Bench Log Parity)

/// One phase row in a bake log's production timeline, pairing snapshotted planned targets with actual bench data.
public struct BakeStageLogEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var phase: String
    public var plannedInstruction: String
    public var plannedStartOffset: String?
    public var plannedDuration: String?
    public var actualTimeOrDuration: String
    public var tempOrRise: String
    public var notes: String

    public init(
        id: String = UUID().uuidString,
        phase: String,
        plannedInstruction: String = "",
        plannedStartOffset: String? = nil,
        plannedDuration: String? = nil,
        actualTimeOrDuration: String = "",
        tempOrRise: String = "",
        notes: String = ""
    ) {
        self.id = id
        self.phase = phase
        self.plannedInstruction = plannedInstruction
        self.plannedStartOffset = plannedStartOffset
        self.plannedDuration = plannedDuration
        self.actualTimeOrDuration = actualTimeOrDuration
        self.tempOrRise = tempOrRise
        self.notes = notes
    }

    public var hasLoggedObservations: Bool {
        !actualTimeOrDuration.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !tempOrRise.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !notes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Parses an approximate actual duration from `actualTimeOrDuration` (e.g., `"4h 45m"`, `"5.5h"`, `"50 min"`)
    /// or `HH:mm–HH:mm` clock ranges (e.g., `"09:15-14:00"` -> 285 min) for Planned-vs-Actual comparisons.
    public var parsedActualDuration: StepDuration? {
        let trimmed = actualTimeOrDuration.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        if let clockRangeMinutes = Self.parseClockRangeMinutes(trimmed) {
            return StepDuration(minMinutes: clockRangeMinutes, maxMinutes: clockRangeMinutes, isApproximate: false)
        }

        let syntheticStep = BakingProcessStep(phase: phase, instruction: trimmed)
        return BakingProcessTimeline.extractDuration(for: syntheticStep)
    }

    private static func parseClockRangeMinutes(_ raw: String) -> Double? {
        let pattern = #"^(\d{1,2}):(\d{2})\s*(?:–|—|-|\bto\b)\s*(\d{1,2}):(\d{2})$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let ns = raw as NSString
        guard let match = regex.firstMatch(in: raw, range: NSRange(location: 0, length: ns.length)),
              match.numberOfRanges == 5,
              let h1 = Int(ns.substring(with: match.range(at: 1))),
              let m1 = Int(ns.substring(with: match.range(at: 2))),
              let h2 = Int(ns.substring(with: match.range(at: 3))),
              let m2 = Int(ns.substring(with: match.range(at: 4))),
              (0...23).contains(h1), (0...59).contains(m1),
              (0...23).contains(h2), (0...59).contains(m2) else {
            return nil
        }
        let start = h1 * 60 + m1
        var end = h2 * 60 + m2
        if end <= start {
            // Crossed midnight (e.g. 21:30 - 11:30 cold retard = 14h)
            end += 24 * 60
        }
        let diff = Double(end - start)
        return diff > 0 ? diff : nil
    }

    /// Seeds timeline rows synchronized 1:1 with the recipe's formal baking phases when structured notes exist,
    /// or smart template-aware default stages matching `BreadStyleTemplate` and `PrintableBenchLogView`.
    public static func seedStages(from bakerNotes: String, solved: SolvedRecipe) -> [BakeStageLogEntry] {
        if let parsed = BakingProcessStep.parse(from: bakerNotes), !parsed.isEmpty {
            let timeline = BakingProcessTimeline.build(from: parsed)
            return timeline.entries.map { entry in
                let trimmedPhase = entry.step.phase.trimmingCharacters(in: .whitespacesAndNewlines)
                return BakeStageLogEntry(
                    phase: trimmedPhase.isEmpty ? "Step \(entry.stepIndex + 1)" : trimmedPhase,
                    plannedInstruction: entry.step.instruction,
                    plannedStartOffset: timeline.hasTimeline ? entry.formattedStartOffset : nil,
                    plannedDuration: entry.formattedDuration
                )
            }
        }

        if solved.breadStyle != .sourdoughBread {
            let templatePhases = BreadStyleRegistry.template(for: solved.breadStyle).defaultPhases
            if !templatePhases.isEmpty {
                return templatePhases.map { BakeStageLogEntry(phase: $0) }
            }
        }

        var defaults: [String] = []
        if solved.hasLevain {
            defaults.append("Levain Build")
            defaults.append("Autolyse & Mix")
        } else {
            defaults.append("Mix & Autolyse")
        }
        defaults.append(contentsOf: [
            "Bulk Fermentation",
            "Divide & Preshape",
            "Shape & Cold Retard",
            "Bake"
        ])
        return defaults.map { title in
            BakeStageLogEntry(phase: title)
        }
    }

    public func normalized() -> BakeStageLogEntry {
        BakeStageLogEntry(
            id: id,
            phase: phase.trimmingCharacters(in: .whitespacesAndNewlines),
            plannedInstruction: plannedInstruction.trimmingCharacters(in: .whitespacesAndNewlines),
            plannedStartOffset: plannedStartOffset,
            plannedDuration: plannedDuration,
            actualTimeOrDuration: actualTimeOrDuration.trimmingCharacters(in: .whitespacesAndNewlines),
            tempOrRise: tempOrRise.trimmingCharacters(in: .whitespacesAndNewlines),
            notes: notes.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

// MARK: - Bake Evaluation & Sensory Outcomes

public enum CrumbOutcome: String, CaseIterable, Identifiable, Codable, Sendable {
    // Core A5 Bench Log checkboxes
    case tight = "tight"
    case even = "even"
    case open = "open"
    // Common diagnostic crumb outcomes
    case gummy = "gummy"
    case dense = "dense"
    case foolsCrumb = "fools_crumb"
    case overproofedCollapse = "overproofed_collapse"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .tight: return "Tight"
        case .even: return "Even"
        case .open: return "Open & Custardy"
        case .gummy: return "Gummy"
        case .dense: return "Dense / Heavy"
        case .foolsCrumb: return "Fool's Crumb (Tunnels)"
        case .overproofedCollapse: return "Overproofed / Flat"
        }
    }

    public var shortLabel: String {
        switch self {
        case .tight: return "Tight"
        case .even: return "Even"
        case .open: return "Open"
        case .gummy: return "Gummy"
        case .dense: return "Dense"
        case .foolsCrumb: return "Fool's Crumb"
        case .overproofedCollapse: return "Collapsed"
        }
    }
}

public enum CrustOutcome: String, CaseIterable, Identifiable, Codable, Sendable {
    // Core A5 Bench Log checkboxes
    case soft = "soft"
    case crisp = "crisp"
    case blistered = "blistered"
    // Common diagnostic crust outcomes
    case pale = "pale"
    case thickTough = "thick_tough"
    case burntBottom = "burnt_bottom"
    case weakEar = "weak_ear"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .soft: return "Soft / Thin"
        case .crisp: return "Crisp"
        case .blistered: return "Blistered"
        case .pale: return "Pale / Under-browned"
        case .thickTough: return "Thick / Chewy"
        case .burntBottom: return "Scorched Bottom"
        case .weakEar: return "Sealed / Weak Ear"
        }
    }

    public var shortLabel: String {
        switch self {
        case .soft: return "Soft"
        case .crisp: return "Crisp"
        case .blistered: return "Blistered"
        case .pale: return "Pale"
        case .thickTough: return "Thick"
        case .burntBottom: return "Scorched Bottom"
        case .weakEar: return "Weak Ear"
        }
    }
}

public enum AcidityOutcome: String, CaseIterable, Identifiable, Codable, Sendable {
    case mild = "mild"
    case balanced = "balanced"
    case tangy = "tangy"
    case overlySour = "overly_sour"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .mild: return "Mild / Sweet"
        case .balanced: return "Balanced"
        case .tangy: return "Tangy"
        case .overlySour: return "Harsh / Over-Sour"
        }
    }

    public var shortLabel: String {
        switch self {
        case .mild: return "Mild"
        case .balanced: return "Balanced"
        case .tangy: return "Tangy"
        case .overlySour: return "Over-Sour"
        }
    }
}

public enum OvenSpringOutcome: String, CaseIterable, Identifiable, Codable, Sendable {
    case flat = "flat"
    case moderate = "moderate"
    case strong = "strong"
    case explosiveEar = "explosive_ear"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .flat: return "Flat / Spread"
        case .moderate: return "Moderate"
        case .strong: return "Strong Dome"
        case .explosiveEar: return "High Spring & Ear"
        }
    }
}

public enum DoughHandlingOutcome: String, CaseIterable, Identifiable, Codable, Sendable {
    case slackSticky = "slack_sticky"
    case extensible = "extensible"
    case balancedTaut = "balanced_taut"
    case stiffBuckling = "stiff_buckling"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .slackSticky: return "Slack / Sticky"
        case .extensible: return "Soft & Extensible"
        case .balancedTaut: return "Balanced & Taut"
        case .stiffBuckling: return "Stiff / Buckling"
        }
    }
}

/// Post-bake sensory & technical evaluation recorded by the baker.
public struct BakeEvaluation: Codable, Equatable, Sendable {
    /// Optional 1...5 satisfaction rating.
    public var overallRating: Int?
    public var crumb: CrumbOutcome?
    public var crust: CrustOutcome?
    public var acidity: AcidityOutcome?
    public var ovenSpring: OvenSpringOutcome?
    public var doughHandling: DoughHandlingOutcome?
    /// Style-specific evaluation outcomes keyed by `BreadStyleEvaluationDimension.id` (e.g., `"cornicione": "Airy Honeycomb"`).
    public var styleFacets: [String: String]
    public var whatWorkedWell: String
    public var whatToImprove: String

    public init(
        overallRating: Int? = nil,
        crumb: CrumbOutcome? = nil,
        crust: CrustOutcome? = nil,
        acidity: AcidityOutcome? = nil,
        ovenSpring: OvenSpringOutcome? = nil,
        doughHandling: DoughHandlingOutcome? = nil,
        styleFacets: [String: String] = [:],
        whatWorkedWell: String = "",
        whatToImprove: String = ""
    ) {
        self.overallRating = overallRating.map { max(1, min(5, $0)) }
        self.crumb = crumb
        self.crust = crust
        self.acidity = acidity
        self.ovenSpring = ovenSpring
        self.doughHandling = doughHandling
        self.styleFacets = styleFacets
        self.whatWorkedWell = whatWorkedWell
        self.whatToImprove = whatToImprove
    }

    private enum CodingKeys: String, CodingKey {
        case overallRating, crumb, crust, acidity, ovenSpring, doughHandling, styleFacets, whatWorkedWell, whatToImprove
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.overallRating = try c.decodeIfPresent(Int.self, forKey: .overallRating).map { max(1, min(5, $0)) }
        self.crumb = try c.decodeIfPresent(CrumbOutcome.self, forKey: .crumb)
        self.crust = try c.decodeIfPresent(CrustOutcome.self, forKey: .crust)
        self.acidity = try c.decodeIfPresent(AcidityOutcome.self, forKey: .acidity)
        self.ovenSpring = try c.decodeIfPresent(OvenSpringOutcome.self, forKey: .ovenSpring)
        self.doughHandling = try c.decodeIfPresent(DoughHandlingOutcome.self, forKey: .doughHandling)
        self.styleFacets = try c.decodeIfPresent([String: String].self, forKey: .styleFacets) ?? [:]
        self.whatWorkedWell = try c.decodeIfPresent(String.self, forKey: .whatWorkedWell) ?? ""
        self.whatToImprove = try c.decodeIfPresent(String.self, forKey: .whatToImprove) ?? ""
    }

    public var hasAnyEvaluation: Bool {
        overallRating != nil
            || crumb != nil
            || crust != nil
            || acidity != nil
            || ovenSpring != nil
            || doughHandling != nil
            || !styleFacets.values.allSatisfy({ $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            || !whatWorkedWell.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || !whatToImprove.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var conciseTagSummary: String {
        var tags: [String] = []
        if let r = overallRating { tags.append("★\(r)/5") }
        if let crumb { tags.append("Crumb: \(crumb.shortLabel)") }
        if let crust { tags.append("Crust: \(crust.shortLabel)") }
        if let acidity { tags.append("Acidity: \(acidity.shortLabel)") }
        if let ovenSpring { tags.append("Spring: \(ovenSpring.displayLabel)") }
        for (key, val) in styleFacets.sorted(by: { $0.key < $1.key }) {
            let trimmed = val.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                tags.append("\(key.replacingOccurrences(of: "_", with: " ").capitalized): \(trimmed)")
            }
        }
        return tags.joined(separator: " · ")
    }

    public func normalized() -> BakeEvaluation {
        var cleanFacets: [String: String] = [:]
        for (k, v) in styleFacets {
            let ck = k.trimmingCharacters(in: .whitespacesAndNewlines)
            let cv = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ck.isEmpty && !cv.isEmpty {
                cleanFacets[ck] = cv
            }
        }
        return BakeEvaluation(
            overallRating: overallRating.map { max(1, min(5, $0)) },
            crumb: crumb,
            crust: crust,
            acidity: acidity,
            ovenSpring: ovenSpring,
            doughHandling: doughHandling,
            styleFacets: cleanFacets,
            whatWorkedWell: whatWorkedWell.trimmingCharacters(in: .whitespacesAndNewlines),
            whatToImprove: whatToImprove.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }
}

// MARK: - Loaf & Crumb Photo Attachments

public enum BakePhotoKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case crumbCrossSection = "crumb"
    case crustAndScore = "crust"
    case wholeLoaf = "whole_loaf"
    case doughInProcess = "dough"

    public var id: String { rawValue }

    public var displayLabel: String {
        switch self {
        case .crumbCrossSection: return "Crumb Cross-Section"
        case .crustAndScore: return "Crust & Score / Ear"
        case .wholeLoaf: return "Whole Loaf Profile"
        case .doughInProcess: return "Dough / Fermentation"
        }
    }

    public var shortLabel: String {
        switch self {
        case .crumbCrossSection: return "Crumb"
        case .crustAndScore: return "Crust / Ear"
        case .wholeLoaf: return "Whole Loaf"
        case .doughInProcess: return "Dough"
        }
    }

    public var systemImage: String {
        switch self {
        case .crumbCrossSection: return "circle.grid.cross"
        case .crustAndScore: return "flame"
        case .wholeLoaf: return "oval.portrait"
        case .doughInProcess: return "drop.circle"
        }
    }
}

/// Metadata for a locally stored, downscaled JPEG photo attached to a `BakeLogEntry`.
public struct BakePhotoAttachment: Identifiable, Codable, Equatable, Sendable {
    public static let maxPhotosPerLog: Int = 4

    public var id: String
    public var kind: BakePhotoKind
    /// Relative path inside `BakeLogStore.photosDirectoryURL` (e.g. `"<log-id>/<photo-id>.jpg"`).
    public var relativeFilePath: String
    public var caption: String
    public var widthPx: Int
    public var heightPx: Int
    public var createdAt: Date

    public init(
        id: String = UUID().uuidString,
        kind: BakePhotoKind = .crumbCrossSection,
        relativeFilePath: String,
        caption: String = "",
        widthPx: Int = 0,
        heightPx: Int = 0,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.kind = kind
        self.relativeFilePath = relativeFilePath
        self.caption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        self.widthPx = widthPx
        self.heightPx = heightPx
        self.createdAt = createdAt
    }

    public var promptLabel: String {
        let trimmedCaption = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedCaption.isEmpty {
            return kind.displayLabel
        }
        return "\(kind.displayLabel) — \(trimmedCaption)"
    }
}

// MARK: - Persisted Coaching Dialogue & Agreed Next-Bake Action Plan

public struct CoachingTranscriptTurn: Identifiable, Codable, Equatable, Sendable {
    public enum Role: String, Codable, Sendable {
        case user
        case assistant
    }

    public var id: UUID
    public var role: Role
    public var text: String
    public var thoughtSummary: String
    public var proposals: [BakerConsultantProposal]
    public var suggestedReplies: [String]
    public var appliedRecipeProposalIDs: [String]
    public var appliedProcessProposalIDs: [String]
    public var model: GeminiAuditModel?
    public var createdAt: Date

    public init(
        id: UUID = UUID(),
        role: Role,
        text: String,
        thoughtSummary: String = "",
        proposals: [BakerConsultantProposal] = [],
        suggestedReplies: [String] = [],
        appliedRecipeProposalIDs: [String] = [],
        appliedProcessProposalIDs: [String] = [],
        model: GeminiAuditModel? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.text = text
        self.thoughtSummary = thoughtSummary
        self.proposals = proposals
        self.suggestedReplies = suggestedReplies
        self.appliedRecipeProposalIDs = appliedRecipeProposalIDs
        self.appliedProcessProposalIDs = appliedProcessProposalIDs
        self.model = model
        self.createdAt = createdAt
    }
}

/// Records how the agreed coaching adjustments from a bake log were committed back to BakerCalc.
public struct CoachingCommitOutcome: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case updatedRecipeInPlace = "updated_in_place"
        case savedNewIteration = "saved_new_iteration"
    }

    public var kind: Kind
    public var targetRecipeID: String
    public var targetRecipeName: String
    public var summaryLines: [String]
    public var committedAt: Date

    public init(
        kind: Kind,
        targetRecipeID: String,
        targetRecipeName: String,
        summaryLines: [String],
        committedAt: Date = Date()
    ) {
        self.kind = kind
        self.targetRecipeID = targetRecipeID
        self.targetRecipeName = targetRecipeName
        self.summaryLines = summaryLines
        self.committedAt = committedAt
    }

    public var badgeLabel: String {
        switch kind {
        case .updatedRecipeInPlace:
            return "Updated \"\(targetRecipeName)\""
        case .savedNewIteration:
            return "Saved as \"\(targetRecipeName)\""
        }
    }
}

/// Persisted coaching session state attached to a `BakeLogEntry`.
public struct BakeCoachingRecord: Codable, Equatable, Sendable {
    public var lastInteractionId: String?
    public var lastModelUsed: GeminiAuditModel?
    public var turns: [CoachingTranscriptTurn]
    public var agreedProposals: [BakerConsultantProposal]
    public var commitOutcome: CoachingCommitOutcome?
    public var updatedAt: Date

    public init(
        lastInteractionId: String? = nil,
        lastModelUsed: GeminiAuditModel? = nil,
        turns: [CoachingTranscriptTurn] = [],
        agreedProposals: [BakerConsultantProposal] = [],
        commitOutcome: CoachingCommitOutcome? = nil,
        updatedAt: Date = Date()
    ) {
        self.lastInteractionId = lastInteractionId
        self.lastModelUsed = lastModelUsed
        self.turns = turns
        self.agreedProposals = agreedProposals
        self.commitOutcome = commitOutcome
        self.updatedAt = updatedAt
    }

    public var hasConversation: Bool {
        !turns.isEmpty
    }

    public var isCommitted: Bool {
        commitOutcome != nil
    }
}

// MARK: - Root Bake Log Entry

/// A complete Baker's Log record tied to a specific saved recipe, capturing temperatures,
/// phase-by-phase actuals, sensory evaluation, optional loaf/crumb photos, and AI coaching outcomes.
public struct BakeLogEntry: Identifiable, Codable, Equatable, Sendable {
    public var id: String
    public var recipeID: String
    /// Optional ID of the preceding bake log whose coaching plan led to this bake (supports cross-iteration lineage).
    public var parentLogID: String?
    public var bakeNumber: Int
    public var bakedAt: Date
    public var updatedAt: Date
    public var title: String
    public var recipeSnapshot: BakedRecipeSnapshot
    public var temperatures: BakeTemperaturesLog
    public var stages: [BakeStageLogEntry]
    public var evaluation: BakeEvaluation
    public var photos: [BakePhotoAttachment]
    public var coaching: BakeCoachingRecord?

    public init(
        id: String = UUID().uuidString,
        recipeID: String,
        parentLogID: String? = nil,
        bakeNumber: Int = 1,
        bakedAt: Date = Date(),
        updatedAt: Date = Date(),
        title: String = "",
        recipeSnapshot: BakedRecipeSnapshot,
        temperatures: BakeTemperaturesLog = BakeTemperaturesLog(),
        stages: [BakeStageLogEntry]? = nil,
        evaluation: BakeEvaluation = BakeEvaluation(),
        photos: [BakePhotoAttachment] = [],
        coaching: BakeCoachingRecord? = nil
    ) {
        self.id = id
        self.recipeID = recipeID
        self.parentLogID = parentLogID
        self.bakeNumber = max(1, bakeNumber)
        self.bakedAt = bakedAt
        self.updatedAt = updatedAt
        self.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.recipeSnapshot = recipeSnapshot
        self.temperatures = temperatures
        self.stages = stages ?? BakeStageLogEntry.seedStages(
            from: recipeSnapshot.bakerNotes,
            solved: recipeSnapshot.solved
        )
        self.evaluation = evaluation
        self.photos = Array(photos.prefix(BakePhotoAttachment.maxPhotosPerLog))
        self.coaching = coaching
    }

    public var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return "Bake #\(bakeNumber)"
        }
        return "Bake #\(bakeNumber) — \(trimmed)"
    }

    public var isCoached: Bool {
        coaching?.hasConversation == true
    }

    public var hasCommittedPlan: Bool {
        coaching?.isCommitted == true
    }

    /// Counts how many distinct log data points (temperatures, stages, evaluation fields, photos) are populated.
    public var populatedObservationCount: Int {
        var count = temperatures.filledCount
        count += stages.filter(\.hasLoggedObservations).count
        if evaluation.overallRating != nil { count += 1 }
        if evaluation.crumb != nil { count += 1 }
        if evaluation.crust != nil { count += 1 }
        if evaluation.acidity != nil { count += 1 }
        if evaluation.ovenSpring != nil { count += 1 }
        if evaluation.doughHandling != nil { count += 1 }
        count += evaluation.styleFacets.values.filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }.count
        if !evaluation.whatWorkedWell.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { count += 1 }
        if !evaluation.whatToImprove.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { count += 1 }
        count += photos.count
        return count
    }

    /// True once the baker has recorded at least one observation, evaluation tag, or photo to coach on.
    public var hasObservationsForCoaching: Bool {
        populatedObservationCount > 0
    }

    public func normalized() -> BakeLogEntry {
        var copy = self
        copy.bakeNumber = max(1, bakeNumber)
        copy.title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.temperatures = temperatures.normalized()
        copy.stages = stages.map { $0.normalized() }.filter { !$0.phase.isEmpty || $0.hasLoggedObservations }
        copy.evaluation = evaluation.normalized()
        copy.photos = Array(photos.prefix(BakePhotoAttachment.maxPhotosPerLog))
        if let pid = parentLogID?.trimmingCharacters(in: .whitespacesAndNewlines) {
            copy.parentLogID = pid.isEmpty ? nil : pid
        }
        return copy
    }
}
