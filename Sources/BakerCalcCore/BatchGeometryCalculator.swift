import Foundation

/// How a bread-style template scales batch size and portioning.
public enum BatchGeometryMode: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case pieceCount = "piece_count"
    case pizzaRound = "pizza_round"
    case pizzaPan = "pizza_pan"
    case focacciaPan = "focaccia_pan"
    case tinVolume = "tin_volume"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .pieceCount: return "Piece Count × Weight"
        case .pizzaRound: return "Round Pizza Balls"
        case .pizzaPan: return "Pan Pizza (L × W)"
        case .focacciaPan: return "Focaccia Pan (Area)"
        case .tinVolume: return "Loaf Tin / Pullman (Volume)"
        }
    }
}

/// Persisted batch geometry & pan/ball sizing specification attached to a recipe or kitchen default.
public struct BatchGeometrySpec: Codable, Equatable, Hashable, Sendable {
    public var mode: BatchGeometryMode
    /// Number of loaves, dough balls, pans, tins, rings, or flatbreads.
    public var unitCount: Int
    /// Target dough weight per piece in grams (used for `.pieceCount` or manual `.pizzaRound` ball weight).
    public var targetPieceWeightGrams: Double?
    /// Round diameter in cm (for `.pizzaRound` or round `.focacciaPan`).
    public var diameterCm: Double?
    /// Pan or tin interior length in cm.
    public var lengthCm: Double?
    /// Pan or tin interior width in cm.
    public var widthCm: Double?
    /// Tin interior height in cm (for `.tinVolume`).
    public var heightCm: Double?
    /// Optional direct tin water volume in cm³ / ml (overrides `lengthCm * widthCm * heightCm` when set).
    public var directVolumeCm3: Double?
    /// True when `.focacciaPan` uses a round pan (`diameterCm`) instead of rectangular (`lengthCm × widthCm`).
    public var isRoundPan: Bool
    /// Area density (`g/cm²`) for pizza/focaccia, or volumetric fill density (`g/cm³`) for loaf tins.
    public var densityFactor: Double?
    /// Optional extra dough percentage for mixing-bowl / bench loss (e.g., 2.0 = +2%).
    public var wasteMarginPercent: Double

    public init(
        mode: BatchGeometryMode = .pieceCount,
        unitCount: Int = 2,
        targetPieceWeightGrams: Double? = nil,
        diameterCm: Double? = nil,
        lengthCm: Double? = nil,
        widthCm: Double? = nil,
        heightCm: Double? = nil,
        directVolumeCm3: Double? = nil,
        isRoundPan: Bool = false,
        densityFactor: Double? = nil,
        wasteMarginPercent: Double = 0.0
    ) {
        self.mode = mode
        self.unitCount = max(1, unitCount)
        self.targetPieceWeightGrams = targetPieceWeightGrams
        self.diameterCm = diameterCm
        self.lengthCm = lengthCm
        self.widthCm = widthCm
        self.heightCm = heightCm
        self.directVolumeCm3 = directVolumeCm3
        self.isRoundPan = isRoundPan
        self.densityFactor = densityFactor
        self.wasteMarginPercent = max(0.0, min(15.0, wasteMarginPercent))
    }

    private enum CodingKeys: String, CodingKey {
        case mode
        case unitCount
        case targetPieceWeightGrams
        case diameterCm
        case lengthCm
        case widthCm
        case heightCm
        case directVolumeCm3
        case isRoundPan
        case densityFactor
        case wasteMarginPercent
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.mode = try c.decodeIfPresent(BatchGeometryMode.self, forKey: .mode) ?? .pieceCount
        self.unitCount = max(1, try c.decodeIfPresent(Int.self, forKey: .unitCount) ?? 1)
        self.targetPieceWeightGrams = try c.decodeIfPresent(Double.self, forKey: .targetPieceWeightGrams)
        self.diameterCm = try c.decodeIfPresent(Double.self, forKey: .diameterCm)
        self.lengthCm = try c.decodeIfPresent(Double.self, forKey: .lengthCm)
        self.widthCm = try c.decodeIfPresent(Double.self, forKey: .widthCm)
        self.heightCm = try c.decodeIfPresent(Double.self, forKey: .heightCm)
        self.directVolumeCm3 = try c.decodeIfPresent(Double.self, forKey: .directVolumeCm3)
        self.isRoundPan = try c.decodeIfPresent(Bool.self, forKey: .isRoundPan) ?? false
        self.densityFactor = try c.decodeIfPresent(Double.self, forKey: .densityFactor)
        self.wasteMarginPercent = max(0.0, min(15.0, try c.decodeIfPresent(Double.self, forKey: .wasteMarginPercent) ?? 0.0))
    }
}

