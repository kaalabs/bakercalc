import Foundation

/// Controls whether the AI web search looks up a single specific flour or a whole mill/brand lineup.
public enum FlourSearchMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case auto = "Auto"
    case singleFlour = "Single Flour"
    case millLineup = "Mill / Brand Lineup"

    public var id: String { rawValue }

    public var promptGuidance: String {
        switch self {
        case .auto:
            return "If the query names a specific flour product, return that flour if it is not already in the user's database (or 1–2 close new variants if ambiguous). If the query names a mill, moulin, or brand broadly, return up to 12 distinct BREAD-BAKING flours that are NOT already in the user's database (strictly skipping already-stored flours AND strictly excluding cake/pastry/cookie/pancake/self-raising/pasta-only/polenta/starch/nut flours)."
        case .singleFlour:
            return "Return the single best-matching flour product (1 item in the flours array) with maximum technical detail."
        case .millLineup:
            return "Return up to 12 distinct BREAD-BAKING flours from this mill/brand that are NOT already in the user's database (strictly skipping every already-stored flour AND strictly discarding non-bread products like cake, pastry, cookie, pancake, waffle, oliebollen, self-raising, pasta-only, polenta, breadcrumb, or starch flours; focus exclusively on bread, sourdough, pizza/focaccia, wholemeal, rye, spelt, emmer, einkorn, heritage wheat, semolina rimacinata for bread, and savory bread mixes)."
        }
    }
}

/// Ordered execution stages of the multi-model Flour AI Web Search pipeline.
public enum FlourWebSearchStage: Int, CaseIterable, Identifiable, Equatable, Hashable, Sendable {
    case scopeClassification = 0
    case catalogDiscovery = 1
    case userSelection = 2
    case webResearch = 3
    case verifyAndStructure = 4
    case groundingAudit = 5

    public var id: Int { rawValue }

    /// Ordered stages displayed for a given search scope.
    /// Single-flour lookups use the streamlined 4-stage pipeline; mill lineups use the 6-stage two-phase pipeline.
    public static func stages(for scope: FlourSearchMode) -> [FlourWebSearchStage] {
        switch scope {
        case .singleFlour:
            return [.scopeClassification, .webResearch, .verifyAndStructure, .groundingAudit]
        case .millLineup, .auto:
            return [.scopeClassification, .catalogDiscovery, .userSelection, .webResearch, .verifyAndStructure, .groundingAudit]
        }
    }

    public var shortTitle: String {
        switch self {
        case .scopeClassification: return "Scope"
        case .catalogDiscovery: return "Lineup"
        case .userSelection: return "Select"
        case .webResearch: return "Deep Research"
        case .verifyAndStructure: return "Verify & JSON"
        case .groundingAudit: return "Grounding Audit"
        }
    }

    public func shortTitle(for scope: FlourSearchMode) -> String {
        if self == .webResearch && scope == .singleFlour {
            return "Web Research"
        }
        return shortTitle
    }

    public var systemImage: String {
        switch self {
        case .scopeClassification: return "scope"
        case .catalogDiscovery: return "list.bullet.rectangle.portrait"
        case .userSelection: return "checklist"
        case .webResearch: return "globe"
        case .verifyAndStructure: return "checklist.checked"
        case .groundingAudit: return "checkmark.shield"
        }
    }

    /// Monotonic overall progress bar fractional range `(start, end)` across all pipeline stages.
    public var progressRange: (start: Double, end: Double) {
        switch self {
        case .scopeClassification: return (0.02, 0.09)
        case .catalogDiscovery: return (0.09, 0.28)
        case .userSelection: return (0.28, 0.30)
        case .webResearch: return (0.30, 0.64)
        case .verifyAndStructure: return (0.64, 0.90)
        case .groundingAudit: return (0.90, 0.99)
        }
    }

    /// Progress bar fractional range `(start, end)` normalized to `0...1` within each active execution phase
    /// (Phase A: Scope + Lineup; Phase C or Single Flour: Deep Research + Verify + Audit).
    public var phaseProgressRange: (start: Double, end: Double) {
        switch self {
        case .scopeClassification: return (0.02, 0.14)
        case .catalogDiscovery: return (0.14, 0.98)
        case .userSelection: return (0.98, 1.00)
        case .webResearch: return (0.04, 0.58)
        case .verifyAndStructure: return (0.58, 0.89)
        case .groundingAudit: return (0.89, 0.99)
        }
    }

    /// Calibrated typical duration (seconds) for ETA estimation based on routing mode, search scope, and batch size.
    public func expectedDurationSeconds(
        routingMode: AIModelRoutingMode,
        resolvedScope: FlourSearchMode,
        selectedCount: Int? = nil
    ) -> Double {
        switch self {
        case .scopeClassification:
            return 1.2
        case .catalogDiscovery:
            let model = ModelRoutingPlan.flourLineupCatalogDiscovery(mode: routingMode).model
            switch model {
            case .helium: return 6.0
            case .neon: return 9.5
            case .carbon: return 12.0
            }
        case .userSelection:
            return 0.0
        case .webResearch:
            let model = ModelRoutingPlan.flourWebSearchResearch(mode: routingMode).model
            let isSingle = (resolvedScope == .singleFlour) || (selectedCount == 1)
            let base: Double
            if isSingle {
                base = 7.5
            } else if let n = selectedCount, n <= 4 {
                base = 9.5
            } else {
                base = 13.0
            }
            switch model {
            case .helium: return base * 0.85
            case .neon: return base * 1.25
            case .carbon: return base * 1.6
            }
        case .verifyAndStructure:
            let isSingle = (resolvedScope == .singleFlour) || (selectedCount == 1)
            if isSingle { return 0.5 }
            let model = ModelRoutingPlan.flourWebSearchVerification(mode: routingMode, resolvedScope: resolvedScope).model
            let scale: Double = (selectedCount ?? 12) <= 4 ? 0.72 : 1.0
            switch model {
            case .helium: return 4.0 * scale
            case .neon: return 8.5 * scale
            case .carbon: return 12.0 * scale
            }
        case .groundingAudit:
            let isSingle = (resolvedScope == .singleFlour) || (selectedCount == 1)
            return isSingle ? 1.2 : 1.8
        }
    }
}

/// Execution state for a single stage in the graphical workflow pipeline.
public enum FlourWebSearchStageStatus: Equatable, Sendable {
    case pending
    case active
    case waitingForUser
    case completed
    case skipped
}

/// Typed stage lifecycle event emitted by `searchFloursOnWebWithBestFit`.
public struct FlourWebSearchStageEvent: Equatable, Sendable {
    public let stage: FlourWebSearchStage
    public let status: FlourWebSearchStageStatus
    public let modelName: String
    public let detail: String?
    public let resolvedScope: FlourSearchMode?

    public init(
        stage: FlourWebSearchStage,
        status: FlourWebSearchStageStatus,
        modelName: String,
        detail: String? = nil,
        resolvedScope: FlourSearchMode? = nil
    ) {
        self.stage = stage
        self.status = status
        self.modelName = modelName
        self.detail = detail
        self.resolvedScope = resolvedScope
    }
}

/// A verified web citation returned by Gemini Google Search grounding.
public struct WebCitation: Identifiable, Codable, Equatable, Hashable, Sendable {
    public var id: String { url }
    public let title: String
    public let url: String

    public init(title: String, url: String) {
        self.title = title
        self.url = url
    }
}

/// A single flour discovered by AI-assisted web search, ready for review and import into the database.
public struct DiscoveredFlourCandidate: Identifiable, Codable, Equatable, Sendable {
    public let id: String
    public let brand: String
    public let name: String
    public let country: String
    public let classification: String
    public let grainType: FlourGrainType
    public let millingMethod: FlourMillingMethod
    public let proteinPercent: Double?
    public let ashPercent: Double?
    public let wValue: Int?
    public let plRatio: Double?
    public let waterAbsorptionPercent: Double?
    public let fallingNumberSeconds: Int?
    public let extractionRatePercent: Double?
    public let isOrganic: Bool
    public let recommendedUses: String
    public let notes: String
    public let sourceNote: String?
    public let sourceURL: String?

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
        sourceNote: String? = nil,
        sourceURL: String? = nil
    ) {
        self.id = id
        self.brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        self.classification = classification.trimmingCharacters(in: .whitespacesAndNewlines)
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
        self.recommendedUses = recommendedUses.trimmingCharacters(in: .whitespacesAndNewlines)
        self.notes = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedSource = sourceNote?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.sourceNote = (trimmedSource?.isEmpty == false) ? trimmedSource : nil
        self.sourceURL = Self.validatedWebURLString(sourceURL)
    }

    public static func validatedWebURLString(_ raw: String?) -> String? {
        guard let cleaned = FlourProfile.cleanSourceURL(raw),
              let url = URL(string: cleaned),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              url.host != nil else {
            return nil
        }
        return cleaned
    }

    /// Returns a copy of this candidate with an updated grounded `sourceURL`.
    public func withSourceURL(_ url: String?) -> DiscoveredFlourCandidate {
        DiscoveredFlourCandidate(
            id: id,
            brand: brand,
            name: name,
            country: country,
            classification: classification,
            grainType: grainType,
            millingMethod: millingMethod,
            proteinPercent: proteinPercent,
            ashPercent: ashPercent,
            wValue: wValue,
            plRatio: plRatio,
            waterAbsorptionPercent: waterAbsorptionPercent,
            fallingNumberSeconds: fallingNumberSeconds,
            extractionRatePercent: extractionRatePercent,
            isOrganic: isOrganic,
            recommendedUses: recommendedUses,
            notes: notes,
            sourceNote: sourceNote,
            sourceURL: url
        )
    }

    /// Returns a copy of this candidate with ungrounded specs stripped (e.g., after Decisions API verification).
    public func strippingUngroundedSpecs(
        stripWValue: Bool,
        stripPLRatio: Bool = false,
        stripClassification: Bool
    ) -> DiscoveredFlourCandidate {
        DiscoveredFlourCandidate(
            id: id,
            brand: brand,
            name: name,
            country: country,
            classification: stripClassification ? "" : classification,
            grainType: grainType,
            millingMethod: millingMethod,
            proteinPercent: proteinPercent,
            ashPercent: ashPercent,
            wValue: stripWValue ? nil : wValue,
            plRatio: stripPLRatio ? nil : plRatio,
            waterAbsorptionPercent: waterAbsorptionPercent,
            fallingNumberSeconds: fallingNumberSeconds,
            extractionRatePercent: extractionRatePercent,
            isOrganic: isOrganic,
            recommendedUses: recommendedUses,
            notes: notes,
            sourceNote: sourceNote,
            sourceURL: sourceURL
        )
    }

    /// Deterministically fills unambiguous statutory European ash % and whole-grain 100% extraction %
    /// when the model left those fields `null`, without ever overwriting an explicitly populated value.
    public func enrichedWithStatutorySpecs() -> DiscoveredFlourCandidate {
        let resolvedAsh = ashPercent ?? FlourWebSearchPromptBuilder.statutoryAshPercent(
            name: name,
            classification: classification,
            country: country
        )
        let resolvedExtraction = extractionRatePercent ?? FlourWebSearchPromptBuilder.definitionalExtractionRate(
            name: name,
            classification: classification,
            grainType: grainType
        )
        if resolvedAsh == ashPercent && resolvedExtraction == extractionRatePercent {
            return self
        }
        return DiscoveredFlourCandidate(
            id: id,
            brand: brand,
            name: name,
            country: country,
            classification: classification,
            grainType: grainType,
            millingMethod: millingMethod,
            proteinPercent: proteinPercent,
            ashPercent: resolvedAsh,
            wValue: wValue,
            plRatio: plRatio,
            waterAbsorptionPercent: waterAbsorptionPercent,
            fallingNumberSeconds: fallingNumberSeconds,
            extractionRatePercent: resolvedExtraction,
            isOrganic: isOrganic,
            recommendedUses: recommendedUses,
            notes: notes,
            sourceNote: sourceNote,
            sourceURL: sourceURL
        )
    }

    /// Valid clickable `URL` for this candidate's grounded source webpage, if present.
    public var resolvedSourceURL: URL? {
        guard let sourceURL else { return nil }
        return URL(string: sourceURL)
    }

    /// Converts this AI-discovered candidate into a persistable `FlourProfile`.
    public func toFlourProfile(existingID: String? = nil) -> FlourProfile {
        FlourProfile(
            id: existingID ?? UUID().uuidString,
            brand: brand,
            name: name,
            country: country.isEmpty ? "Europe" : country,
            classification: classification,
            grainType: grainType,
            millingMethod: millingMethod,
            proteinPercent: proteinPercent,
            ashPercent: ashPercent,
            wValue: wValue,
            plRatio: plRatio,
            waterAbsorptionPercent: waterAbsorptionPercent,
            fallingNumberSeconds: fallingNumberSeconds,
            extractionRatePercent: extractionRatePercent,
            isOrganic: isOrganic,
            recommendedUses: recommendedUses,
            notes: notes,
            sourceURL: sourceURL,
            isBuiltIn: false,
            updatedAt: Date()
        ).normalized()
    }

    enum CodingKeys: String, CodingKey {
        case brand
        case name
        case country
        case classification
        case grainType = "grain_type"
        case millingMethod = "milling_method"
        case proteinPercent = "protein_percent"
        case ashPercent = "ash_percent"
        case wValue = "w_value"
        case plRatio = "pl_ratio"
        case waterAbsorptionPercent = "water_absorption_percent"
        case fallingNumberSeconds = "falling_number_seconds"
        case extractionRatePercent = "extraction_rate_percent"
        case isOrganic = "is_organic"
        case recommendedUses = "recommended_uses"
        case notes
        case sourceNote = "source_note"
        case sourceURL = "source_url"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawBrand = (try? c.decodeIfPresent(String.self, forKey: .brand)) ?? ""
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        let rawCountry = (try? c.decodeIfPresent(String.self, forKey: .country)) ?? "Europe"
        let rawClass = (try? c.decodeIfPresent(String.self, forKey: .classification)) ?? ""
        let rawGrain = (try? c.decodeIfPresent(String.self, forKey: .grainType)) ?? "Wheat"
        let rawMilling = (try? c.decodeIfPresent(String.self, forKey: .millingMethod)) ?? "Unspecified"

        self.init(
            id: UUID().uuidString,
            brand: rawBrand,
            name: rawName,
            country: rawCountry,
            classification: rawClass,
            grainType: Self.parseGrainType(rawGrain),
            millingMethod: Self.parseMillingMethod(rawMilling),
            proteinPercent: Self.decodeFlexibleDouble(c, forKey: .proteinPercent),
            ashPercent: Self.decodeFlexibleDouble(c, forKey: .ashPercent),
            wValue: Self.decodeFlexibleInt(c, forKey: .wValue),
            plRatio: Self.decodeFlexibleDouble(c, forKey: .plRatio),
            waterAbsorptionPercent: Self.decodeFlexibleDouble(c, forKey: .waterAbsorptionPercent),
            fallingNumberSeconds: Self.decodeFlexibleInt(c, forKey: .fallingNumberSeconds),
            extractionRatePercent: Self.decodeFlexibleDouble(c, forKey: .extractionRatePercent),
            isOrganic: (try? c.decodeIfPresent(Bool.self, forKey: .isOrganic)) ?? false,
            recommendedUses: (try? c.decodeIfPresent(String.self, forKey: .recommendedUses)) ?? "",
            notes: (try? c.decodeIfPresent(String.self, forKey: .notes)) ?? "",
            sourceNote: try? c.decodeIfPresent(String.self, forKey: .sourceNote),
            sourceURL: try? c.decodeIfPresent(String.self, forKey: .sourceURL)
        )
    }

    private static func decodeFlexibleDouble(
        _ c: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Double? {
        if let v = try? c.decodeIfPresent(Double.self, forKey: key) {
            return v >= 0 ? v : nil
        }
        if let v = try? c.decodeIfPresent(Int.self, forKey: key) {
            return v >= 0 ? Double(v) : nil
        }
        if let raw = try? c.decodeIfPresent(String.self, forKey: key) {
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "%", with: "")
                .replacingOccurrences(of: ",", with: ".")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if let v = Double(cleaned), v >= 0 { return v }
        }
        return nil
    }

    private static func decodeFlexibleInt(
        _ c: KeyedDecodingContainer<CodingKeys>,
        forKey key: CodingKeys
    ) -> Int? {
        if let v = try? c.decodeIfPresent(Int.self, forKey: key) {
            return v >= 0 ? v : nil
        }
        if let v = Self.decodeFlexibleDouble(c, forKey: key) {
            return Int(v.rounded())
        }
        return nil
    }

    static func parseGrainType(_ raw: String) -> FlourGrainType {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = FlourGrainType(rawValue: raw) { return exact }
        if lower.contains("whole") || lower.contains("volkoren") || lower.contains("integrale") || lower.contains("complet") {
            return .wholeWheat
        }
        if lower.contains("spelt") || lower.contains("dinkel") || lower.contains("epeautre") || lower.contains("épeautre") {
            return .spelt
        }
        if lower.contains("rye") || lower.contains("roggen") || lower.contains("rogge") || lower.contains("seigle") {
            return .rye
        }
        if lower.contains("emmer") { return .emmer }
        if lower.contains("einkorn") || lower.contains("eenkoorn") || lower.contains("petit") { return .einkorn }
        if lower.contains("durum") || lower.contains("semolina") || lower.contains("semola") { return .durum }
        if lower.contains("heritage") || lower.contains("oland") || lower.contains("øland") || lower.contains("khorasan") || lower.contains("kamut") {
            return .heritageWheat
        }
        if lower.contains("multi") || lower.contains("seed") || lower.contains("granen") || lower.contains("grain") {
            return .multigrain
        }
        if lower.contains("wheat") || lower.contains("tarwe") || lower.contains("ble") || lower.contains("blé") || lower.contains("weizen") || lower.contains("grano") {
            return .wheat
        }
        return .other
    }

    static func parseMillingMethod(_ raw: String) -> FlourMillingMethod {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let exact = FlourMillingMethod(rawValue: raw) { return exact }
        if lower.contains("mix") || lower.contains("soder") { return .mixed }
        if lower.contains("stone") || lower.contains("meule") || lower.contains("steen") || lower.contains("pietra") || lower.contains("stein") {
            return .stoneMilled
        }
        if lower.contains("roller") || lower.contains("cylinder") || lower.contains("cylindre") || lower.contains("wals") {
            return .rollerMilled
        }
        return .unspecified
    }
}

