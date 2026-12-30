import Foundation

/// Primary cereal grain of a flour in the BakerCalc flour database.
public enum FlourGrainType: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case wheat = "Wheat"
    case wholeWheat = "Whole Wheat"
    case spelt = "Spelt"
    case rye = "Rye"
    case heritageWheat = "Heritage Wheat"
    case durum = "Durum / Semolina"
    case emmer = "Emmer"
    case einkorn = "Einkorn"
    case multigrain = "Multi-Grain"
    case other = "Other"

    public var id: String { rawValue }

    /// True for grains that do not form standard strong bread-wheat gluten (rye, spelt, etc.).
    public var isNonStandardWheatGluten: Bool {
        switch self {
        case .wheat, .wholeWheat:
            return false
        case .spelt, .rye, .heritageWheat, .durum, .emmer, .einkorn, .multigrain, .other:
            return true
        }
    }
}

/// Milling method used to produce the flour.
public enum FlourMillingMethod: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case rollerMilled = "Roller-Milled"
    case stoneMilled = "Stone-Milled"
    case mixed = "Stone-Roller / Mixed"
    case unspecified = "Unspecified"

    public var id: String { rawValue }
}

/// A single flour product and its bakery technical properties stored in the Flour Database.
public struct FlourProfile: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var brand: String
    public var name: String
    public var country: String
    public var classification: String
    public var grainType: FlourGrainType
    public var millingMethod: FlourMillingMethod

    // Technical rheological & chemical properties (all optional so users can leave unknown specs blank)
    public var proteinPercent: Double?
    public var ashPercent: Double?
    public var wValue: Int?
    public var plRatio: Double?
    public var waterAbsorptionPercent: Double?
    public var fallingNumberSeconds: Int?
    public var extractionRatePercent: Double?

    public var isOrganic: Bool
    public var recommendedUses: String
    public var notes: String
    public var sourceURL: String?
    public var isBuiltIn: Bool
    public var updatedAt: Date?

    public init(
        id: String = UUID().uuidString,
        brand: String,
        name: String,
        country: String,
        classification: String = "",
        grainType: FlourGrainType = .wheat,
        millingMethod: FlourMillingMethod = .rollerMilled,
        proteinPercent: Double? = nil,
        ashPercent: Double? = nil,
        wValue: Int? = nil,
        plRatio: Double? = nil,
        waterAbsorptionPercent: Double? = nil,
        fallingNumberSeconds: Int? = nil,
        extractionRatePercent: Double? = nil,
        isOrganic: Bool = false,
        recommendedUses: String = "",
        notes: String = "",
        sourceURL: String? = nil,
        isBuiltIn: Bool = false,
        updatedAt: Date? = nil
    ) {
        self.id = id
        self.brand = brand
        self.name = name
        self.country = country
        self.classification = classification
        self.grainType = grainType
        self.millingMethod = millingMethod
        self.proteinPercent = proteinPercent
        self.ashPercent = ashPercent
        self.wValue = wValue
        self.plRatio = plRatio
        self.waterAbsorptionPercent = waterAbsorptionPercent
        self.fallingNumberSeconds = fallingNumberSeconds
        self.extractionRatePercent = extractionRatePercent
        self.isOrganic = isOrganic
        self.recommendedUses = recommendedUses
        self.notes = notes
        self.sourceURL = Self.cleanSourceURL(sourceURL)
        self.isBuiltIn = isBuiltIn
        self.updatedAt = updatedAt
    }

    /// Cleans a raw URL string, returning `nil` if blank and prepending `https://` when omitted.
    public static func cleanSourceURL(_ raw: String?) -> String? {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
            return trimmed
        }
        if trimmed.contains(".") && !trimmed.contains(" ") {
            return "https://\(trimmed)"
        }
        return trimmed
    }

    /// Valid clickable `URL` for opening the flour's source webpage, if `sourceURL` is an http/https URL.
    public var resolvedSourceURL: URL? {
        guard let cleaned = Self.cleanSourceURL(sourceURL),
              let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              url.host != nil else {
            return nil
        }
        return url
    }

    /// Full display label combining brand and flour name (e.g. "Molino Caputo Pizzeria").
    public var displayName: String {
        let b = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if b.isEmpty { return n.isEmpty ? "Unnamed Flour" : n }
        if n.isEmpty { return b }
        if n.localizedCaseInsensitiveContains(b) { return n }
        return "\(b) \(n)"
    }

    /// Display name with classification suffix if not already present (e.g. "Molino Caputo Pizzeria (Tipo 00)").
    public var fullLabel: String {
        let cls = classification.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cls.isEmpty, !displayName.localizedCaseInsensitiveContains(cls) else {
            return displayName
        }
        return "\(displayName) (\(cls))"
    }

    /// Interpreted gluten strength tier based on Chopin Alveograph W-value, grain type, or protein %.
    public var strengthTier: String {
        if grainType == .rye {
            return "Rye (Pentosan / Non-Gluten)"
        }
        if let w = wValue {
            switch w {
            case ..<170: return "Weak / Pastry (W < 170)"
            case 170..<240: return "Medium (W 170–239)"
            case 240..<300: return "Medium-Strong (W 240–299)"
            case 300..<350: return "Strong (W 300–349)"
            default: return "Extra Strong (W 350+)"
            }
        }
        if let p = proteinPercent {
            switch p {
            case ..<10.5: return "Low Protein (< 10.5%)"
            case 10.5..<12.0: return "Medium Strength"
            case 12.0..<13.5: return "Strong Bread"
            default: return "Very Strong / High Protein"
            }
        }
        return grainType.rawValue
    }

    /// Short interpretation of P/L ratio when present.
    public var plInterpretation: String? {
        guard let pl = plRatio else { return nil }
        if pl < 0.45 { return "Very extensible" }
        if pl <= 0.65 { return "Balanced" }
        if pl <= 0.85 { return "Moderately tenacious" }
        return "Tenacious / elastic"
    }

    /// True if flour is whole grain or high-extraction (ash >= 0.80%, extraction >= 80%, or whole-wheat/rye grain).
    public var isHighExtractionOrWholeGrain: Bool {
        if grainType == .wholeWheat || grainType == .rye { return true }
        if let ash = ashPercent, ash >= 0.80 { return true }
        if let ext = extractionRatePercent, ext >= 80.0 { return true }
        return false
    }

    /// Concise inline summary of key technical numbers for UI rows and pickers.
    public var compactSpecSummary: String {
        var parts: [String] = []
        if let p = proteinPercent {
            parts.append(String(format: "%.1f%% prot", p))
        }
        if let w = wValue {
            parts.append("W \(w)")
        }
        if let pl = plRatio {
            parts.append(String(format: "P/L %.2f", pl))
        }
        if let ash = ashPercent {
            parts.append(String(format: "%.2f%% ash", ash))
        }
        if let abs = waterAbsorptionPercent {
            parts.append(String(format: "%.0f%% abs", abs))
        }
        return parts.joined(separator: " · ")
    }

    /// Rich technical specification line formatted for AI Recipe Audit and Baker Chat prompts.
    public func technicalPromptDescription() -> String {
        var specs: [String] = []
        if !classification.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            specs.append("Type: \(classification)")
        }
        if !country.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            specs.append("Country: \(country)")
        }
        specs.append("Grain: \(grainType.rawValue)")
        if millingMethod != .unspecified {
            specs.append("Milling: \(millingMethod.rawValue)")
        }
        if isOrganic {
            specs.append("Organic")
        }
        if let p = proteinPercent {
            specs.append(String(format: "Protein: %.1f%%", p))
        }
        if let w = wValue {
            specs.append("Strength W: \(w)")
        }
        if let pl = plRatio {
            specs.append(String(format: "P/L: %.2f", pl))
        }
        if let ash = ashPercent {
            specs.append(String(format: "Ash: %.2f%%", ash))
        }
        if let ext = extractionRatePercent {
            specs.append(String(format: "Extraction: %.0f%%", ext))
        }
        if let abs = waterAbsorptionPercent {
            specs.append(String(format: "Absorption: %.0f%%", abs))
        }
        if let fn = fallingNumberSeconds {
            specs.append("Falling No.: \(fn)s")
        }
        var line = "\(displayName) [\(specs.joined(separator: ", "))]"
        let trimmedNotes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNotes.isEmpty {
            line += " — Notes: \(trimmedNotes)"
        }
        return line
    }

    /// Returns a normalized copy with trimmed string fields.
    public func normalized() -> FlourProfile {
        var copy = self
        copy.brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.classification = classification.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.recommendedUses = recommendedUses.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        copy.sourceURL = Self.cleanSourceURL(sourceURL)
        return copy
    }
}