/// Preset thickness / fill-density option for pizza, focaccia, and loaf tins.
public struct GeometryDensityPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let value: Double
    public let unit: String
    public let detail: String

    public init(id: String, label: String, value: Double, unit: String, detail: String) {
        self.id = id
        self.label = label
        self.value = value
        self.unit = unit
        self.detail = detail
    }
}

/// Common pan / tin preset dimensions for 1-click geometry entry.
public struct PanDimensionPreset: Identifiable, Equatable, Sendable {
    public let id: String
    public let label: String
    public let isRound: Bool
    public let diameterCm: Double?
    public let lengthCm: Double?
    public let widthCm: Double?
    public let heightCm: Double?
    public let volumeCm3: Double?

    public init(
        id: String,
        label: String,
        isRound: Bool = false,
        diameterCm: Double? = nil,
        lengthCm: Double? = nil,
        widthCm: Double? = nil,
        heightCm: Double? = nil,
        volumeCm3: Double? = nil
    ) {
        self.id = id
        self.label = label
        self.isRound = isRound
        self.diameterCm = diameterCm
        self.lengthCm = lengthCm
        self.widthCm = widthCm
        self.heightCm = heightCm
        self.volumeCm3 = volumeCm3
    }
}

/// Deterministic bakery pan-area, pizza-diameter, and tin-volume dough-weight calculator.
public enum BatchGeometryCalculator {

    // MARK: - Curated Density & Pan Presets

    public static let pizzaRoundThicknessPresets: [GeometryDensityPreset] = [
        GeometryDensityPreset(id: "roman_thin", label: "Roman Thin", value: 0.28, unit: "g/cm²", detail: "Cracker-crisp Tonda Romana (~200 g for 30 cm)"),
        GeometryDensityPreset(id: "ny_style", label: "NY Style", value: 0.34, unit: "g/cm²", detail: "Foldable thin slice (~330 g for 35 cm)"),
        GeometryDensityPreset(id: "neapolitan", label: "Neapolitan", value: 0.37, unit: "g/cm²", detail: "Classic airy cornicione (~260 g for 30 cm)"),
        GeometryDensityPreset(id: "artisan_thick", label: "Thick Artisan", value: 0.44, unit: "g/cm²", detail: "Plush rim & sturdy base (~310 g for 30 cm)")
    ]

    public static let pizzaPanThicknessPresets: [GeometryDensityPreset] = [
        GeometryDensityPreset(id: "teglia_crisp", label: "Roman Teglia", value: 0.58, unit: "g/cm²", detail: "High-hydration crisp airy slab (~700 g for 30×40 cm)"),
        GeometryDensityPreset(id: "detroit_pan", label: "Detroit Pan", value: 0.68, unit: "g/cm²", detail: "Tall crispy frico edges (~600 g for 25×35 cm)"),
        GeometryDensityPreset(id: "sicilian_thick", label: "Sicilian Thick", value: 0.80, unit: "g/cm²", detail: "Deep golden pan crumb (~960 g for 30×40 cm)")
    ]

    public static let focacciaDensityPresets: [GeometryDensityPreset] = [
        GeometryDensityPreset(id: "genovese_thin", label: "Ligurian Thin", value: 0.48, unit: "g/cm²", detail: "Crisp Genovese slab (~575 g for 30×40 cm)"),
        GeometryDensityPreset(id: "classic_artisan", label: "Classic Artisan", value: 0.65, unit: "g/cm²", detail: "Balanced height & crunch (~780 g for 30×40 cm)"),
        GeometryDensityPreset(id: "tall_pillowy", label: "Tall & Pillowy", value: 0.82, unit: "g/cm²", detail: "Thick big-bubble sandwich focaccia (~985 g for 30×40 cm)")
    ]