/// Structured JSON payload returned by Gemini when searching the web for flour technical specs.
public struct FlourWebSearchResponse: Codable, Equatable, Sendable {
    public let summary: String
    public let flours: [DiscoveredFlourCandidate]
    public let hasMoreNewFlours: Bool
    public let additionalNewFloursCount: Int?

    public init(
        summary: String,
        flours: [DiscoveredFlourCandidate],
        hasMoreNewFlours: Bool = false,
        additionalNewFloursCount: Int? = nil
    ) {
        self.summary = summary
        self.flours = flours
        self.hasMoreNewFlours = hasMoreNewFlours
        self.additionalNewFloursCount = additionalNewFloursCount
    }

    enum CodingKeys: String, CodingKey {
        case summary
        case flours
        case hasMoreNewFlours = "has_more_new_flours"
        case additionalNewFloursCount = "additional_new_flours_count"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.summary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        self.flours = (try? c.decodeIfPresent([DiscoveredFlourCandidate].self, forKey: .flours)) ?? []
        self.hasMoreNewFlours = (try? c.decodeIfPresent(Bool.self, forKey: .hasMoreNewFlours)) ?? false
        if let intVal = try? c.decodeIfPresent(Int.self, forKey: .additionalNewFloursCount), intVal > 0 {
            self.additionalNewFloursCount = intVal
        } else {
            self.additionalNewFloursCount = nil
        }
    }

    public static var jsonSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "summary": [
                    "type": "string",
                    "description": "1-2 sentence summary of findings and any unpublished metrics."
                ],
                "has_more_new_flours": [
                    "type": "boolean",
                    "description": "True if >12 distinct new bread flours exist beyond those returned."
                ],
                "additional_new_flours_count": [
                    "type": ["integer", "null"],
                    "description": "Approx count of additional new flours beyond the 12 returned, or null."
                ],
                "flours": [
                    "type": "array",
                    "description": "Up to 12 distinct newly discovered bread-baking flours.",
                    "items": [
                        "type": "object",
                        "properties": [
                            "brand": ["type": "string", "description": "Official mill or brand name."],
                            "name": ["type": "string", "description": "Official flour product name."],
                            "country": ["type": "string", "description": "Country of origin in English."],
                            "classification": ["type": "string", "description": "Exact mill classification code (e.g. Tipo 00, T65, Type 550) or empty string."],
                            "grain_type": [
                                "type": "string",
                                "enum": FlourGrainType.allCases.map(\.rawValue)
                            ],
                            "milling_method": [
                                "type": "string",
                                "enum": FlourMillingMethod.allCases.map(\.rawValue)
                            ],
                            "protein_percent": ["type": ["number", "null"], "description": "Protein % (midpoint if range) or null."],
                            "ash_percent": ["type": ["number", "null"], "description": "Dry-matter ash % or null."],
                            "w_value": ["type": ["integer", "null"], "description": "Alveograph W or null if unpublished/unmeasurable."],
                            "pl_ratio": ["type": ["number", "null"], "description": "Alveograph P/L or null."],
                            "water_absorption_percent": ["type": ["number", "null"], "description": "Documented water absorption % or null."],
                            "falling_number_seconds": ["type": ["integer", "null"], "description": "Hagberg Falling Number (s) or null."],
                            "extraction_rate_percent": ["type": ["number", "null"], "description": "Extraction % (100 for whole grain) or null."],
                            "is_organic": ["type": "boolean"],
                            "recommended_uses": ["type": "string", "description": "Short comma-separated bread uses."],
                            "notes": ["type": "string", "description": "1-2 concise technical phrases (ranges, gluten feel, caveats)."],
                            "source_note": ["type": ["string", "null"], "description": "Brief provenance note or null."],
                            "source_url": ["type": ["string", "null"], "description": "Exact grounded https:// URL or null."]
                        ],
                        "required": [
                            "brand",
                            "name",
                            "country",
                            "classification",
                            "grain_type",
                            "milling_method",
                            "protein_percent",
                            "ash_percent",
                            "w_value",
                            "pl_ratio",
                            "water_absorption_percent",
                            "falling_number_seconds",
                            "extraction_rate_percent",
                            "is_organic",
                            "recommended_uses",
                            "notes",
                            "source_note",
                            "source_url"
                        ]
                    ]
                ]
            ],
            "required": ["summary", "has_more_new_flours", "additional_new_flours_count", "flours"]
        ]
    }
}

/// A lightweight flour entry discovered during Phase A (Mill / Brand Lineup Catalog Discovery),
/// before deep technical spec-sheet research is performed on the user's selected subset.
public struct DiscoveredCatalogFlour: Identifiable, Codable, Equatable, Hashable, Sendable {
    public let id: String
    public let brand: String
    public let name: String
    public let classification: String
    public let grainType: FlourGrainType
    public let isOrganic: Bool
    public let productURL: String?
    public let isManualEntry: Bool

    public init(
        id: String = UUID().uuidString,
        brand: String,
        name: String,
        classification: String = "",
        grainType: FlourGrainType = .wheat,
        isOrganic: Bool = false,
        productURL: String? = nil,
        isManualEntry: Bool = false
    ) {
        self.id = id
        self.brand = brand.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.classification = classification.trimmingCharacters(in: .whitespacesAndNewlines)
        self.grainType = grainType
        self.isOrganic = isOrganic
        self.productURL = DiscoveredFlourCandidate.validatedWebURLString(productURL)
        self.isManualEntry = isManualEntry
    }

    public var resolvedProductURL: URL? {
        guard let productURL else { return nil }
        return URL(string: productURL)
    }

    /// Stable canonical selection key used for Phase C cache keying.
    public var canonicalSelectionKey: String {
        let b = FlourWebSearchPromptBuilder.normalizeIdentity(brand)
        let n = FlourWebSearchPromptBuilder.normalizeIdentity(name)
        let c = FlourWebSearchPromptBuilder.normalizeIdentity(classification)
        return "\(b)|\(n)|\(c)|\(grainType.rawValue)|\(isOrganic ? "bio" : "conv")"
    }

    public func withBrand(_ fallbackBrand: String) -> DiscoveredCatalogFlour {
        guard brand.isEmpty else { return self }
        return DiscoveredCatalogFlour(
            id: id,
            brand: fallbackBrand,
            name: name,
            classification: classification,
            grainType: grainType,
            isOrganic: isOrganic,
            productURL: productURL,
            isManualEntry: isManualEntry
        )
    }

    enum CodingKeys: String, CodingKey {
        case brand
        case name
        case classification
        case grainType = "grain_type"
        case isOrganic = "is_organic"
        case productURL = "product_url"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawBrand = (try? c.decodeIfPresent(String.self, forKey: .brand)) ?? ""
        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name)) ?? ""
        let rawClass = (try? c.decodeIfPresent(String.self, forKey: .classification)) ?? ""
        let rawGrain = (try? c.decodeIfPresent(String.self, forKey: .grainType)) ?? "Wheat"
        let organic = (try? c.decodeIfPresent(Bool.self, forKey: .isOrganic)) ?? false
        let rawURL = try? c.decodeIfPresent(String.self, forKey: .productURL)

        self.init(
            id: UUID().uuidString,
            brand: rawBrand,
            name: rawName,
            classification: rawClass,
            grainType: DiscoveredFlourCandidate.parseGrainType(rawGrain),
            isOrganic: organic,
            productURL: rawURL,
            isManualEntry: false
        )
    }
}

/// Structured JSON payload returned by Gemini during Phase A (Mill / Brand Lineup Catalog Discovery).
public struct MillLineupCatalogResponse: Codable, Equatable, Sendable {
    public let millName: String
    public let country: String
    public let summary: String
    public let hasMoreInCatalog: Bool
    public let flours: [DiscoveredCatalogFlour]

    public init(
        millName: String,
        country: String,
        summary: String,
        hasMoreInCatalog: Bool = false,
        flours: [DiscoveredCatalogFlour]
    ) {
        let trimmedMill = millName.trimmingCharacters(in: .whitespacesAndNewlines)
        self.millName = trimmedMill
        self.country = country.trimmingCharacters(in: .whitespacesAndNewlines)
        self.summary = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        self.hasMoreInCatalog = hasMoreInCatalog
        self.flours = flours.map { $0.withBrand(trimmedMill) }
    }

    enum CodingKeys: String, CodingKey {
        case millName = "mill_name"
        case country
        case summary
        case hasMoreInCatalog = "has_more_in_catalog"
        case flours
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rawMill = (try? c.decodeIfPresent(String.self, forKey: .millName)) ?? ""
        let rawCountry = (try? c.decodeIfPresent(String.self, forKey: .country)) ?? "Europe"
        let rawSummary = (try? c.decodeIfPresent(String.self, forKey: .summary)) ?? ""
        let rawMore = (try? c.decodeIfPresent(Bool.self, forKey: .hasMoreInCatalog)) ?? false
        let rawFlours = (try? c.decodeIfPresent([DiscoveredCatalogFlour].self, forKey: .flours)) ?? []
        self.init(
            millName: rawMill,
            country: rawCountry,
            summary: rawSummary,
            hasMoreInCatalog: rawMore,
            flours: rawFlours
        )
    }