/// A flour selected from the Flour Database as part of a recipe's total flour composition.
public struct RecipeFlourComponent: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String
    public var flourID: String
    /// Percentage of Total Flour (0...100). Components in a recipe typically sum to 100%.
    public var percentage: Double
    /// Snapshot of the flour's properties (kept synced with the live database when present,
    /// and preserved as fallback if the flour is deleted from the database later).
    public var snapshot: FlourProfile

    public init(
        id: String = UUID().uuidString,
        flourID: String,
        percentage: Double,
        snapshot: FlourProfile
    ) {
        self.id = id
        self.flourID = flourID
        self.percentage = percentage
        self.snapshot = snapshot
    }

    public init(flour: FlourProfile, percentage: Double, id: String = UUID().uuidString) {
        self.id = id
        self.flourID = flour.id
        self.percentage = percentage
        self.snapshot = flour
    }
}

/// Weighted aggregate properties computed across a recipe's selected flour blend.
public struct FlourBlendMetrics: Equatable, Sendable {
    public let components: [RecipeFlourComponent]
    public let totalPercentage: Double
    public let weightedProteinPercent: Double?
    public let proteinCoveragePercent: Double
    public let weightedAshPercent: Double?
    public let ashCoveragePercent: Double
    public let weightedWValue: Double?
    public let wCoveragePercent: Double
    public let weightedPLRatio: Double?
    public let weightedWaterAbsorptionPercent: Double?
    public let absorptionCoveragePercent: Double
    public let weightedFallingNumberSeconds: Double?
    public let highExtractionOrWholeGrainPercent: Double
    public let nonStandardWheatPercent: Double