    public static let tinVolumeDensityPresets: [GeometryDensityPreset] = [
        GeometryDensityPreset(id: "pullman_airy", label: "Pullman / Shokupan", value: 0.22, unit: "g/cm³", detail: "Lidded featherlight milk bread (~505 g for 2300 ml)"),
        GeometryDensityPreset(id: "sandwich_open", label: "Open-Top Sandwich", value: 0.26, unit: "g/cm³", detail: "Domed white/enriched tin loaf (~600 g for 2300 ml)"),
        GeometryDensityPreset(id: "whole_wheat_tin", label: "Whole-Wheat Tin", value: 0.30, unit: "g/cm³", detail: "Hearty whole-grain tin (~690 g for 2300 ml)"),
        GeometryDensityPreset(id: "dense_rye_tin", label: "Dense Rye / Rugbrød", value: 0.45, unit: "g/cm³", detail: "German Vollkorn / Danish rye (~1035 g for 2300 ml)")
    ]

    public static let focacciaAndPizzaPanPresets: [PanDimensionPreset] = [
        PanDimensionPreset(id: "30x40", label: "30 × 40 cm (Teglia)", lengthCm: 40, widthCm: 30),
        PanDimensionPreset(id: "23x33", label: "23 × 33 cm (9×13\")", lengthCm: 33, widthCm: 23),
        PanDimensionPreset(id: "25x35", label: "25 × 35 cm (Detroit)", lengthCm: 35, widthCm: 25),
        PanDimensionPreset(id: "33x45", label: "33 × 45 cm (Half-Sheet)", lengthCm: 45, widthCm: 33),
        PanDimensionPreset(id: "round_30", label: "Ø 30 cm Round", isRound: true, diameterCm: 30)
    ]

    public static let tinPresets: [PanDimensionPreset] = [
        PanDimensionPreset(id: "1lb_tin", label: "1-lb Tin (21×11×7 cm)", lengthCm: 21, widthCm: 11, heightCm: 7, volumeCm3: 1617),
        PanDimensionPreset(id: "pullman_23", label: "Pullman (23×10×10 cm)", lengthCm: 23, widthCm: 10, heightCm: 10, volumeCm3: 2300),
        PanDimensionPreset(id: "1_5lb_tin", label: "1.5-lb Tin (25×11×8 cm)", lengthCm: 25, widthCm: 11, heightCm: 8, volumeCm3: 2200),
        PanDimensionPreset(id: "long_rye_30", label: "30 cm Rye Tin (30×11×8 cm)", lengthCm: 30, widthCm: 11, heightCm: 8, volumeCm3: 2640)
    ]

    // MARK: - Deterministic Calculations

    /// Surface area of a single pan or round pizza in cm².
    public static func singleUnitAreaCm2(for spec: BatchGeometrySpec) -> Double? {
        switch spec.mode {
        case .pizzaRound:
            guard let d = spec.diameterCm, d > 0 else { return nil }
            let r = d / 2.0
            return Double.pi * r * r
        case .pizzaPan:
            guard let l = spec.lengthCm, let w = spec.widthCm, l > 0, w > 0 else { return nil }
            return l * w
        case .focacciaPan:
            if spec.isRoundPan {
                guard let d = spec.diameterCm, d > 0 else { return nil }
                let r = d / 2.0
                return Double.pi * r * r
            } else {
                guard let l = spec.lengthCm, let w = spec.widthCm, l > 0, w > 0 else { return nil }
                return l * w
            }
        case .pieceCount, .tinVolume:
            return nil
        }
    }

    /// Internal volume of a single loaf tin in cm³ (ml).
    public static func singleUnitVolumeCm3(for spec: BatchGeometrySpec) -> Double? {
        guard spec.mode == .tinVolume else { return nil }
        if let direct = spec.directVolumeCm3, direct > 0 {
            return direct
        }
        guard let l = spec.lengthCm, let w = spec.widthCm, let h = spec.heightCm,
              l > 0, w > 0, h > 0 else {
            return nil
        }
        return l * w * h
    }