    public static var jsonSchema: [String: Any] {
        [
            "type": "object",
            "properties": [
                "mill_name": [
                    "type": "string",
                    "description": "Official mill or brand name."
                ],
                "country": [
                    "type": "string",
                    "description": "Country of origin in English."
                ],
                "summary": [
                    "type": "string",
                    "description": "1-2 sentence overview of the mill's bread-baking flour lineup."
                ],
                "has_more_in_catalog": [
                    "type": "boolean",
                    "description": "True ONLY if the mill genuinely offers more bread flours beyond those enumerated in this response."
                ],
                "flours": [
                    "type": "array",
                    "description": "Complete list of bread-baking flours offered by this mill/brand (no 12-item cap).",
                    "items": [
                        "type": "object",
                        "properties": [
                            "name": [
                                "type": "string",
                                "description": "Exact official product name without fabricated foreign type codes."
                            ],
                            "classification": [
                                "type": "string",
                                "description": "Official mill type code (e.g. Tipo 00, T65, Type 550) or empty string."
                            ],
                            "grain_type": [
                                "type": "string",
                                "enum": FlourGrainType.allCases.map(\.rawValue)
                            ],
                            "is_organic": [
                                "type": "boolean",
                                "description": "True if certified Organic/Bio/Eko/AB."
                            ],
                            "product_url": [
                                "type": ["string", "null"],
                                "description": "Exact grounded https:// product or spec page URL if directly found, else null."
                            ]
                        ],
                        "required": ["name", "classification", "grain_type", "is_organic", "product_url"]
                    ]
                ]
            ],
            "required": ["mill_name", "country", "summary", "has_more_in_catalog", "flours"]
        ]
    }
}

/// Complete output of Phase A (Mill / Brand Lineup Catalog Discovery).
public struct MillLineupCatalogResult: Equatable, Sendable {
    public let interactionId: String
    public let model: GeminiAuditModel
    public let query: String
    public let millName: String
    public let country: String
    public let summary: String
    public let flours: [DiscoveredCatalogFlour]
    public let skippedNonBreadCount: Int
    public let hasMoreInCatalog: Bool
    public let searchQueries: [String]
    public let fetchedURLs: [String]
    public let citations: [WebCitation]
    public let thoughtSummary: String?
    public let usage: AuditUsageStats?
    public let elapsedSeconds: TimeInterval
    public let modelTrace: WorkflowModelTrace

    public init(
        interactionId: String,
        model: GeminiAuditModel,
        query: String,
        millName: String,
        country: String,
        summary: String,
        flours: [DiscoveredCatalogFlour],
        skippedNonBreadCount: Int = 0,
        hasMoreInCatalog: Bool = false,
        searchQueries: [String],
        fetchedURLs: [String] = [],
        citations: [WebCitation],
        thoughtSummary: String? = nil,
        usage: AuditUsageStats? = nil,
        elapsedSeconds: TimeInterval,
        modelTrace: WorkflowModelTrace? = nil
    ) {
        self.interactionId = interactionId
        self.model = model
        self.query = query
        self.millName = millName
        self.country = country
        self.summary = summary
        self.flours = flours
        self.skippedNonBreadCount = skippedNonBreadCount
        self.hasMoreInCatalog = hasMoreInCatalog
        self.searchQueries = searchQueries
        self.fetchedURLs = fetchedURLs
        self.citations = citations
        self.thoughtSummary = thoughtSummary
        self.usage = usage
        self.elapsedSeconds = elapsedSeconds
        self.modelTrace = modelTrace ?? WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Lineup Catalog", modelName: model.displayName, modelCode: model.rawValue)
        ])
    }

    /// Returns a new copy with additional flours appended (preserving deduplication & metadata).
    public func mergingAdditional(_ extra: MillLineupCatalogResult) -> MillLineupCatalogResult {
        let mergedFlours = FlourWebSearchPromptBuilder.deduplicateCatalogFlours(flours + extra.flours)
        var mergedQueries = searchQueries
        for q in extra.searchQueries where !mergedQueries.contains(q) { mergedQueries.append(q) }
        var mergedURLs = fetchedURLs
        for u in extra.fetchedURLs where !mergedURLs.contains(u) { mergedURLs.append(u) }
        var mergedCitations = citations
        for c in extra.citations where !mergedCitations.contains(where: { $0.url == c.url }) { mergedCitations.append(c) }
        let combinedThoughts = [thoughtSummary, extra.thoughtSummary]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n---\n\n")
        return MillLineupCatalogResult(
            interactionId: extra.interactionId.isEmpty ? interactionId : extra.interactionId,
            model: extra.model,
            query: query,
            millName: millName.isEmpty ? extra.millName : millName,
            country: country.isEmpty ? extra.country : country,
            summary: summary.isEmpty ? extra.summary : summary,
            flours: mergedFlours,
            skippedNonBreadCount: skippedNonBreadCount + extra.skippedNonBreadCount,
            hasMoreInCatalog: extra.hasMoreInCatalog,
            searchQueries: mergedQueries,
            fetchedURLs: mergedURLs,
            citations: mergedCitations,
            thoughtSummary: combinedThoughts.isEmpty ? nil : combinedThoughts,
            usage: AuditUsageStats.combining([usage, extra.usage]),
            elapsedSeconds: elapsedSeconds + extra.elapsedSeconds,
            modelTrace: WorkflowModelTrace(stages: modelTrace.stages + extra.modelTrace.stages)
        )
    }

    /// Returns a copy with an additional user-typed flour appended.
    public func appendingManualFlour(_ manual: DiscoveredCatalogFlour) -> MillLineupCatalogResult {
        MillLineupCatalogResult(
            interactionId: interactionId,
            model: model,
            query: query,
            millName: millName,
            country: country,
            summary: summary,
            flours: flours + [manual],
            skippedNonBreadCount: skippedNonBreadCount,
            hasMoreInCatalog: hasMoreInCatalog,
            searchQueries: searchQueries,
            fetchedURLs: fetchedURLs,
            citations: citations,
            thoughtSummary: thoughtSummary,
            usage: usage,
            elapsedSeconds: elapsedSeconds,
            modelTrace: modelTrace
        )
    }
}

/// Complete output of an AI-assisted web search for flour properties.
public struct FlourWebSearchResult: Equatable, Sendable {
    public let interactionId: String
    public let model: GeminiAuditModel
    public let query: String
    public let resolvedMode: FlourSearchMode
    public let summary: String
    public let flours: [DiscoveredFlourCandidate]
    public let skippedExistingCount: Int
    public let skippedNonBreadCount: Int
    public let hasMoreNewFlours: Bool
    public let additionalNewFloursCount: Int?
    public let searchQueries: [String]
    public let fetchedURLs: [String]
    public let citations: [WebCitation]
    public let thoughtSummary: String?
    public let usage: AuditUsageStats?
    public let elapsedSeconds: TimeInterval
    public let modelTrace: WorkflowModelTrace
    public let strippedUngroundedSpecCount: Int
    public let wasUserSelectedSubset: Bool
    public let unmatchedSelectedNames: [String]
    public let potentialDuplicateCandidateIDs: Set<String>

    public init(
        interactionId: String,
        model: GeminiAuditModel,
        query: String,
        resolvedMode: FlourSearchMode = .auto,
        summary: String,
        flours: [DiscoveredFlourCandidate],
        skippedExistingCount: Int = 0,
        skippedNonBreadCount: Int = 0,
        hasMoreNewFlours: Bool = false,
        additionalNewFloursCount: Int? = nil,
        searchQueries: [String],
        fetchedURLs: [String] = [],
        citations: [WebCitation],
        thoughtSummary: String?,
        usage: AuditUsageStats?,
        elapsedSeconds: TimeInterval,
        modelTrace: WorkflowModelTrace? = nil,
        strippedUngroundedSpecCount: Int = 0,
        wasUserSelectedSubset: Bool = false,
        unmatchedSelectedNames: [String] = [],
        potentialDuplicateCandidateIDs: Set<String> = []
    ) {
        self.interactionId = interactionId
        self.model = model
        self.query = query
        self.resolvedMode = resolvedMode
        self.summary = summary
        self.flours = flours
        self.skippedExistingCount = skippedExistingCount
        self.skippedNonBreadCount = skippedNonBreadCount
        self.hasMoreNewFlours = hasMoreNewFlours
        self.additionalNewFloursCount = additionalNewFloursCount
        self.searchQueries = searchQueries
        self.fetchedURLs = fetchedURLs
        self.citations = citations
        self.thoughtSummary = thoughtSummary
        self.usage = usage
        self.elapsedSeconds = elapsedSeconds
        self.modelTrace = modelTrace ?? WorkflowModelTrace(stages: [
            WorkflowStageTrace(stageLabel: "Web Search", modelName: model.displayName, modelCode: model.rawValue)
        ])
        self.strippedUngroundedSpecCount = strippedUngroundedSpecCount
        self.wasUserSelectedSubset = wasUserSelectedSubset
        self.unmatchedSelectedNames = unmatchedSelectedNames
        self.potentialDuplicateCandidateIDs = potentialDuplicateCandidateIDs
    }
}

/// Builds grounded web-search prompts for researching flour brand technical specifications.
public enum FlourWebSearchPromptBuilder {

    public static let maxNewFloursPerSearch: Int = 12
    /// Maximum flours researched deeply in a single Phase C API batch; selections >12 auto-chunk sequentially.
    public static let maxFloursPerDeepBatch: Int = 12

    public static let systemInstruction: String = """
    You are an expert milling technologist and artisan bread researcher helping a bread baker populate their BakerCalc Bread-Baking Flour Properties Database.

    ### Research Rules
    1. **Bread-Baking Flours Only (Discard Non-Bread Flours Early):** In mill/brand searches (outside explicit single-flour lookups), focus EXCLUSIVELY on flours suited for yeast or sourdough bread baking (artisan bread wheat, strong/high-protein wheat, Tipo 00/0/1/2 for bread/pizza/focaccia, T55–T150, Type 550–1600, wholemeal/volkoren, rye/rogge, spelt/dinkel, emmer, einkorn, Khorasan/heritage wheat, semolina rimacinata for bread, and savory bread mixes / *broodmix*). Strictly IGNORE and DISCARD non-bread products: cake/pastry flours (*banketbloem*, *Zeeuwse bloem*, *taartmeel*, *T45 pâtissière*, *pasticceria*, *Kuchenmehl*, cake flour), self-raising flours (*zelfrijzend bakmeel*), pancake/waffle/crepe/oliebollen/cookie/brownie/cake mixes, breadcrumbs (*paneermeel*), starches (*maizena*, potato/tapioca starch), polenta, pasta-only/gnocchi flours, and non-bread nut/coconut/chickpea/rice flours. Do NOT count discarded non-bread products toward `has_more_new_flours`.
    2. Always use Google Search to verify official mill technical data sheets (*fiche technique*, *scheda tecnica*, *Spezifikation*, distributor spec sheets, or nutrition panels) for the requested flour(s) or mill.
    2. Extract accurate numeric specifications whenever published:
       - **Protein %** (from spec sheet or g protein per 100g nutrition label; use the midpoint if a narrow range is published and note the full range in `notes`).
       - **Ash Content %** (convert German/Austrian/French type numbers accurately ONLY when the mill explicitly labels the flour with that type number, e.g., Type 550 = 0.55%, T65 = 0.65%, Type 1050 = 1.05%, T150 = 1.50%; otherwise leave `null`).
       - **Chopin Alveograph W-value** and **P/L ratio** ONLY when published or reliably documented for that flour (never invent W-values for wholemeal, rye, or mills that do not publish alveograph specs — set `null` instead!).
       - **Water Absorption %** (Farinograph or baker-recommended hydration capacity when documented).
       - **Hagberg Falling Number (s)** and **Extraction Rate %** when documented.
    3. **Never Fabricate Foreign Flour Type Codes:** Use ONLY the exact product name and classification that the mill or retailer actually publishes. Do NOT append foreign type numbers (such as German `Type 630`, French `T65`, or Italian `Tipo 00`) to `name` or `classification` unless the mill itself uses that designation on the bag or website. Cross-country functional equivalents belong ONLY in `notes`.
    4. Distinguish carefully between roller-milled vs. stone-milled (*sur meule*, *macinata a pietra*, *steengemalen*) and certified organic (*Bio*, *AB*, *KRAV*, *Organic*).
    5. Keep `notes` concise (1–2 concrete sentences) with actionable dough physics useful for sourdough/yeast recipe analysis (e.g., published ranges, cold-retard ceiling, fragile spelt/einkorn gluten, rye amylase/acidification needs, additives/ascorbic acid).
    6. **Strictly Exclude Already-Stored Flours & Wording Variants (Up to 12 New Flours):** Whenever an "Already in BakerCalc Flour Database" list is provided in the prompt, do NOT return any of those already-stored flours OR word-order/inflection/notation/parenthetical rephrasings of them (for example, if `Frans type 65` is listed, do NOT return `Franse tarwebloem type 65`, `Franse bloem T65`, or `Franse tarwebloem T65`; if `Biologische Speltbloem` is listed, do NOT return `Speltbloem Biologisch` or `Bio Speltbloem`; if `Biologisch Volkoren Emmermeel` is listed, do NOT return `Emmer Volkorenmeel Biologisch`; if `Italiaanse Bloem Tipo 00` is listed, do NOT return `Italiaanse Bloem Tipo 00 (Farina Speciale)`). Instead, search for and return up to 12 genuinely *new* distinct flours not yet in the database. If the web search uncovers MORE than 12 distinct new flours not yet in the database, return the 12 most representative new flours in `flours`, set `"has_more_new_flours": true`, and provide an approximate `"additional_new_flours_count"`. If every known flour for that query is already in the database, return `"flours": []`, `"has_more_new_flours": false`, and state clearly in `summary` that all known flours are already stored.
    7. **Populate Grounded `source_url`:** For every flour in `flours`, set `"source_url"` to the exact `https://...` URL from your Google Search results where that flour's product data/specifications were verified (preferring the official mill page or direct product/spec page). Never invent or guess a URL — set `null` only if no URL was available.
    8. Return ONLY valid JSON matching the required schema with no surrounding commentary.
    """