    public var isEmpty: Bool { components.isEmpty }

    public var isComplete: Bool {
        !components.isEmpty && abs(totalPercentage - 100.0) < 0.05
    }

    public var remainingPercentage: Double {
        100.0 - totalPercentage
    }

    public static func compute(for components: [RecipeFlourComponent]) -> FlourBlendMetrics {
        let valid = components.filter { $0.percentage > 0.0001 }
        let totalPct = valid.reduce(0.0) { $0 + $1.percentage }

        func weightedAvg(_ extractor: (FlourProfile) -> Double?) -> (value: Double?, coverage: Double) {
            var weightedSum = 0.0
            var weightTotal = 0.0
            for item in valid {
                if let val = extractor(item.snapshot) {
                    weightedSum += val * item.percentage
                    weightTotal += item.percentage
                }
            }
            guard weightTotal > 0.0001 else { return (nil, 0) }
            let coverage = totalPct > 0.0001 ? (weightTotal / totalPct) * 100.0 : 0
            return (weightedSum / weightTotal, coverage)
        }

        let prot = weightedAvg(\.proteinPercent)
        let ash = weightedAvg(\.ashPercent)
        let w = weightedAvg { $0.wValue.map(Double.init) }
        let pl = weightedAvg(\.plRatio)
        let absCap = weightedAvg(\.waterAbsorptionPercent)
        let fn = weightedAvg { $0.fallingNumberSeconds.map(Double.init) }

        let highExtShare = totalPct > 0.0001
            ? (valid.filter { $0.snapshot.isHighExtractionOrWholeGrain }.reduce(0.0) { $0 + $1.percentage } / totalPct) * 100.0
            : 0
        let nonStdWheatShare = totalPct > 0.0001
            ? (valid.filter { $0.snapshot.grainType.isNonStandardWheatGluten }.reduce(0.0) { $0 + $1.percentage } / totalPct) * 100.0
            : 0

        return FlourBlendMetrics(
            components: valid,
            totalPercentage: totalPct,
            weightedProteinPercent: prot.value,
            proteinCoveragePercent: prot.coverage,
            weightedAshPercent: ash.value,
            ashCoveragePercent: ash.coverage,
            weightedWValue: w.value,
            wCoveragePercent: w.coverage,
            weightedPLRatio: pl.value,
            weightedWaterAbsorptionPercent: absCap.value,
            absorptionCoveragePercent: absCap.coverage,
            weightedFallingNumberSeconds: fn.value,
            highExtractionOrWholeGrainPercent: highExtShare,
            nonStandardWheatPercent: nonStdWheatShare
        )
    }

    /// Computes exact gram weights for each flour component given a total flour weight (in grams).
    /// When `totalPercentage` != 100%, weights scale directly by `percentage / 100.0`.
    public func flourWeights(forFlourGrams flourGrams: Double) -> [(component: RecipeFlourComponent, grams: Double)] {
        components.map { item in
            (item, flourGrams * (item.percentage / 100.0))
        }
    }

    /// Concise human-readable blend label (e.g. "80% Foricher Bagatelle T65 + 20% Shipton Mill Organic Wholemeal").
    public var conciseSummary: String {
        guard !components.isEmpty else { return "" }
        return components.map { item in
            "\(Self.formatPct(item.percentage)) \(item.snapshot.fullLabel)"
        }.joined(separator: " + ")
    }

    /// Concise weighted technical metrics line (e.g. "12.6% prot · W 285 · 0.65% ash · 67% abs").
    public var compositeSpecsSummary: String {
        var parts: [String] = []
        if let p = weightedProteinPercent {
            parts.append(String(format: "%.1f%% prot", p))
        }
        if let w = weightedWValue {
            if wCoveragePercent < 99.5 {
                parts.append(String(format: "W %.0f (%.0f%%)", w, wCoveragePercent))
            } else {
                parts.append(String(format: "W %.0f", w))
            }
        }
        if let pl = weightedPLRatio {
            parts.append(String(format: "P/L %.2f", pl))
        }
        if let ash = weightedAshPercent {
            parts.append(String(format: "%.2f%% ash", ash))
        }
        if let absCap = weightedWaterAbsorptionPercent {
            parts.append(String(format: "%.0f%% abs", absCap))
        }
        return parts.joined(separator: " · ")
    }

    private static func formatPct(_ value: Double) -> String {
        if abs(value.rounded() - value) < 0.05 {
            return String(format: "%.0f%%", value)
        }
        return String(format: "%.1f%%", value)
    }
}