    /// Computed target dough weight for a single unit (loaf, ball, pan, or tin) before waste margin.
    public static func singleUnitWeightGrams(for spec: BatchGeometrySpec) -> Double? {
        switch spec.mode {
        case .pieceCount:
            guard let w = spec.targetPieceWeightGrams, w > 0 else { return nil }
            return w

        case .pizzaRound:
            // If diameter + density are both specified, compute from geometry; otherwise fall back to explicit ball weight.
            if let area = singleUnitAreaCm2(for: spec), let density = spec.densityFactor, density > 0 {
                return (area * density).rounded()
            }
            if let w = spec.targetPieceWeightGrams, w > 0 {
                return w
            }
            return nil

        case .pizzaPan, .focacciaPan:
            guard let area = singleUnitAreaCm2(for: spec), let density = spec.densityFactor, density > 0 else {
                return nil
            }
            return (area * density).rounded()

        case .tinVolume:
            guard let vol = singleUnitVolumeCm3(for: spec), let density = spec.densityFactor, density > 0 else {
                return nil
            }
            return (vol * density).rounded()
        }
    }

    /// Total target dough weight across `unitCount` units, including optional `wasteMarginPercent`.
    public static func recommendedTotalDoughWeight(for spec: BatchGeometrySpec) -> Double? {
        guard let each = singleUnitWeightGrams(for: spec), each > 0 else { return nil }
        let rawTotal = each * Double(max(1, spec.unitCount))
        let withMargin = rawTotal * (1.0 + max(0.0, spec.wasteMarginPercent) / 100.0)
        return withMargin.rounded()
    }

    /// Concise human-readable geometry summary for center pane, A5 bench sheets, and AI prompts.
    public static func summaryLabel(
        for spec: BatchGeometrySpec,
        unitSingular: String = "piece",
        unitPlural: String = "pieces",
        roundingMode: WeightRoundingMode = .wholeGrams
    ) -> String? {
        let count = max(1, spec.unitCount)
        let unitWord = count == 1 ? unitSingular : unitPlural
        let eachStr = singleUnitWeightGrams(for: spec).map { roundingMode.formatGrams($0) }

        switch spec.mode {
        case .pieceCount:
            if let eachStr {
                return "\(count) \(unitWord) × \(eachStr)"
            }
            return "\(count) \(unitWord)"

        case .pizzaRound:
            var parts: [String] = ["\(count) ×"]
            if let eachStr { parts.append(eachStr) }
            if let d = spec.diameterCm, d > 0 {
                parts.append("(Ø \(fmtDim(d)) cm)")
            }
            if spec.wasteMarginPercent > 0.05 {
                parts.append("+\(fmtDim(spec.wasteMarginPercent))% margin")
            }
            return parts.joined(separator: " ")

        case .pizzaPan, .focacciaPan:
            let shapeStr: String? = {
                if spec.mode == .focacciaPan && spec.isRoundPan, let d = spec.diameterCm, d > 0 {
                    return "Ø \(fmtDim(d)) cm"
                } else if let l = spec.lengthCm, let w = spec.widthCm, l > 0, w > 0 {
                    return "\(fmtDim(w))×\(fmtDim(l)) cm"
                }
                return nil
            }()
            var parts: [String] = []
            if let shapeStr {
                parts.append("\(count) × \(shapeStr) pan\(count == 1 ? "" : "s")")
            } else {
                parts.append("\(count) pan\(count == 1 ? "" : "s")")
            }
            if let d = spec.densityFactor, d > 0 {
                parts.append(String(format: "%.2f g/cm²", d))
            }
            if let eachStr {
                parts.append("(\(eachStr) each)")
            }
            return parts.joined(separator: " · ")

        case .tinVolume:
            var parts: [String] = []
            if let l = spec.lengthCm, let w = spec.widthCm, let h = spec.heightCm, l > 0, w > 0, h > 0 {
                parts.append("\(count) × \(fmtDim(l))×\(fmtDim(w))×\(fmtDim(h)) cm tin\(count == 1 ? "" : "s")")
            } else if let vol = singleUnitVolumeCm3(for: spec) {
                parts.append("\(count) × \(Int(vol.rounded())) ml tin\(count == 1 ? "" : "s")")
            } else {
                parts.append("\(count) tin\(count == 1 ? "" : "s")")
            }
            if let d = spec.densityFactor, d > 0 {
                parts.append(String(format: "%.2f g/cm³", d))
            }
            if let eachStr {
                parts.append("(\(eachStr) each)")
            }
            return parts.joined(separator: " · ")
        }
    }

    private static func fmtDim(_ v: Double) -> String {
        if abs(v.rounded() - v) < 0.05 {
            return String(format: "%.0f", v)
        }
        return String(format: "%.1f", v)
    }
}