    /// Normalizes text for diacritic- and case-insensitive flour identity comparisons.
    public static func normalizeIdentity(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "œ", with: "oe")
    }

    private static let genericBrandStopWords: Set<String> = [
        "grutterij", "molen", "molens", "windkorenmolen", "korenmolen", "moulin", "moulins",
        "minoterie", "molino", "mulino", "muhle", "muehle", "mill", "mills", "millers",
        "farinera", "harinera", "harinas", "les", "la", "le", "de", "het", "van", "the", "of"
    ]

    private static let leadingBrandArticles: [String] = [
        "de ", "het ", "van ", "la ", "le ", "les ", "the "
    ]

    private static let compoundSplitMap: [String: [String]] = [
        "speltbloem": ["spelt", "bloem"],
        "speltmeel": ["spelt", "meel"],
        "speltvolkorenmeel": ["spelt", "volkoren", "meel"],
        "tarwebloem": ["tarwe", "bloem"],
        "tarwemeel": ["tarwe", "meel"],
        "volkorenmeel": ["volkoren", "meel"],
        "volkorentarwemeel": ["volkoren", "tarwe", "meel"],
        "roggemeel": ["rogge", "meel"],
        "roggebloem": ["rogge", "bloem"],
        "roggevolkorenmeel": ["rogge", "volkoren", "meel"],
        "emmermeel": ["emmer", "meel"],
        "eenkoornmeel": ["eenkoorn", "meel"],
        "eenkhoornmeel": ["eenkoorn", "meel"],
        "eenhoornmeel": ["eenkoorn", "meel"],
        "havermeel": ["haver", "meel"],
        "gerstemeel": ["gerst", "meel"],
        "boekweitmeel": ["boekweit", "meel"],
        "maismeel": ["mais", "meel"],
        "lemairemeel": ["lemaire", "meel"],
        "patentbloem": ["patent", "bloem"],
        "banketbloem": ["banket", "bloem"],
        "broodbloem": ["brood", "bloem"],
        "broodmeel": ["brood", "meel"],
        "meergranenmeel": ["meergranen", "meel"],
        "weizenmehl": ["weizen", "mehl"],
        "weizenvollkornmehl": ["weizen", "volkoren", "mehl"],
        "roggenmehl": ["roggen", "mehl"],
        "roggenvollkornmehl": ["roggen", "volkoren", "mehl"],
        "dinkelmehl": ["dinkel", "mehl"],
        "dinkelvollkornmehl": ["dinkel", "volkoren", "mehl"],
        "khorasanmeel": ["khorasan", "meel"],
        "speltbroodmix": ["spelt", "broodmix"],
        "tarwebroodmix": ["tarwe", "broodmix"]
    ]

    private static let tokenSynonymMap: [String: String] = [
        "biologische": "bio",
        "biologisch": "bio",
        "biologique": "bio",
        "biological": "bio",
        "organic": "bio",
        "ekologisch": "bio",
        "okologisch": "bio",
        "oekologisch": "bio",
        "ecologica": "bio",
        "ecologique": "bio",
        "eko": "bio",
        "franse": "frans",
        "french": "frans",
        "francaise": "frans",
        "francais": "frans",
        "franzosische": "frans",
        "franzosisch": "frans",
        "franzosisches": "frans",
        "italiaanse": "italiaans",
        "italian": "italiaans",
        "italiana": "italiaans",
        "italienische": "italiaans",
        "amerikaanse": "amerikaans",
        "american": "amerikaans",
        "duitse": "duits",
        "german": "duits",
        "deutsche": "duits",
        "deutsch": "duits",
        "zwitserse": "zwitsers",
        "swiss": "zwitsers",
        "schweizer": "zwitsers",
        "spaanse": "spaans",
        "spanish": "spaans",
        "nederlandse": "nederlands",
        "dutch": "nederlands",
        "eenkhoorn": "eenkoorn",
        "eenhoorn": "eenkoorn",
        "integrale": "volkoren",
        "integral": "volkoren",
        "complete": "volkoren",
        "complet": "volkoren",
        "wholemeal": "volkoren",
        "wholewheat": "volkoren",
        "wholegrain": "volkoren",
        "vollkorn": "volkoren",
        "00": "tipo00"
    ]

    private static let genericFlourDescriptors: Set<String> = [
        "volkoren", "tarwe", "wheat", "ble", "weizen", "grano", "trigo",
        "farine", "farina", "meel", "bloem", "flour", "mehl", "bio"
    ]

    private static let nationalityDescriptors: Set<String> = [
        "frans", "italiaans", "duits", "amerikaans", "zwitsers", "spaans", "nederlands"
    ]

    private static let flourTypeCodeRegex: NSRegularExpression = try! NSRegularExpression(
        pattern: #"^(?:t\d{2,3}|type\d{3,4}|tipo(?:00|0|1|2)|w\d{3,4}|r\d{3,4})$"#
    )

    private static let typeCodeCanonicalizationRules: [(regex: NSRegularExpression, template: String)] = [
        // French statutory T-codes (45, 55, 65, 80, 85, 110, 130, 150, 170)
        (try! NSRegularExpression(pattern: #"\b(?:type|typ|t)\s*[-]?\s*(45|55|65|80|85|110|130|150|170)\b"#), "t$1"),
        // German / Austrian DIN 3-4 digit type codes (405, 550, 630, 812, 1050, 1150, 1370, 1600, 1740...)
        (try! NSRegularExpression(pattern: #"\b(?:type|typ)\s*[-]?\s*(\d{3,4})\b"#), "type$1"),
        // Austrian W/R codes (W480, W700, W1600, R500, R960)
        (try! NSRegularExpression(pattern: #"\b(w)\s*[-]?\s*(480|700|1600)\b"#), "w$2"),
        (try! NSRegularExpression(pattern: #"\b(r)\s*[-]?\s*(500|960)\b"#), "r$2"),
        // Italian Tipo codes (Tipo 00, Tipo 0, Tipo 1, Tipo 2)
        (try! NSRegularExpression(pattern: #"\btipo\s*[-]?\s*(00|0|1|2)\b"#), "tipo$1")
    ]

    /// Extracts canonical brand tokens (ignoring generic words like "molen", "grutterij", "molino", quotes, punctuation).
    public static func canonicalBrandTokens(_ brand: String) -> Set<String> {
        let normalized = normalizeIdentity(brand)
        let rawTokens = normalized
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 2 }
        let filtered = Set(rawTokens.filter { !genericBrandStopWords.contains($0) })
        return filtered.isEmpty ? Set(rawTokens) : filtered
    }

    /// Compact alphanumeric brand string with leading articles removed (matches "De Zuidmolen" == "De Zuid-Molen" == "Zuid Molen").
    private static func compactBrandIdentifier(_ brand: String) -> String {
        var norm = normalizeIdentity(brand)
        for article in leadingBrandArticles where norm.hasPrefix(article) {
            norm = String(norm.dropFirst(article.count))
            break
        }
        return norm.components(separatedBy: CharacterSet.alphanumerics.inverted).joined()
    }

    /// True if two brand strings refer to the same mill/brand.
    public static func brandsMatch(_ lhs: String, _ rhs: String) -> Bool {
        let nl = normalizeIdentity(lhs)
        let nr = normalizeIdentity(rhs)
        if nl == nr { return true }
        let cl = compactBrandIdentifier(lhs)
        let cr = compactBrandIdentifier(rhs)
        if !cl.isEmpty && cl == cr { return true }
        let tl = canonicalBrandTokens(lhs)
        let tr = canonicalBrandTokens(rhs)
        guard !tl.isEmpty && !tr.isEmpty else { return false }
        return tl == tr || tl.isSubset(of: tr) || tr.isSubset(of: tl)
    }

    /// Splits a flour name into its base text (outside parentheses) and optional parenthetical text.
    private static func splitParenthetical(_ raw: String) -> (base: String, parenthetical: String?) {
        guard let open = raw.firstIndex(of: "("),
              let close = raw[open...].lastIndex(of: ")"),
              open < close else {
            return (raw, nil)
        }
        let base = (String(raw[..<open]) + " " + String(raw[raw.index(after: close)...]))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let inner = String(raw[raw.index(after: open)..<close])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return (base.isEmpty ? raw : base, inner.isEmpty ? nil : inner)
    }

    /// Canonicalizes multi-token European flour type codes before token splitting so
    /// "type 65", "Type-65", "T 65", and "T65" all map to "t65"; "Type 550"/"Typ 550" map to "type550";
    /// and "Tipo 00" maps to "tipo00".
    private static func canonicalizeTypeCodesInText(_ normalizedText: String) -> String {
        // Fast path: every European flour type code contains at least one ASCII digit
        guard normalizedText.utf8.contains(where: { $0 >= 48 && $0 <= 57 }) else {
            return normalizedText
        }
        var text = normalizedText
        for rule in typeCodeCanonicalizationRules {
            let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
            text = rule.regex.stringByReplacingMatches(in: text, options: [], range: nsRange, withTemplate: rule.template)
        }
        return text
    }

    /// Tokenizes a flour name into canonical root tokens (normalizing European type codes,
    /// decomposing Dutch/German compounds, and normalizing inflections/cross-language synonyms).
    public static func canonicalNameTokens(_ name: String) -> Set<String> {
        let normalized = canonicalizeTypeCodesInText(normalizeIdentity(name))
        let parts = normalized
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        var tokens: Set<String> = []
        for rawPart in parts {
            let mapped = tokenSynonymMap[rawPart] ?? rawPart
            if let expanded = compoundSplitMap[mapped] {
                for sub in expanded {
                    tokens.insert(tokenSynonymMap[sub] ?? sub)
                }
            } else {
                tokens.insert(mapped)
            }
        }
        return tokens
    }

    private static func extractTypeCodes(from tokens: Set<String>) -> Set<String> {
        Set(tokens.filter { token in
            guard token.utf8.contains(where: { $0 >= 48 && $0 <= 57 }) else { return false }
            let nsRange = NSRange(token.startIndex..<token.endIndex, in: token)
            return flourTypeCodeRegex.firstMatch(in: token, options: [], range: nsRange) != nil
        })
    }

    /// Normalizes a product-specific source URL (ignoring scheme, `www.`, query params, fragments,
    /// and trailing slashes). Returns `nil` for mill homepages, shallow index paths, or opaque
    /// grounding redirect URLs so distinct flours from the same mill homepage are never merged.
    public static func canonicalProductURLKey(_ raw: String?) -> String? {
        guard let cleaned = DiscoveredFlourCandidate.validatedWebURLString(raw),
              let components = URLComponents(string: cleaned),
              let rawHost = components.host?.lowercased(), !rawHost.isEmpty else {
            return nil
        }
        if rawHost.contains("vertexaisearch.cloud.google.com") || rawHost.contains("google.com") {
            return nil
        }
        let host = rawHost.hasPrefix("www.") ? String(rawHost.dropFirst(4)) : rawHost
        let pathSegments = components.path
            .split(separator: "/")
            .map { $0.lowercased() }
            .filter { !$0.isEmpty }
        guard !pathSegments.isEmpty else { return nil }
        let genericRoots: Set<String> = [
            "en", "nl", "de", "fr", "it", "es", "home", "index", "index.html", "index.php",
            "products", "producten", "produits", "produkte", "prodotti",
            "flours", "meel", "bloem", "farines", "mehle", "farine", "assortiment", "shop", "winkel"
        ]
        if pathSegments.count == 1 && genericRoots.contains(pathSegments[0]) {
            return nil
        }
        return "\(host)/\(pathSegments.joined(separator: "/"))"
    }

    /// True ONLY when one side explicitly denotes sifted white flour (`bloem`) and the other
    /// explicitly denotes unbolted/whole meal (`meel`, `volkoren`, or `.wholeWheat`).
    /// Omitting the generic noun (e.g. "Frans type 65" vs "Franse tarwebloem type 65") is NOT a conflict.
    private static func hasSiftedVsWholeConflict(
        tokensA: Set<String>,
        grainA: FlourGrainType,
        tokensB: Set<String>,
        grainB: FlourGrainType
    ) -> Bool {
        let explicitSiftedA = tokensA.contains("bloem")
        let explicitSiftedB = tokensB.contains("bloem")
        let explicitWholeA = tokensA.contains("meel") || tokensA.contains("volkoren") || grainA == .wholeWheat
        let explicitWholeB = tokensB.contains("meel") || tokensB.contains("volkoren") || grainB == .wholeWheat
        return (explicitSiftedA && explicitWholeB) || (explicitSiftedB && explicitWholeA)
    }

    /// True when populated technical specs on two same-brand flours are mutually consistent
    /// (and at least one shared numeric spec actively corroborates the match).
    private static func specsCorroborateSameFlour(
        proteinA: Double?,
        proteinB: Double?,
        ashA: Double?,
        ashB: Double?,
        wValueA: Int?,
        wValueB: Int?,
        millingA: FlourMillingMethod,
        millingB: FlourMillingMethod
    ) -> Bool {
        if millingA != .unspecified && millingB != .unspecified && millingA != millingB {
            return false
        }
        var corroboratingMetrics = 0
        if let pA = proteinA, let pB = proteinB {
            if abs(pA - pB) > 0.35 { return false }
            corroboratingMetrics += 1
        }
        if let aA = ashA, let aB = ashB {
            if abs(aA - aB) > 0.05 { return false }
            corroboratingMetrics += 1
        }
        if let wA = wValueA, let wB = wValueB {
            if abs(wA - wB) > 15 { return false }
            corroboratingMetrics += 1
        }
        return corroboratingMetrics > 0
    }

    /// Semantic duplicate comparison between two flours (handles reversed word order, Dutch/European
    /// inflections & compound words, European type-code notations like `Type 65` == `T65`, omitted
    /// generic flour words like `Frans type 65` == `Franse tarwebloem type 65`, organic synonyms,
    /// product-page URL equality, and optional parenthetical subtitles while preserving genuinely
    /// distinct variants like organic vs. conventional, sifted vs. wholemeal, or red vs. black emmer).
    public static func areLikelySameFlour(
        brandA: String,
        nameA: String,
        grainA: FlourGrainType,
        organicA: Bool,
        brandB: String,
        nameB: String,
        grainB: FlourGrainType,
        organicB: Bool,
        classificationA: String = "",
        classificationB: String = "",
        sourceURLA: String? = nil,
        sourceURLB: String? = nil,
        proteinA: Double? = nil,
        proteinB: Double? = nil,
        ashA: Double? = nil,
        ashB: Double? = nil,
        wValueA: Int? = nil,
        wValueB: Int? = nil,
        millingA: FlourMillingMethod = .unspecified,
        millingB: FlourMillingMethod = .unspecified
    ) -> Bool {
        guard brandsMatch(brandA, brandB) else { return false }

        // Tokenize names & classifications and never merge organic with non-organic
        let tokensFullA = canonicalNameTokens(nameA)
        let tokensFullB = canonicalNameTokens(nameB)
        let classTokensA = canonicalNameTokens(classificationA)
        let classTokensB = canonicalNameTokens(classificationB)
        let effectiveOrganicA = organicA || tokensFullA.contains("bio") || classTokensA.contains("bio")
        let effectiveOrganicB = organicB || tokensFullB.contains("bio") || classTokensB.contains("bio")
        if effectiveOrganicA != effectiveOrganicB { return false }

        // Exact normalized name match (same brand & same organic status)
        let normA = normalizeIdentity(nameA)
        let normB = normalizeIdentity(nameB)
        if normA == normB { return true }

        // Never merge distinct extraction/type codes (e.g., T55 vs T65 vs T80 vs T85 vs T150, Type 550 vs Type 1050)
        let nameCodesA = extractTypeCodes(from: tokensFullA)
        let nameCodesB = extractTypeCodes(from: tokensFullB)
        if !nameCodesA.isEmpty && !nameCodesB.isEmpty && nameCodesA != nameCodesB {
            return false
        }
        let allCodesA = nameCodesA.union(extractTypeCodes(from: classTokensA))
        let allCodesB = nameCodesB.union(extractTypeCodes(from: classTokensB))
        if !allCodesA.isEmpty && !allCodesB.isEmpty && allCodesA != allCodesB {
            return false
        }

        let siftedWholeConflict = hasSiftedVsWholeConflict(
            tokensA: tokensFullA, grainA: grainA,
            tokensB: tokensFullB, grainB: grainB
        )

        // Exact product-page source URL match (same brand, same organic, same grain, compatible type codes & form)
        if !siftedWholeConflict && grainA == grainB,
           let urlKeyA = canonicalProductURLKey(sourceURLA),
           let urlKeyB = canonicalProductURLKey(sourceURLB),
           urlKeyA == urlKeyB {
            return true
        }

        // Exact canonical token set match (catches "Biologische Speltbloem" == "Speltbloem Biologisch",
        // "Biologisch Volkoren Emmermeel" == "Emmer Volkorenmeel Biologisch",
        // "Biologische Broodmix Donker Meergranen" == "Broodmix BIO (Donker Meergranen)",
        // "Frans type 65" == "Frans T65")
        if tokensFullA == tokensFullB {
            return true
        }

        // Compare base names when only ONE side has a parenthetical subtitle
        // (catches "Italiaanse Bloem Tipo 00" == "Italiaanse Bloem Tipo 00 (Farina Speciale)",
        // "Frans type 65" == "Franse tarwebloem type 65 (Label Rouge)",
        // while keeping "Slaege Volkoren Emmermeel (Zwarte Emmertarwe)" != "(Rode Emmertarwe)"!)
        let splitA = splitParenthetical(nameA)
        let splitB = splitParenthetical(nameB)
        let hasParenA = splitA.parenthetical != nil
        let hasParenB = splitB.parenthetical != nil

        if hasParenA != hasParenB {
            let baseTokensA = canonicalNameTokens(splitA.base)
            let baseTokensB = canonicalNameTokens(splitB.base)
            if baseTokensA == baseTokensB {
                return true
            }
            // Allow matching base when difference is only generic flour/grain descriptors
            // with no sifted-vs-whole conflict and a non-empty distinctive core
            if grainA == grainB && !hasSiftedVsWholeConflict(
                tokensA: baseTokensA, grainA: grainA,
                tokensB: baseTokensB, grainB: grainB
            ) {
                let augBaseA = baseTokensA.union(allCodesA)
                let augBaseB = baseTokensB.union(allCodesB)
                let coreA = augBaseA.subtracting(genericFlourDescriptors)
                let coreB = augBaseB.subtracting(genericFlourDescriptors)
                if !coreA.isEmpty && coreA == coreB {
                    return true
                }
            }
        }

        // If neither side has conflicting parentheticals, check distinctive core equality ignoring
        // generic flour/grain descriptors ("tarwe", "bloem", "meel", "volkoren", "farine", "flour", "mehl", "bio")
        // whenever there is NO sifted-vs-whole conflict and same grain type.
        // Catches:
        // - "Frans type 65" == "Franse tarwebloem type 65" == "Franse bloem T65"
        // - "Duits type 550" == "Duitse tarwebloem type 550"
        // - "Biologisch Havermeel" == "Volkoren Havermeel Biologisch"
        // - "Gerstemeel" == "Volkoren Gerstemeel"
        // - "Franse tarwebloem" [classification: "Type 65"] == "Frans type 65"
        // Preserves distinctness of:
        // - "Tarwemeel" vs "Volkoren Tarwemeel" (core is empty!)
        // - "Speltbloem" vs "Volkoren Speltmeel" (sifted-vs-whole conflict!)
        // - "L'Émilie T65" vs "Eugène T65" (different distinctive cores!)
        if !(hasParenA && hasParenB) && !siftedWholeConflict && grainA == grainB {
            let augTokensA = tokensFullA.union(allCodesA)
            let augTokensB = tokensFullB.union(allCodesB)
            let coreA = augTokensA.subtracting(genericFlourDescriptors)
            let coreB = augTokensB.subtracting(genericFlourDescriptors)

            if !coreA.isEmpty && coreA == coreB {
                return true
            }

            // Same brand + same explicit type code + identical/consistent specs where the only
            // remaining difference is an implicit nationality descriptor (e.g. "Tarwebloem T65" vs
            // "Franse tarwebloem type 65" from the same mill with identical protein/ash).
            if !allCodesA.isEmpty && allCodesA == allCodesB && !coreA.isEmpty && !coreB.isEmpty {
                let coreDiff = coreA.symmetricDifference(coreB)
                if !coreDiff.isEmpty && coreDiff.isSubset(of: nationalityDescriptors) &&
                    specsCorroborateSameFlour(
                        proteinA: proteinA, proteinB: proteinB,
                        ashA: ashA, ashB: ashB,
                        wValueA: wValueA, wValueB: wValueB,
                        millingA: millingA, millingB: millingB
                    ) {
                    return true
                }
            }
        }

        return false
    }

    /// Finds an existing flour in `database` that semantically matches `candidate`, if any.
    public static func findMatchingExistingFlour(
        for candidate: DiscoveredFlourCandidate,
        in database: [FlourProfile]
    ) -> FlourProfile? {
        database.first { existing in
            areLikelySameFlour(
                brandA: candidate.brand,
                nameA: candidate.name,
                grainA: candidate.grainType,
                organicA: candidate.isOrganic,
                brandB: existing.brand,
                nameB: existing.name,
                grainB: existing.grainType,
                organicB: existing.isOrganic,
                classificationA: candidate.classification,
                classificationB: existing.classification,
                sourceURLA: candidate.sourceURL,
                sourceURLB: existing.sourceURL,
                proteinA: candidate.proteinPercent,
                proteinB: existing.proteinPercent,
                ashA: candidate.ashPercent,
                ashB: existing.ashPercent,
                wValueA: candidate.wValue,
                wValueB: existing.wValue,
                millingA: candidate.millingMethod,
                millingB: existing.millingMethod
            )
        }
    }

    /// Returns true when a discovered candidate matches a flour already present in `database`.
    public static func matchesExistingFlour(
        _ candidate: DiscoveredFlourCandidate,
        in database: [FlourProfile]
    ) -> Bool {
        findMatchingExistingFlour(for: candidate, in: database) != nil
    }

    /// Finds duplicate pairs already stored in a database, returning `(keep, duplicate)` pairs.
    /// Prefers keeping entries with more populated technical specs (or built-in IDs on ties).
    public static func findDuplicateFlours(in database: [FlourProfile]) -> [(keep: FlourProfile, duplicate: FlourProfile)] {
        var kept: [FlourProfile] = []
        var duplicates: [(keep: FlourProfile, duplicate: FlourProfile)] = []

        // Sort so built-ins and richer entries are evaluated consistently, keeping the better-documented record
        let prioritized = database.sorted { lhs, rhs in
            let lScore = specRichnessScore(lhs)
            let rScore = specRichnessScore(rhs)
            if lScore != rScore { return lScore > rScore }
            if lhs.isBuiltIn != rhs.isBuiltIn { return lhs.isBuiltIn }
            return lhs.id < rhs.id
        }

        for flour in prioritized {
            if let existing = kept.first(where: {
                areLikelySameFlour(
                    brandA: flour.brand,
                    nameA: flour.name,
                    grainA: flour.grainType,
                    organicA: flour.isOrganic,
                    brandB: $0.brand,
                    nameB: $0.name,
                    grainB: $0.grainType,
                    organicB: $0.isOrganic,
                    classificationA: flour.classification,
                    classificationB: $0.classification,
                    sourceURLA: flour.sourceURL,
                    sourceURLB: $0.sourceURL,
                    proteinA: flour.proteinPercent,
                    proteinB: $0.proteinPercent,
                    ashA: flour.ashPercent,
                    ashB: $0.ashPercent,
                    wValueA: flour.wValue,
                    wValueB: $0.wValue,
                    millingA: flour.millingMethod,
                    millingB: $0.millingMethod
                )
            }) {
                duplicates.append((keep: existing, duplicate: flour))
            } else {
                kept.append(flour)
            }
        }

        return duplicates
    }

    private static func specRichnessScore(_ flour: FlourProfile) -> Int {
        var score = 0
        if flour.proteinPercent != nil { score += 3 }
        if flour.wValue != nil { score += 3 }
        if flour.plRatio != nil { score += 2 }
        if flour.ashPercent != nil { score += 2 }
        if flour.waterAbsorptionPercent != nil { score += 2 }
        if flour.fallingNumberSeconds != nil { score += 2 }
        if flour.extractionRatePercent != nil { score += 1 }
        if !flour.recommendedUses.isEmpty { score += 1 }
        if !flour.notes.isEmpty { score += 1 }
        if flour.resolvedSourceURL != nil { score += 1 }
        // Slight penalty for informal approximate type codes like "(~Type 630)" in classification
        if flour.classification.contains("(~") { score -= 3 }
        return score
    }

    /// Fast, zero-latency deterministic filter that flags products unmistakably unsuited for bread baking
    /// (cake/pastry flours, pancake/waffle/cookie/dessert mixes, self-raising flour, breadcrumbs, starches,
    /// pasta-only/gnocchi/polenta flours, and nut/legume/rice flours) across EN/NL/DE/FR/IT.
    public static func isClearlyNonBreadFlour(_ candidate: DiscoveredFlourCandidate) -> Bool {
        let nameNorm = normalizeIdentity("\(candidate.name) \(candidate.classification)")
        let nameTokens = Set(nameNorm.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
        let usesNorm = normalizeIdentity(candidate.recommendedUses)
        let usesTokens = Set(usesNorm.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })

        // Unconditional non-bread products (even if substring resembles a bread word, e.g. "paneermeel" contains "pane", "breadcrumb" contains "bread")
        let unconditionalNonBreadKeywords = [
            "paneermeel", "breadcrumb", "bread crumb", "pannenkoek", "pancake", "poffertjes",
            "oliebol", "cakemix", "cake mix", "taartmix", "appeltaart", "brownie", "muffin", "cupcake",
            "speculaas", "kruidnoten", "pepernoten", "wafel", "waffle", "crepe",
            "zelfrijzend", "self-raising", "self raising", "self-rising", "self rising",
            "maizena", "cornstarch", "corn starch", "zetmeel", "tapioca", "arrowroot",
            "amandelmeel", "almond flour", "kokosmeel", "coconut flour",
            "kikkererwten", "chickpea flour", "besan", "rijstmeel", "rice flour",
            "polenta", "gnocchi", "tempura", "frituur"
        ]
        if unconditionalNonBreadKeywords.contains(where: { nameNorm.contains($0) }) {
            return true
        }

        // Never falsely discard explicitly bread-designated products
        let explicitBreadSubstringMarkers = [
            "brood", "bread", "sourdough", "zuurdesem", "baguette", "ciabatta", "focaccia",
            "pizza", "levain", "panettone", "brioche"
        ]
        let explicitBreadTokenMarkers: Set<String> = ["pain", "pains", "pane", "brot", "broten"]
        let hasExplicitBreadName = explicitBreadSubstringMarkers.contains { nameNorm.contains($0) }
            || !nameTokens.isDisjoint(with: explicitBreadTokenMarkers)

        // Pastry / cake / cookie / pasta-only products
        let pastryNonBreadNameKeywords = [
            "koekjes", "cookie", "biscuit", "biscotti", "cake flour", "cakebloem", "cakemeel",
            "taartmeel", "banketbloem", "zeeuwse bloem", "gebak",
            "patissier", "patissiere", "pasticceria", "dolci", "kuchenmehl", "keks", "pfannkuchen",
            "pasta fresca", "per pasta", "pastameel"
        ]
        if !hasExplicitBreadName && pastryNonBreadNameKeywords.contains(where: { nameNorm.contains($0) }) {
            return true
        }

        // Catch weak pastry-only French T45 / German Type 405 explicitly marketed ONLY for cakes/pastry with zero bread uses
        let hasBreadUse = explicitBreadSubstringMarkers.contains { usesNorm.contains($0) }
            || !usesTokens.isDisjoint(with: explicitBreadTokenMarkers)
            || usesNorm.contains("roll") || usesNorm.contains("bun") || usesNorm.contains("loaf") || usesNorm.contains("loaves")

        let isPastryTypeCode = (nameNorm.contains("t45") || nameNorm.contains("type 405") || nameNorm.contains("type405")) && !hasExplicitBreadName
        if isPastryTypeCode && !usesNorm.isEmpty {
            let pastryUseMarkers = ["cake", "pastry", "cookie", "biscuit", "tart", "patisserie", "kuchen", "gebak", "taart", "pancake"]
            let hasPastryUse = pastryUseMarkers.contains { usesNorm.contains($0) }
            if hasPastryUse && !hasBreadUse {
                return true
            }
        }

        // Low-protein pure pastry/cake flours whose recommended uses mention ONLY pastry/cakes/cookies/pancakes and NO bread
        if !hasExplicitBreadName && !usesNorm.isEmpty && !hasBreadUse {
            let nonBreadOnlyUses = [
                "pancake", "pannenkoek", "waffle", "cake", "cookie", "biscuit", "pastry",
                "tart", "pie crust", "brownie", "muffin", "gnocchi", "pasta", "polenta",
                "frying", "batter", "thickening", "sauce", "coating"
            ]
            if nonBreadOnlyUses.contains(where: { usesNorm.contains($0) }) {
                return true
            }
        }

        return false
    }

    /// Derives exact statutory Ash % ONLY from explicit, legally defined European flour type codes
    /// (French `T45`–`T170`, German/Austrian DIN `Type 405`–`Type 1740` / `W480`–`W1600` / `R500`–`R960`,
    /// Italian `Tipo 00` / `Tipo 0` / `Tipo 1` / `Tipo 2`). Never guesses for unlabeled flours.
    public static func statutoryAshPercent(
        name: String,
        classification: String,
        country: String
    ) -> Double? {
        let haystack = normalizeIdentity("\(classification) \(name)")

        // 1. German / Austrian DIN 10355 & Lebensmittelbuch 3–4 digit type codes (mg ash per 100g dry matter)
        let germanAustrianMap: [(pattern: String, ash: Double)] = [
            (#"\b(?:type|typ)\s*1740\b"#, 1.74),
            (#"\b(?:type|typ|w)\s*1600\b"#, 1.60),
            (#"\b(?:type|typ)\s*1370\b"#, 1.37),
            (#"\b(?:type|typ)\s*1150\b"#, 1.15),
            (#"\b(?:type|typ)\s*1050\b"#, 1.05),
            (#"\b(?:type|typ)\s*997\b"#, 1.00),
            (#"\b(?:type|typ|r)\s*960\b"#, 0.96),
            (#"\b(?:type|typ)\s*812\b"#, 0.81),
            (#"\b(?:type|typ|w)\s*700\b"#, 0.70),
            (#"\b(?:type|typ)\s*630\b"#, 0.63),
            (#"\b(?:type|typ)\s*610\b"#, 0.61),
            (#"\b(?:type|typ)\s*550\b"#, 0.55),
            (#"\b(?:type|typ|r)\s*500\b"#, 0.50),
            (#"\b(?:type|typ|w)\s*480\b"#, 0.48),
            (#"\b(?:type|typ)\s*405\b"#, 0.41)
        ]
        for entry in germanAustrianMap {
            if haystack.range(of: entry.pattern, options: .regularExpression) != nil {
                return entry.ash
            }
        }

        // 2. French statutory T-codes (AFNOR / French decree: T45..T170 = ash % * 100)
        let frenchMap: [(pattern: String, ash: Double)] = [
            (#"\b(?:t|type\s*)170\b"#, 1.70),
            (#"\b(?:t|type\s*)150\b"#, 1.50),
            (#"\b(?:t|type\s*)130\b"#, 1.30),
            (#"\b(?:t|type\s*)110\b"#, 1.10),
            (#"\b(?:t|type\s*)85\b"#, 0.85),
            (#"\b(?:t|type\s*)80\b"#, 0.80),
            (#"\b(?:t|type\s*)65\b"#, 0.65),
            (#"\b(?:t|type\s*)55\b"#, 0.55),
            (#"\b(?:t|type\s*)45\b"#, 0.45)
        ]
        for entry in frenchMap {
            if haystack.range(of: entry.pattern, options: .regularExpression) != nil {
                return entry.ash
            }
        }

        // 3. Italian statutory Tipo limits (D.P.R. 187/2001)
        let italianMap: [(pattern: String, ash: Double)] = [
            (#"\btipo\s*00\b"#, 0.55),
            (#"\btipo\s*0\b"#, 0.65),
            (#"\btipo\s*1\b"#, 0.80),
            (#"\btipo\s*2\b"#, 0.95)
        ]
        for entry in italianMap {
            if haystack.range(of: entry.pattern, options: .regularExpression) != nil {
                return entry.ash
            }
        }

        return nil
    }

    /// Derives 100% extraction rate ONLY for explicitly whole-grain flours (Volkoren / Wholemeal /
    /// Vollkorn / Intégrale / T150 / T170). Returns `nil` for sifted or bolted flours.
    public static func definitionalExtractionRate(
        name: String,
        classification: String,
        grainType: FlourGrainType
    ) -> Double? {
        if grainType == .wholeWheat {
            return 100.0
        }
        let haystack = normalizeIdentity("\(classification) \(name)")
        let wholeMarkers = [
            "volkoren", "wholemeal", "whole meal", "whole wheat", "wholewheat", "wholegrain", "whole grain",
            "vollkorn", "integrale", "integral", "100%"
        ]
        if wholeMarkers.contains(where: { haystack.contains($0) }) {
            return 100.0
        }
        if haystack.range(of: #"\b(?:t|type\s*)(?:150|170)\b"#, options: .regularExpression) != nil {
            return 100.0
        }
        return nil
    }

    /// Resolves the best grounded source URL for a discovered flour candidate:
    /// prefers the candidate's own valid `sourceURL`, and otherwise picks the best-matching
    /// `WebCitation` returned by Google Search grounding.
    public static func resolveGroundedSourceURL(
        for candidate: DiscoveredFlourCandidate,
        citations: [WebCitation]
    ) -> String? {
        if let explicit = DiscoveredFlourCandidate.validatedWebURLString(candidate.sourceURL) {
            return explicit
        }

        let validCitations = citations.compactMap { cite -> (cite: WebCitation, url: String)? in
            guard let clean = DiscoveredFlourCandidate.validatedWebURLString(cite.url) else { return nil }
            return (cite, clean)
        }
        guard !validCitations.isEmpty else { return nil }

        let brandTokens = canonicalBrandTokens(candidate.brand)
        let nameTokens = canonicalNameTokens(candidate.name).filter { $0.count >= 3 }

        var bestURL = validCitations[0].url
        var bestScore = -1

        for entry in validCitations {
            let haystack = normalizeIdentity("\(entry.cite.title) \(entry.url)")
            var score = 0
            for token in nameTokens where haystack.contains(token) {
                score += 3
            }
            for token in brandTokens where haystack.contains(token) {
                score += 2
            }
            // Prefer direct non-redirect URLs over opaque grounding redirects on ties
            if !entry.url.contains("vertexaisearch.cloud.google.com/grounding-api-redirect") {
                score += 1
            }
            if score > bestScore {
                bestScore = score
                bestURL = entry.url
            }
        }
        return bestURL
    }

    /// Selects ALL existing flours relevant to the user's query (and any discovered candidate brands),
    /// with no low 80-item truncation that would drop older built-in flours of a large mill, so Gemini
    /// never wastes its 12-flour budget on duplicates.
    public static func relevantExistingFlours(
        for query: String,
        candidateBrands: [String] = [],
        in database: [FlourProfile],
        limit: Int = 500
    ) -> [FlourProfile] {
        guard !database.isEmpty else { return [] }

        let nonEmptyCandidateBrands = candidateBrands
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // When candidate brands are known (e.g. Stage 3 audit), ALWAYS prioritize every stored flour
        // from those mills regardless of how the user phrased their search query.
        var orderedMatches: [FlourProfile] = []
        var seenIDs: Set<String> = []

        if !nonEmptyCandidateBrands.isEmpty {
            for flour in database {
                if nonEmptyCandidateBrands.contains(where: { brandsMatch($0, flour.brand) }) {
                    if seenIDs.insert(flour.id).inserted {
                        orderedMatches.append(flour)
                    }
                }
            }
        }

        let stopWords: Set<String> = [
            "all", "the", "and", "for", "from", "with", "flour", "flours", "bread", "baking",
            "mill", "mills", "moulin", "moulins", "molen", "molino", "muhle", "minoterie",
            "meel", "bloem", "farine", "mehl", "farina", "harina", "type", "tipo", "bio",
            "organic", "van", "der", "den", "het", "les", "des", "del", "della", "new",
            "grutterij", "broodmix", "spelt", "tarwe", "rogge", "wheat", "rye"
        ]

        let normalizedQuery = normalizeIdentity(query)
        let tokens = normalizedQuery
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !stopWords.contains($0) }

        if tokens.isEmpty {
            if !orderedMatches.isEmpty {
                return Array(orderedMatches.prefix(limit))
            }
            return Array(database.prefix(limit))
        }

        // Prioritize exact brand/mill matches first (including all built-ins AND custom flours for that mill!)
        let brandMatched = database.filter { flour in
            let brandHaystack = normalizeIdentity(flour.brand)
            let compactBrand = compactBrandIdentifier(flour.brand)
            return tokens.contains { token in
                brandHaystack.contains(token) || compactBrand.contains(token)
            } || brandsMatch(query, flour.brand)
        }
        if !brandMatched.isEmpty {
            for flour in brandMatched where seenIDs.insert(flour.id).inserted {
                orderedMatches.append(flour)
            }
            return Array(orderedMatches.prefix(limit))
        }

        if !orderedMatches.isEmpty {
            return Array(orderedMatches.prefix(limit))
        }

        let broaderMatched = database.filter { flour in
            let haystack = normalizeIdentity("\(flour.brand) \(flour.name) \(flour.country) \(flour.classification)")
            return tokens.contains { haystack.contains($0) }
        }
        if !broaderMatched.isEmpty {
            return Array(broaderMatched.prefix(limit))
        }

        // Zero matches for a specific new-mill query -> return [] instead of dumping the entire database!
        return []
    }

    /// Formats a compact, spec-annotated exclusion block listing flours already in the BakerCalc database.
    public static func formatExistingFloursExclusionSection(
        _ flours: [FlourProfile]
    ) -> String {
        guard !flours.isEmpty else { return "" }
        var lines: [String] = [
            "### Already in BakerCalc Flour Database (\(flours.count) flours — DO NOT RETURN THESE OR REWORDINGS OF THEM; find up to \(maxNewFloursPerSearch) genuinely OTHER flours not yet listed)"
        ]
        // Group compactly by brand so large mills (100+ flours) stay concise and never get truncated
        let grouped = Dictionary(grouping: flours, by: \.brand)
        for brand in grouped.keys.sorted() {
            let names = (grouped[brand] ?? [])
                .map { flour -> String in
                    var meta: [String] = []
                    let cls = flour.classification.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cls.isEmpty && !flour.name.localizedCaseInsensitiveContains(cls) {
                        meta.append(cls)
                    }
                    if flour.isOrganic && !normalizeIdentity(flour.name).contains("bio") && !normalizeIdentity(flour.name).contains("organic") {
                        meta.append("Bio")
                    }
                    if let p = flour.proteinPercent {
                        meta.append(String(format: "%.1f%% prot", p))
                    }
                    if let ash = flour.ashPercent {
                        meta.append(String(format: "%.2f%% ash", ash))
                    }
                    return meta.isEmpty ? flour.name : "\(flour.name) [\(meta.joined(separator: ", "))]"
                }
                .sorted()
            lines.append("- **\(brand):** \(names.joined(separator: "; "))")
        }
        return lines.joined(separator: "\n")
    }

    public static func buildUserPrompt(
        query: String,
        mode: FlourSearchMode = .auto,
        existingBrandHint: String? = nil,
        existingCountryHint: String? = nil,
        existingFlours: [FlourProfile] = [],
        activeBreadStyle: BreadStyleID? = nil
    ) -> String {
        var lines: [String] = [
            "Search the web for official technical baking specifications for the following flour query:",
            "",
            "**Query:** \(query.trimmingCharacters(in: .whitespacesAndNewlines))"
        ]

        if let brand = existingBrandHint?.trimmingCharacters(in: .whitespacesAndNewlines), !brand.isEmpty {
            lines.append("**Brand / Mill Hint:** \(brand)")
        }
        if let country = existingCountryHint?.trimmingCharacters(in: .whitespacesAndNewlines), !country.isEmpty {
            lines.append("**Country Hint:** \(country)")
        }
        if let style = activeBreadStyle {
            let tpl = BreadStyleRegistry.template(for: style)
            let profile = BreadStyleAIProfileRegistry.profile(for: style)
            lines.append("**Active BakerCalc Bread Style:** \(tpl.displayName) — include flours well-suited to this style (e.g., \(profile.flourSearchStyleHint)).")
        }

        lines.append("")
        lines.append("**Scope:** \(mode.promptGuidance)")

        if mode != .singleFlour {
            let brandHints = existingBrandHint.map { [$0] } ?? []
            let excluded = relevantExistingFlours(for: query, candidateBrands: brandHints, in: existingFlours)
            if !excluded.isEmpty {
                lines.append("")
                lines.append(formatExistingFloursExclusionSection(excluded))
            }
        }

        lines.append("")
        lines.append("Return verified technical properties as JSON matching the required schema. Leave any unpublished numeric field as `null` rather than guessing.")
        return lines.joined(separator: "\n")
    }

    /// Fallback prompt directive used only if the API rejects combining `google_search` with `response_format` schema.
    public static let jsonOnlyFallbackReminder: String = """
    Respond strictly with a single JSON object containing `"summary"` (string), `"has_more_new_flours"` (boolean — true if more than 12 distinct new flours were found), `"additional_new_flours_count"` (integer or null), and `"flours"` (array of up to 12 flour objects with keys: `brand`, `name`, `country`, `classification`, `grain_type`, `milling_method`, `protein_percent`, `ash_percent`, `w_value`, `pl_ratio`, `water_absorption_percent`, `falling_number_seconds`, `extraction_rate_percent`, `is_organic`, `recommended_uses`, `notes`, `source_note`, `source_url`). Output valid JSON only.
    """

    /// Fast zero-token local classifier for unambiguous `.auto` queries so Stage 0 Decision 2
    /// is only invoked when the query's scope is genuinely ambiguous.
    public static func classifyScopeLocally(_ query: String) -> FlourSearchMode? {
        let norm = normalizeIdentity(query)
        guard !norm.isEmpty else { return nil }

        // Explicit multi-product / mill-lineup markers
        let lineupMarkers = [
            "flours", "lineup", "line-up", "range", "catalog", "catalogue", "assortiment",
            "meelsoorten", "mehle", "farines", "products", "all "
        ]
        if lineupMarkers.contains(where: { norm.contains($0) }) || norm.contains(" & ") || norm.contains(" and ") {
            return .millLineup
        }

        // Single explicit European type code (without lineup words or multiple distinct codes) -> single flour
        let canonical = canonicalizeTypeCodesInText(norm)
        let tokens = canonical.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        let typeCodes = extractTypeCodes(from: Set(tokens))
        if typeCodes.count == 1 && tokens.count >= 2 {
            return .singleFlour
        }
        if typeCodes.count >= 2 {
            return .millLineup
        }

        return nil
    }

    /// True when a candidate is unmistakably a bread-baking or bread-blending flour,
    /// allowing Stage 3 Decision 2 to skip redundant `bread_idx` questions.
    public static func isClearlyBreadFlour(_ candidate: DiscoveredFlourCandidate) -> Bool {
        guard !isClearlyNonBreadFlour(candidate) else { return false }
        let nameNorm = normalizeIdentity("\(candidate.name) \(candidate.classification)")
        let usesNorm = normalizeIdentity(candidate.recommendedUses)

        // If uses mention pastry/cake without bread, let Decision 2 inspect it
        let pastryHints = ["cake", "pastry", "cookie", "biscuit", "tart", "patisserie", "sponge", "shortcrust", "pancake"]
        let breadHints = ["bread", "brood", "sourdough", "zuurdesem", "baguette", "ciabatta", "focaccia", "pizza", "pain", "pane", "brot", "loaf", "loaves", "roll"]
        let hasPastryUse = pastryHints.contains { usesNorm.contains($0) }
        let hasBreadUse = breadHints.contains { usesNorm.contains($0) }
        if hasPastryUse && !hasBreadUse {
            return false
        }

        // Dedicated artisan bread-blending grains
        switch candidate.grainType {
        case .rye, .spelt, .emmer, .einkorn, .wholeWheat, .heritageWheat:
            return true
        default:
            break
        }

        // Explicit bread flour markers or statutory bread type codes (excluding pastry T45 / Type 405)
        let canonical = canonicalizeTypeCodesInText(nameNorm)
        let tokens = Set(canonical.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty })
        let breadTypeCodes: Set<String> = [
            "t55", "t65", "t80", "t85", "t110", "t130", "t150", "t170",
            "type550", "type630", "type812", "type1050", "type1150", "type1370", "type1600",
            "tipo0", "tipo1", "tipo2", "w700", "w1600", "r960"
        ]
        if !tokens.isDisjoint(with: breadTypeCodes) {
            return true
        }
        if breadHints.contains(where: { nameNorm.contains($0) }) || nameNorm.contains("patentbloem") || nameNorm.contains("manitoba") || nameNorm.contains("volkoren") || nameNorm.contains("wholemeal") {
            return true
        }
        return hasBreadUse && (candidate.proteinPercent ?? 0) >= 10.5
    }

    /// True when Chopin Alveograph W is physically unmeasurable for this grain (100% rye, whole wheat, non-wheat),
    /// enabling deterministic zero-token W stripping before Stage 3.
    public static func hasUnmeasurableWValue(_ candidate: DiscoveredFlourCandidate) -> Bool {
        switch candidate.grainType {
        case .rye, .wholeWheat, .other:
            return true
        default:
            let norm = normalizeIdentity("\(candidate.name) \(candidate.classification)")
            return norm.contains("100% rye") || norm.contains("100% rogge") || norm.contains("buckwheat") || norm.contains("boekweit") || norm.contains("oat") || norm.contains("haver")
        }
    }

    /// Heuristic determining whether Stage 2 benefits from running additional Google Search lookups
    /// or can verify & structure Stage 1's dossier directly without extra search queries.
    public static func dossierNeedsFollowUpSearch(_ dossier: String, resolvedMode: FlourSearchMode) -> Bool {
        let trimmed = dossier.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.count < 180 { return true }
        let lower = trimmed.lowercased()
        let missingMarkers = ["not found", "missing", "unverified", "couldn't find", "no spec"]
        if missingMarkers.contains(where: { lower.contains($0) }) {
            return true
        }
        // If Stage 1 produced no protein figures at all, allow follow-up search
        if !lower.contains("protein") && !lower.contains("eiwit") && !lower.contains("%") {
            return true
        }
        return false
    }

    /// Direct single-call system instruction for `.singleFlour` / Editor Auto-Fill lookups:
    /// combines Google Search + URL Context spec reading with strict schema-enforced JSON output in one pass.
    public static let singleFlourSystemInstruction: String = """
    You are a milling-technology researcher extracting verified technical flour specifications for BakerCalc.
    1. Use Google Search first (native terms: `fiche technique`, `scheda tecnica`, `Spezifikation`, `W`, `P/L`, `ash`, `Fallzahl`, `wateropname`). Invoke URL Context on AT MOST 1 official mill/retailer spec page ONLY when search snippets lack Protein %, Ash %, or W.
    2. Extract exact published metrics: Protein % (midpoint if range), Ash % (or exact statutory European type code conversion), Alveograph W & P/L (ONLY if published; null for rye/wholemeal or unpublished), Water Absorption %, Falling Number (s), Extraction % (100 for whole grain), Milling Method, and Organic flag.
    3. Use ONLY the mill's official name and classification code — never invent foreign equivalents in `classification` (put equivalents in `notes`).
    4. Write `summary`, `recommended_uses`, and `notes` in concise original technical wording (never quote marketing copy). Populate `source_url` with the exact grounded `https://` URL.
    5. Return ONLY valid JSON matching the required schema.
    """

    /// Stage 1 system instruction for `gemini-helium` (`google_search` + `url_context`):
    /// actively hunts official mill technical spec sheets for BREAD-BAKING flours and summarizes them concisely.
    public static let researchSystemInstruction: String = """
    You are a milling-technology researcher extracting objective technical flour specifications for BakerCalc (artisan bread baking).

    ### Stage 1 Research Protocol
    1. **Discard Non-Bread Flours Immediately:** Outside Single Flour mode, SKIP non-bread products (cake/pastry flours like *banketbloem*/*Zeeuwse bloem*/*T45 pâtissière*/*pasticceria*/*Kuchenmehl*, self-raising, pancake/waffle/cookie/cake/oliebollen mixes, breadcrumbs, starches, polenta, pasta-only/gnocchi, nut/rice/chickpea flours). Keep bread/pizza/focaccia wheat, T55–T150, Type 550–1600, wholemeal/*volkoren*, rye, spelt, emmer, einkorn, heritage wheat, bread semolina rimacinata, and savory *broodmix*.
    2. **Hunt Official Technical Sheets (Lean URL Budget):** Run targeted Google Search queries first (`fiche technique`, `alvéographe W P/L`, `scheda tecnica`, `Spezifikation`, `Fallzahl`, `taux de cendres`, `wateropname`, `steengemalen`/`sur meule`). Invoke URL Context selectively (AT MOST 2–3 official technical spec sheets or catalog tables) ONLY when snippets omit core numeric specs — skip generic storefront/category pages.
    3. **Capture Metrics:** Protein % (midpoint if range), Ash % (published or statutory EU type code), W & P/L (published wheat only; `n/a` if unpublished/rye/wholemeal), Water Absorption %, Falling Number (s), Extraction % (100% whole grain), Milling Method (`Stone-Milled`/`Roller-Milled`/`Mixed`), Organic flag.
    4. **Accurate Naming & Exclusions:** Keep exact mill name/classification (never invent foreign type codes). Skip all flours in "Already in BakerCalc Flour Database" (including rewordings, `Type 65` vs `T65`, omitted/added generic words, organic synonyms, parentheticals) and gather up to 12 genuinely new bread flours.
    5. **Compact Fact Bullets Only (No Quoting):** Output one compact bullet per flour with discovered metrics, 1 short original technical phrase, and exact source URL. Never quote webpage copy.
    """

    /// Stage 2 system instruction for stateless verification, deduplication & strict JSON structuring.
    public static let verificationSystemInstruction: String = """
    You are a senior milling-data verifier converting Stage 1 research into a verified, deduplicated BakerCalc bread-baking JSON dataset.

    ### Verification Rules
    1. **Bread-Baking Suitability Filter:** Outside Single Flour mode, discard non-bread items (cake/pastry/self-raising/pancake/dessert/pasta-only/polenta/starch/nut flours). Keep bread, pizza/focaccia, wholemeal, rye, spelt, emmer, einkorn, heritage wheat, bread semolina rimacinata, and savory bread mixes.
    2. **Verify Specs:** Populate published Protein %, Ash % (or statutory EU type code), W & P/L (ONLY when verified in Stage 1 or follow-up search; null if unpublished or rye/wholemeal), Absorption %, Falling Number, Extraction % (100 for whole grain), Milling Method, and Organic flag. Keep mill's exact `classification` (no invented foreign equivalents).
    3. **Strict Multilingual Deduplication (Max 12 New):** Exclude any flour listed in "Already in BakerCalc Flour Database" (including word-order, inflection, `Type 65`/`T65`, omitted generic words like `Frans type 65` vs `Franse tarwebloem type 65`, bio synonyms, or parenthetical variants). Set `has_more_new_flours` + `additional_new_flours_count` accurately.
    4. **Concise Original Wording & Grounded URL:** Write `summary`, `recommended_uses`, and `notes` in brief original technical wording (no copied webpage text). Set `source_url` to an exact retrieved `https://` URL or null. Return ONLY valid schema JSON.
    """

    public static func buildResearchUserPrompt(
        query: String,
        resolvedMode: FlourSearchMode,
        existingBrandHint: String? = nil,
        existingCountryHint: String? = nil,
        existingFlours: [FlourProfile] = []
    ) -> String {
        let base = buildUserPrompt(
            query: query,
            mode: resolvedMode,
            existingBrandHint: existingBrandHint,
            existingCountryHint: existingCountryHint,
            existingFlours: existingFlours
        )
        return base.replacingOccurrences(
            of: "Return verified technical properties as JSON matching the required schema. Leave any unpublished numeric field as `null` rather than guessing.",
            with: "Use Google Search and URL Context to inspect the mill/product specs and return ONLY a compact, original-wording factual bullet list of numeric specs and source URLs (do NOT quote or copy webpage text). Mark any unpublished metric as `n/a`."
        )
    }

    /// Concise anti-recitation reminder appended when automatically retrying after a copyright/recitation filter block.
    public static let antiRecitationReminder: String = """
    IMPORTANT: Summarize ONLY bare factual technical measurements (numbers, grain type, milling method, organic flag, and source URL) in concise original technical wording. Do NOT quote, copy, or paraphrase marketing paragraphs or product descriptions from any webpage.
    """

    public static func buildVerificationPrompt(
        query: String,
        resolvedMode: FlourSearchMode,
        inlineResearchDossier: String? = nil,
        citations: [WebCitation] = [],
        existingFlours: [FlourProfile] = []
    ) -> String {
        var sections: [String] = [
            "Audit the Stage 1 extracted flour facts for **\(query)** (Scope: \(resolvedMode.rawValue)) and produce the verified, deduplicated `FlourWebSearchResponse` JSON in concise original technical wording."
        ]

        if resolvedMode != .singleFlour && !existingFlours.isEmpty {
            sections.append(formatExistingFloursExclusionSection(existingFlours))
        }

        if let dossier = inlineResearchDossier?.trimmingCharacters(in: .whitespacesAndNewlines), !dossier.isEmpty {
            sections.append("### Stage 1 Extracted Flour Facts\n\(dossier)")
        }

        if !citations.isEmpty {
            let citeLines = citations.map { "- \($0.title): \($0.url)" }.joined(separator: "\n")
            sections.append("### Retrieved Grounding URLs\n\(citeLines)")
        }

        sections.append("Double-check that no unverified W-values, fabricated foreign type codes, or already-stored database duplicates (including shorter/longer name variants like 'Frans type 65' vs 'Franse tarwebloem type 65' or 'T65' vs 'Type 65') slip through. Write all notes in original concise technical language and output valid JSON matching the required schema.")
        return sections.joined(separator: "\n\n")
    }

    // MARK: - Two-Phase Mill / Brand Lineup Catalog & Targeted Research Helpers

    /// Finds an existing flour in `database` that semantically matches a Phase A `DiscoveredCatalogFlour`.
    public static func findMatchingExistingFlour(
        forCatalogEntry entry: DiscoveredCatalogFlour,
        in database: [FlourProfile]
    ) -> FlourProfile? {
        database.first { existing in
            areLikelySameFlour(
                brandA: entry.brand,
                nameA: entry.name,
                grainA: entry.grainType,
                organicA: entry.isOrganic,
                brandB: existing.brand,
                nameB: existing.name,
                grainB: existing.grainType,
                organicB: existing.isOrganic,
                classificationA: entry.classification,
                classificationB: existing.classification,
                sourceURLA: entry.productURL,
                sourceURLB: existing.sourceURL
            )
        }
    }

    /// True if a Phase A catalog item is unmistakably a non-bread product (cake/pastry/pancake/starch/nut/pasta-only).
    public static func isClearlyNonBreadCatalogFlour(_ entry: DiscoveredCatalogFlour) -> Bool {
        let synthetic = DiscoveredFlourCandidate(
            brand: entry.brand,
            name: entry.name,
            country: "",
            classification: entry.classification,
            grainType: entry.grainType,
            isOrganic: entry.isOrganic,
            recommendedUses: ""
        )
        return isClearlyNonBreadFlour(synthetic)
    }

    /// Deduplicates intra-catalog wording variants using `areLikelySameFlour`, preferring entries
    /// that carry a `productURL` or non-empty `classification`.
    public static func deduplicateCatalogFlours(_ flours: [DiscoveredCatalogFlour]) -> [DiscoveredCatalogFlour] {
        var kept: [DiscoveredCatalogFlour] = []
        for entry in flours {
            if let existingIdx = kept.firstIndex(where: { prior in
                areLikelySameFlour(
                    brandA: entry.brand,
                    nameA: entry.name,
                    grainA: entry.grainType,
                    organicA: entry.isOrganic,
                    brandB: prior.brand,
                    nameB: prior.name,
                    grainB: prior.grainType,
                    organicB: prior.isOrganic,
                    classificationA: entry.classification,
                    classificationB: prior.classification,
                    sourceURLA: entry.productURL,
                    sourceURLB: prior.productURL
                )
            }) {
                let prior = kept[existingIdx]
                let entryRichness = (entry.productURL != nil ? 2 : 0) + (entry.classification.isEmpty ? 0 : 1)
                let priorRichness = (prior.productURL != nil ? 2 : 0) + (prior.classification.isEmpty ? 0 : 1)
                if entryRichness > priorRichness {
                    kept[existingIdx] = entry
                }
            } else {
                kept.append(entry)
            }
        }
        return kept
    }

    /// True when a researched `DiscoveredFlourCandidate` corresponds to a user-selected `DiscoveredCatalogFlour`.
    public static func candidateMatchesCatalogSelection(
        _ candidate: DiscoveredFlourCandidate,
        selected: DiscoveredCatalogFlour
    ) -> Bool {
        if areLikelySameFlour(
            brandA: candidate.brand,
            nameA: candidate.name,
            grainA: candidate.grainType,
            organicA: candidate.isOrganic,
            brandB: selected.brand,
            nameB: selected.name,
            grainB: selected.grainType,
            organicB: selected.isOrganic,
            classificationA: candidate.classification,
            classificationB: selected.classification,
            sourceURLA: candidate.sourceURL,
            sourceURLB: selected.productURL
        ) {
            return true
        }
        // Fallback: same brand (or empty selected brand) + strong token overlap (handles minor grain-type reclassification during deep research)
        let brandsOK = selected.brand.isEmpty || brandsMatch(candidate.brand, selected.brand)
        guard brandsOK else { return false }
        let cTokens = canonicalNameTokens(candidate.name)
        let sTokens = canonicalNameTokens(selected.name)
        guard !cTokens.isEmpty && !sTokens.isEmpty else { return false }
        if cTokens == sTokens { return true }
        let overlap = cTokens.intersection(sTokens).count
        let minSize = min(cTokens.count, sTokens.count)
        return minSize >= 2 && overlap == minSize
    }

    /// Phase A system instruction: discovers the complete bread-baking lineup of a mill/brand
    /// using lightweight product identity fields only (no deep spec-sheet hunting yet).
    public static let catalogDiscoverySystemInstruction: String = """
    You are a milling-technology researcher compiling a COMPLETE catalog of bread-baking flour product names for a requested mill or brand in BakerCalc.

    ### Phase A Catalog Discovery Rules
    1. **Complete Bread-Baking Lineup (No 12-Item Cap):** List EVERY distinct bread-baking flour product offered by this mill/brand (artisan bread wheat, strong/high-protein wheat, Tipo 00/0/1/2 for bread/pizza/focaccia, T55–T170, Type 550–1740, wholemeal/*volkoren*, rye/*rogge*, spelt/*dinkel*, emmer, einkorn, Khorasan/heritage wheat, semolina rimacinata for bread, and savory bread mixes / *broodmix*). Do NOT stop at 12 — list the full bread assortment (e.g., 20, 40, 80+ flours if the mill sells them).
    2. **Discard Non-Bread Products Early:** Strictly EXCLUDE cake/pastry flours (*banketbloem*, *Zeeuwse bloem*, *taartmeel*, *T45 pâtissière*, *pasticceria*, *Kuchenmehl*, cake flour), self-raising flours (*zelfrijzend bakmeel*), pancake/waffle/crepe/oliebollen/cookie/brownie/cake mixes, breadcrumbs (*paneermeel*), starches (*maizena*, potato/tapioca starch), polenta, pasta-only/gnocchi flours, and non-bread nut/coconut/chickpea/rice flours.
    3. **Lightweight Identity ONLY (Fast Scan):** Use Google Search and AT MOST 2–3 official mill catalog/assortment overview pages via URL Context to gather product names, official classifications, grain types, organic flags, and (only when directly encountered) exact `https://` `product_url`s. Do NOT open individual product pages to hunt protein %, W-values, P/L, or ash % in this phase.
    4. **Exact Official Names & Organic Distinctions:** Use ONLY the mill's exact product name and official classification code (never invent foreign type codes). List Organic/Bio and Conventional versions as separate items when the mill offers both.
    5. **Include the Mill's Full Bread Lineup:** Do not omit flours the baker might already own — list all bread-baking flours from the mill (unless an explicit "Already Listed Catalog Names" exclusion list is provided for a follow-up scan).
    6. Set `"has_more_in_catalog": true` ONLY if the mill genuinely has additional bread flours beyond those returned here; otherwise `false`.
    7. Return ONLY valid JSON matching the required schema.
    """

    public static let catalogJsonFallbackReminder: String = """
    Respond strictly with a single JSON object containing `"mill_name"` (string), `"country"` (string), `"summary"` (string), `"has_more_in_catalog"` (boolean), and `"flours"` (array of objects with keys: `name`, `classification`, `grain_type`, `is_organic`, `product_url`). Output valid JSON only.
    """

    public static func buildCatalogDiscoveryUserPrompt(
        query: String,
        existingBrandHint: String? = nil,
        existingCountryHint: String? = nil,
        excludingCatalogNames: [String] = []
    ) -> String {
        var lines: [String] = [
            "Compile the complete list of bread-baking flour product names for the following mill or brand:",
            "",
            "**Query:** \(query.trimmingCharacters(in: .whitespacesAndNewlines))"
        ]
        if let brand = existingBrandHint?.trimmingCharacters(in: .whitespacesAndNewlines), !brand.isEmpty {
            lines.append("**Brand / Mill Hint:** \(brand)")
        }
        if let country = existingCountryHint?.trimmingCharacters(in: .whitespacesAndNewlines), !country.isEmpty {
            lines.append("**Country Hint:** \(country)")
        }
        if !excludingCatalogNames.isEmpty {
            let formatted = excludingCatalogNames.map { "- \($0)" }.joined(separator: "\n")
            lines.append("")
            lines.append("### Already Listed Catalog Names (\(excludingCatalogNames.count) — return ONLY additional bread flours NOT already listed below)")
            lines.append(formatted)
        }
        lines.append("")
        lines.append("Return ONLY valid JSON matching the catalog schema (lightweight identity fields only; no deep spec-sheet hunting).")
        return lines.joined(separator: "\n")
    }

    /// Formats the user's explicit Phase B selection list for Phase C targeted deep research & verification.
    public static func formatSelectedCatalogFloursSection(_ selectedFlours: [DiscoveredCatalogFlour]) -> String {
        var lines: [String] = [
            "### Selected Flours to Research (\(selectedFlours.count) exact product\(selectedFlours.count == 1 ? "" : "s") — research ONLY these flours)"
        ]
        for (idx, item) in selectedFlours.enumerated() {
            var parts: [String] = []
            let displayBrand = item.brand.isEmpty ? "" : "\(item.brand) — "
            parts.append("\(idx + 1). **\(displayBrand)\(item.name)**")
            if !item.classification.isEmpty {
                parts.append("Classification: \(item.classification)")
            }
            parts.append("Grain: \(item.grainType.rawValue)")
            parts.append(item.isOrganic ? "Organic/Bio" : "Conventional")
            if let url = item.productURL, !url.isEmpty {
                parts.append("Hint URL: \(url)")
            }
            lines.append(parts.joined(separator: " | "))
        }
        return lines.joined(separator: "\n")
    }

    /// Phase C Stage 1 system instruction: deep technical spec-sheet research strictly scoped to user-selected flours.
    public static func targetedResearchSystemInstruction(urlBudget: Int) -> String {
        let clampedBudget = max(1, min(6, urlBudget))
        return """
        You are a milling-technology researcher extracting verified technical flour specifications for BakerCalc.

        ### Targeted Deep Research Protocol
        1. **Research ONLY the Selected Flours:** The user has explicitly chosen the exact flour products listed in the prompt. Research ONLY those listed flours — do NOT invent, substitute, or append other unselected flours from the mill, and do NOT discard any user-selected flour as non-bread.
        2. **Hunt Official Technical Sheets:** Run targeted Google Search queries (`fiche technique`, `alvéographe W P/L`, `scheda tecnica`, `Spezifikation`, `Fallzahl`, `taux de cendres`, `wateropname`, `steengemalen`/`sur meule`) and leverage any provided Hint URLs. Invoke URL Context selectively (AT MOST \(clampedBudget) official technical spec sheets or product pages) when search snippets omit core numeric specs.
        3. **Capture Verified Metrics:** Protein % (midpoint if range), Ash % (published or exact statutory EU type code), Alveograph W & P/L (published wheat only; `n/a` if unpublished/rye/wholemeal), Water Absorption %, Falling Number (s), Extraction % (100% whole grain), Milling Method (`Stone-Milled`/`Roller-Milled`/`Mixed`), and Organic flag matching the requested variant.
        4. **Exact Naming:** Keep the mill's exact product name and official classification code — never fabricate foreign type codes in `classification` (functional equivalents belong only in notes).
        5. **Compact Fact Bullets Only (No Quoting):** Output one compact bullet per selected flour with discovered metrics, 1 short original technical phrase, and exact grounded source URL. Never quote webpage copy.
        """
    }

    /// Phase C Stage 2 system instruction: maps Stage 1 targeted research 1-to-1 onto the selected flours.
    public static let targetedVerificationSystemInstruction: String = """
    You are a senior milling-data verifier converting Stage 1 targeted research into a verified BakerCalc JSON dataset for the user's selected flours.

    ### Targeted Verification Rules
    1. **Strict 1-to-1 Scope:** Output entries ONLY for the flours listed in "Selected Flours to Research". Do NOT add extra unselected flours from the mill, and do NOT discard any user-selected flour as non-bread or already-owned.
    2. **Verify Specs:** Populate published Protein %, Ash % (or exact statutory EU type code), W & P/L (ONLY when verified in Stage 1 or follow-up search; `null` if unpublished or rye/wholemeal), Water Absorption %, Falling Number, Extraction % (100 for whole grain), Milling Method, and Organic flag. Keep the mill's exact `classification` (never invent foreign equivalents).
    3. **Concise Original Wording & Grounded URL:** Write `summary`, `recommended_uses`, and `notes` in brief original technical wording (no copied webpage text). Set `source_url` to an exact retrieved `https://` URL or `null`. Set `"has_more_new_flours": false` and `"additional_new_flours_count": null`. Return ONLY valid schema JSON.
    """

    public static func buildTargetedSingleFlourUserPrompt(
        selected: DiscoveredCatalogFlour,
        millName: String,
        countryHint: String? = nil
    ) -> String {
        let brand = selected.brand.isEmpty ? millName : selected.brand
        var lines: [String] = [
            "Search the web for official technical baking specifications for this exact user-selected flour:",
            "",
            "**Brand / Mill:** \(brand)",
            "**Product Name:** \(selected.name)"
        ]
        if !selected.classification.isEmpty {
            lines.append("**Official Classification:** \(selected.classification)")
        }
        if let country = countryHint?.trimmingCharacters(in: .whitespacesAndNewlines), !country.isEmpty {
            lines.append("**Country:** \(country)")
        }
        lines.append("**Grain Type:** \(selected.grainType.rawValue)")
        lines.append("**Organic / Bio:** \(selected.isOrganic ? "Yes (Organic/Bio)" : "No (Conventional)")")
        if let url = selected.productURL, !url.isEmpty {
            lines.append("**Product Page Hint URL:** \(url)")
        }
        lines.append("")
        lines.append("**Scope:** Return ONLY this single flour product (1 item in the `flours` array) with maximum verified technical detail. Leave unpublished numeric fields as `null` rather than guessing.")
        return lines.joined(separator: "\n")
    }

    public static func buildTargetedResearchUserPrompt(
        originalQuery: String,
        millName: String,
        countryHint: String? = nil,
        selectedFlours: [DiscoveredCatalogFlour]
    ) -> String {
        var lines: [String] = [
            "Research official technical baking specifications for the following user-selected flours from **\(millName.isEmpty ? originalQuery : millName)**:"
        ]
        if let country = countryHint?.trimmingCharacters(in: .whitespacesAndNewlines), !country.isEmpty {
            lines.append("**Country:** \(country)")
        }
        lines.append("")
        lines.append(formatSelectedCatalogFloursSection(selectedFlours))
        lines.append("")
        lines.append("Use Google Search and URL Context to inspect official specs for ONLY the flours listed above and return a compact, original-wording factual bullet list of numeric specs and source URLs (do NOT quote or copy webpage text). Mark any unpublished metric as `n/a`.")
        return lines.joined(separator: "\n")
    }

    public static func buildTargetedVerificationPrompt(
        originalQuery: String,
        millName: String,
        selectedFlours: [DiscoveredCatalogFlour],
        inlineResearchDossier: String?,
        citations: [WebCitation] = []
    ) -> String {
        var sections: [String] = [
            "Audit the Stage 1 extracted flour facts for **\(millName.isEmpty ? originalQuery : millName)** and produce the verified `FlourWebSearchResponse` JSON covering ONLY the user-selected flours below."
        ]
        sections.append(formatSelectedCatalogFloursSection(selectedFlours))
        if let dossier = inlineResearchDossier?.trimmingCharacters(in: .whitespacesAndNewlines), !dossier.isEmpty {
            sections.append("### Stage 1 Extracted Flour Facts\n\(dossier)")
        }
        if !citations.isEmpty {
            let citeLines = citations.map { "- \($0.title): \($0.url)" }.joined(separator: "\n")
            sections.append("### Retrieved Grounding URLs\n\(citeLines)")
        }
        sections.append("Double-check that no unverified W-values or fabricated foreign type codes slip through, and include ONLY the selected flours listed above. Write all notes in original concise technical language and output valid JSON matching the required schema.")
        return sections.joined(separator: "\n\n")
    }
}
