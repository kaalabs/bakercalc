import SwiftUI
import BakerCalcCore

/// ISO A4 Landscape (297 × 210 mm) print sheet holding two ISO A5 Portrait (148.5 × 210 mm) templates side-by-side
/// with a subtle dashed vertical center cut guide.
struct PrintableA4SheetView: View {
    static let a4LandscapeSize = CGSize(width: 841.89, height: 595.28) // 297 × 210 mm
    static let a5SlotSize = CGSize(width: a4LandscapeSize.width / 2.0, height: a4LandscapeSize.height) // 420.945 × 595.28 pt
    static let slotMargin: CGFloat = 18

    let recipeName: String
    let bakerNotes: String
    let bakingContext: BakingContext
    let loafCount: Int?
    let geometrySpec: BatchGeometrySpec?
    let roundingMode: WeightRoundingMode
    let solved: SolvedRecipe
    let layout: PrintSheetLayout
    let date: Date

    var body: some View {
        ZStack {
            HStack(spacing: 0) {
                // Left A5 Template
                PrintableRecipeView(
                    recipeName: recipeName,
                    bakerNotes: bakerNotes,
                    bakingContext: bakingContext,
                    loafCount: loafCount,
                    geometrySpec: geometrySpec,
                    roundingMode: roundingMode,
                    solved: solved,
                    date: date
                )
                .padding(Self.slotMargin)
                .frame(width: Self.a5SlotSize.width, height: Self.a5SlotSize.height, alignment: .topLeading)

                // Right A5 Template
                Group {
                    switch layout {
                    case .twoUpCopies:
                        PrintableRecipeView(
                            recipeName: recipeName,
                            bakerNotes: bakerNotes,
                            bakingContext: bakingContext,
                            loafCount: loafCount,
                            geometrySpec: geometrySpec,
                            roundingMode: roundingMode,
                            solved: solved,
                            date: date
                        )
                    case .recipeAndBenchLog:
                        PrintableBenchLogView(
                            recipeName: recipeName,
                            bakerNotes: bakerNotes,
                            bakingContext: bakingContext,
                            loafCount: loafCount,
                            geometrySpec: geometrySpec,
                            roundingMode: roundingMode,
                            solved: solved,
                            date: date
                        )
                    case .singleLeftHalf:
                        Color.white
                            .frame(
                                width: PrintableRecipeView.contentWidth,
                                height: PrintableRecipeView.maxContentHeight
                            )
                    }
                }
                .padding(Self.slotMargin)
                .frame(width: Self.a5SlotSize.width, height: Self.a5SlotSize.height, alignment: .topLeading)
            }

            // Center vertical cut guide (separates the two A5 halves cleanly)
            centerCutGuide
        }
        .frame(width: Self.a4LandscapeSize.width, height: Self.a4LandscapeSize.height)
        .background(Color.white)
        .environment(\.colorScheme, .light)
    }

    private var centerCutGuide: some View {
        let midX = Self.a4LandscapeSize.width / 2.0
        let h = Self.a4LandscapeSize.height
        return ZStack {
            // Subtle dashed fold/cut line inside the printable area
            Path { path in
                path.move(to: CGPoint(x: midX, y: 14))
                path.addLine(to: CGPoint(x: midX, y: h - 14))
            }
            .stroke(
                Color(red: 0.76, green: 0.76, blue: 0.79),
                style: StrokeStyle(lineWidth: 0.6, dash: [4, 4])
            )

            // Crisp top & bottom trim marks
            Path { path in
                path.move(to: CGPoint(x: midX, y: 0))
                path.addLine(to: CGPoint(x: midX, y: 10))
                path.move(to: CGPoint(x: midX, y: h - 10))
                path.addLine(to: CGPoint(x: midX, y: h))
            }
            .stroke(Color(red: 0.45, green: 0.45, blue: 0.48), lineWidth: 0.75)
        }
        .frame(width: Self.a4LandscapeSize.width, height: h)
    }
}

/// Compact, editorial-grade bakery production formula template sized for one ISO A5 portrait half of an A4 landscape sheet.
struct PrintableRecipeView: View {
    static let contentWidth: CGFloat = PrintableA4SheetView.a5SlotSize.width - (PrintableA4SheetView.slotMargin * 2) // 384.945 pt
    static let maxContentHeight: CGFloat = PrintableA4SheetView.a5SlotSize.height - (PrintableA4SheetView.slotMargin * 2) // 559.28 pt

    let recipeName: String
    let bakerNotes: String
    let bakingContext: BakingContext
    let loafCount: Int?
    let geometrySpec: BatchGeometrySpec?
    let roundingMode: WeightRoundingMode
    let solved: SolvedRecipe
    let date: Date

    private var styleTemplate: BreadStyleTemplate {
        BreadStyleRegistry.template(for: solved.breadStyle)
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        return df
    }()

    private let inkPrimary = Color(red: 0.10, green: 0.10, blue: 0.11)
    private let inkSecondary = Color(red: 0.38, green: 0.38, blue: 0.41)
    private let ruleStrong = Color(red: 0.22, green: 0.22, blue: 0.24)
    private let ruleLight = Color(red: 0.78, green: 0.78, blue: 0.80)
    private let accentBrown = Color(red: 0.56, green: 0.29, blue: 0.06)
    private let accentAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    private let accentTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    private let notesCardSurface = Color(red: 0.986, green: 0.980, blue: 0.970)

    private var parsedNoteSteps: [BakingProcessStep]? {
        let trimmed = bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return BakingProcessStep.parse(from: trimmed)
    }

    private var isDenseNotesLayout: Bool {
        let trimmedLen = bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines).count
        guard trimmedLen > 0 else { return false }
        let stepCount = parsedNoteSteps?.count ?? 0
        return stepCount >= 6 || trimmedLen >= 650
    }

    var body: some View {
        let sectionSpacing: CGFloat = isDenseNotesLayout ? 7.5 : 9.0
        let trimmedNotes = bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines)

        VStack(alignment: .leading, spacing: sectionSpacing) {
            headerSection
                .layoutPriority(1)
            metricsStrip
                .layoutPriority(1)
            formulaColumnsSection
                .layoutPriority(1)

            if let metaSummary = compactMetadataSummary {
                metadataSection(metaSummary)
                    .layoutPriority(1)
            }

            if !trimmedNotes.isEmpty {
                notesSection(trimmedNotes, parsedSteps: parsedNoteSteps)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            } else {
                Spacer(minLength: 2)
            }

            footerSection
                .layoutPriority(1)
        }
        .frame(width: Self.contentWidth, height: Self.maxContentHeight, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(inkPrimary)
        .environment(\.colorScheme, .light)
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text(styleTemplate.printFormulaHeader)
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(accentBrown)
                Text("·")
                    .font(.system(size: 7.5))
                    .foregroundStyle(inkSecondary)
                Text(Self.dateFormatter.string(from: date))
                    .font(.system(size: 7.5))
                    .foregroundStyle(inkSecondary)
                Spacer()
                Text("A5 BENCH SHEET")
                    .font(.system(size: 7, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(inkSecondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled \(styleTemplate.displayName)" : recipeName)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                if let total = solved.totalDoughWeight?.value {
                    VStack(alignment: .trailing, spacing: 0.5) {
                        Text(roundingMode.formatGrams(total))
                            .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(accentBrown)
                        if let geom = geometrySpec,
                           let geomSummary = BatchGeometryCalculator.summaryLabel(for: geom, unitSingular: styleTemplate.unitLabelSingular, unitPlural: styleTemplate.unitLabelPlural, roundingMode: roundingMode) {
                            Text(geomSummary)
                                .font(.system(size: 7.6).monospacedDigit())
                                .foregroundStyle(inkSecondary)
                                .lineLimit(1)
                        } else if let count = loafCount, count > 1 {
                            Text("\(count) × \(roundingMode.formatGrams(total / Double(count)))")
                                .font(.system(size: 8).monospacedDigit())
                                .foregroundStyle(inkSecondary)
                        } else {
                            Text("Total Dough")
                                .font(.system(size: 7.5))
                                .foregroundStyle(inkSecondary)
                        }
                    }
                }
            }

            horizontalRule(color: accentBrown, height: 1.5)
                .padding(.top, 2)
        }
    }

    // MARK: - Key Metrics Strip

    private var metricsStrip: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                metricCell(
                    label: solved.hasLiquidBearingEnrichments ? "EFF. HYDR." : "HYDRATION",
                    value: (solved.hasLiquidBearingEnrichments ? solved.effectiveLiquidHydrationPercent : solved.trueHydrationPercent?.value)
                        .map { WeightRoundingMode.formatPercent($0) } ?? "—"
                )
                verticalRule
                metricCell(
                    label: solved.hasLevain || solved.hasScaldOrSoaker ? "MIX HYDR." : "WATER %",
                    value: (solved.hasLevain || solved.hasScaldOrSoaker ? solved.mixHydrationPercent : solved.trueHydrationPercent?.value)
                        .map { WeightRoundingMode.formatPercent($0) } ?? "—"
                )
                verticalRule
                metricCell(
                    label: solved.hasLevain ? "PFF" : "ENRICH %",
                    value: solved.hasLevain
                        ? (solved.prefermentedFlourPercent.map { WeightRoundingMode.formatPercent($0) } ?? "0%")
                        : (solved.hasEnrichments ? WeightRoundingMode.formatPercent(solved.totalEnrichmentPercent) : "0%")
                )
                verticalRule
                metricCell(
                    label: solved.hasLevain ? solved.prefermentType.shortName.uppercased() : "STYLE",
                    value: solved.hasLevain
                        ? "\(WeightRoundingMode.formatPercent(solved.levainPercent?.value ?? 0)) @ \(WeightRoundingMode.formatPercent(solved.levainHydration))"
                        : styleTemplate.shortName
                )
                verticalRule
                metricCell(
                    label: "TOTAL %",
                    value: solved.totalMassPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—"
                )
            }
            .padding(.vertical, isDenseNotesLayout ? 3.5 : 5)
            horizontalRule(color: ruleLight, height: 0.75)
        }
    }

    private func metricCell(label: String, value: String) -> some View {
        VStack(spacing: 1.5) {
            Text(label)
                .font(.system(size: 6.5, weight: .semibold))
                .tracking(0.4)
                .foregroundStyle(inkSecondary)
            Text(value)
                .font(.system(size: 9.5, weight: .bold).monospacedDigit())
                .foregroundStyle(inkPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(maxWidth: .infinity)
    }

    private var verticalRule: some View {
        Path { path in
            path.move(to: CGPoint(x: 0.5, y: 0))
            path.addLine(to: CGPoint(x: 0.5, y: 20))
        }
        .stroke(ruleLight, lineWidth: 0.6)
        .frame(width: 1, height: 20)
    }

    // MARK: - Side-by-Side Formula Block (Final Dough Mix | Overall Formula & Levain Build)

    private var formulaColumnsSection: some View {
        let hasLevain = solved.levainBreakdown != nil
        let yeastGrams = (solved.yeastGrams?.value ?? 0) > 0.0001 ? solved.yeastGrams?.value : nil

        return HStack(alignment: .top, spacing: 0) {
            // Left Column (~224 pt): Primary bench-weighing table (Final Dough Mix)
            VStack(alignment: .leading, spacing: 5) {
                finalMixTable

                // For hybrid doughs (levain + yeast), keep yeast equivalents as a crisp 1-line bar under Final Mix
                if hasLevain, let yeastGrams {
                    yeastEquivalentsInlineStrip(grams: yeastGrams, currentType: solved.yeastType)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .padding(.trailing, 7)

            // Crisp vertical hairline separating Bowl Mix from Reference Formula & Levain Build
            Rectangle()
                .fill(ruleLight.opacity(0.65))
                .frame(width: 0.6)

            // Right Column (150 pt): Overall Master Formula + Preferment/Scald/Finishing Build
            VStack(alignment: .leading, spacing: 7) {
                overallMasterCompactBox

                if let lb = solved.levainBreakdown {
                    levainCompactBox(lb)
                } else if let yeastGrams {
                    yeastEquivalentsCompactBox(grams: yeastGrams, currentType: solved.yeastType)
                }

                if let scald = solved.scaldBreakdown {
                    scaldCompactBox(scald)
                }

                if solved.hasFinishingItems {
                    finishingCompactBox(solved.finishingItems)
                }
            }
            .frame(width: 150, alignment: .topLeading)
            .padding(.leading, 7)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Left Column: Final Dough Mix (Net Dosages)

    private var finalMixTable: some View {
        let tf = solved.totalFlour?.value ?? 0

        return VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("FINAL DOUGH MIX (NET)")
                    .font(.system(size: 7.8, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(accentBrown)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text(solved.hasLevain ? "Levain subtracted" : "Bowl weights")
                    .font(.system(size: 6.8))
                    .foregroundStyle(inkSecondary)
                    .lineLimit(1)
            }

            VStack(spacing: 0) {
                horizontalRule(color: ruleStrong, height: 0.75)
                HStack(spacing: 4) {
                    Text("Ingredient")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("Weight")
                        .frame(width: 44, alignment: .trailing)
                    Text("% Flour")
                        .frame(width: 34, alignment: .trailing)
                }
                .font(.system(size: 7.0, weight: .bold))
                .foregroundStyle(inkSecondary)
                .padding(.vertical, 3)
                horizontalRule(color: ruleLight, height: 0.75)

                if let nf = solved.netFlour?.value {
                    let note = solved.levainBreakdown.map { lb in
                        "\(roundingMode.formatGrams(tf)) total − \(roundingMode.formatGrams(lb.flourGrams)) levain"
                    }
                    mixRow(
                        name: solved.hasLevain ? "Net Flour" : "Flour",
                        note: note,
                        grams: roundingMode.formatGrams(nf),
                        pct: tf > 0 ? WeightRoundingMode.formatPercent((nf / tf) * 100) : "—"
                    )
                }

                if let nw = solved.netWater?.value, let tw = solved.totalWater?.value {
                    let note = solved.levainBreakdown.map { lb in
                        "\(roundingMode.formatGrams(tw)) total − \(roundingMode.formatGrams(lb.waterGrams)) levain"
                    }
                    mixRow(
                        name: solved.hasLevain ? "Net Water" : "Water",
                        note: note,
                        grams: roundingMode.formatGrams(nw),
                        pct: tf > 0 ? WeightRoundingMode.formatPercent((nw / tf) * 100) : "—"
                    )
                }

                if let lb = solved.levainBreakdown {
                    mixRow(
                        name: "Ripe \(solved.prefermentType.shortName) (\(WeightRoundingMode.formatPercent(lb.hydrationPercent)))",
                        note: "\(roundingMode.formatGrams(lb.flourGrams)) flour + \(roundingMode.formatGrams(lb.waterGrams)) water",
                        grams: roundingMode.formatGrams(lb.totalGrams),
                        pct: WeightRoundingMode.formatPercent(lb.levainPercent)
                    )
                }

                if let scald = solved.scaldBreakdown, scald.isSubtractedFromNetMix {
                    mixRow(
                        name: "Cooled \(scald.label)",
                        note: "\(roundingMode.formatGrams(scald.dryGrams)) flour + \(roundingMode.formatGrams(scald.liquidGrams)) water",
                        grams: roundingMode.formatGrams(scald.totalGrams),
                        pct: WeightRoundingMode.formatPercent(scald.dryPercentOfTotalFlour)
                    )
                }

                if let d = solved.dairyGrams?.value, d > 0.0001 {
                    mixRow(
                        name: solved.dairyKind.displayName,
                        note: nil,
                        grams: roundingMode.formatGrams(d),
                        pct: solved.dairyPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                    )
                }

                if let e = solved.eggGrams?.value, e > 0.0001 {
                    mixRow(
                        name: solved.eggKind.displayName,
                        note: String(format: "≈ %.1f %@", e / solved.eggKind.approxGramsPerUnit, solved.eggKind == .wholeEgg ? "eggs" : "yolks"),
                        grams: roundingMode.formatGrams(e),
                        pct: solved.eggPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                    )
                }

                if let f = solved.fatGrams?.value, f > 0.0001 {
                    mixRow(
                        name: solved.fatKind.displayName,
                        note: nil,
                        grams: roundingMode.formatGrams(f),
                        pct: solved.fatPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                    )
                }

                if let sw = solved.sweetenerGrams?.value, sw > 0.0001 {
                    mixRow(
                        name: solved.sweetenerKind.displayName,
                        note: nil,
                        grams: roundingMode.formatGrams(sw, isMicroIngredient: solved.sweetenerKind.isMicroIngredient),
                        pct: solved.sweetenerPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: solved.sweetenerKind.isMicroIngredient) } ?? "—"
                    )
                }

                if let y = solved.yeastGrams?.value, y > 0.0001 {
                    mixRow(
                        name: "Yeast (\(solved.yeastType.shortName))",
                        note: nil,
                        grams: roundingMode.formatGrams(y, isMicroIngredient: true),
                        pct: solved.yeastPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—"
                    )
                }

                if let s = solved.saltGrams?.value, s > 0.0001 {
                    mixRow(
                        name: "Salt",
                        note: nil,
                        grams: roundingMode.formatGrams(s, isMicroIngredient: true),
                        pct: solved.saltPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—"
                    )
                }

                if let soaker = solved.scaldBreakdown, !soaker.isSubtractedFromNetMix {
                    mixRow(
                        name: "\(soaker.label) (Soaked)",
                        note: "\(roundingMode.formatGrams(soaker.dryGrams)) dry + \(roundingMode.formatGrams(soaker.liquidGrams)) water",
                        grams: roundingMode.formatGrams(soaker.totalGrams),
                        pct: WeightRoundingMode.formatPercent(soaker.dryPercentOfTotalFlour)
                    )
                }

                ForEach(solved.solvedInclusions) { incl in
                    mixRow(
                        name: "Mix-in: \(incl.name)",
                        note: nil,
                        grams: roundingMode.formatGrams(incl.grams),
                        pct: WeightRoundingMode.formatPercent(incl.percent)
                    )
                }

                if let total = solved.totalDoughWeight?.value {
                    horizontalRule(color: ruleStrong, height: 0.85)
                    HStack(spacing: 4) {
                        Text("Total Dough Weight")
                            .font(.system(size: 8.8, weight: .bold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(roundingMode.formatGrams(total))
                            .font(.system(size: 8.8, weight: .bold).monospacedDigit())
                            .lineLimit(1)
                            .frame(width: 44, alignment: .trailing)
                        Text(solved.totalMassPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—")
                            .font(.system(size: 7.8, weight: .semibold).monospacedDigit())
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                            .frame(width: 34, alignment: .trailing)
                    }
                    .padding(.vertical, 4)
                    horizontalRule(color: ruleStrong, height: 0.75)
                }
            }
        }
    }

    private func mixRow(name: String, note: String?, grams: String, pct: String) -> some View {
        VStack(spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                VStack(alignment: .leading, spacing: 0.5) {
                    Text(name)
                        .font(.system(size: 8.8, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    if let note {
                        Text(note)
                            .font(.system(size: 6.8))
                            .foregroundStyle(inkSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.88)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Text(grams)
                    .font(.system(size: 8.8, weight: .semibold).monospacedDigit())
                    .lineLimit(1)
                    .frame(width: 44, alignment: .trailing)

                Text(pct)
                    .font(.system(size: 7.6).monospacedDigit())
                    .foregroundStyle(inkSecondary)
                    .lineLimit(1)
                    .frame(width: 34, alignment: .trailing)
            }
            .padding(.vertical, 3.0)

            horizontalRule(color: Color(red: 0.88, green: 0.88, blue: 0.90), height: 0.5)
        }
    }

    private func yeastEquivalentsInlineStrip(grams: Double, currentType: YeastType) -> some View {
        HStack(spacing: 4) {
            Text("YEAST EQUIV.")
                .font(.system(size: 6.2, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(inkSecondary)
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 4)
            ForEach(Array(YeastType.allCases.enumerated()), id: \.offset) { idx, type in
                let converted = currentType.convert(grams, to: type)
                if idx > 0 {
                    Text("·")
                        .font(.system(size: 6.5))
                        .foregroundStyle(ruleLight)
                }
                let code: String = {
                    switch type {
                    case .instantDry: return "IDY"
                    case .activeDry: return "ADY"
                    case .fresh: return "Fresh"
                    }
                }()
                HStack(spacing: 2) {
                    Text(code)
                        .foregroundStyle(type == currentType ? inkPrimary : inkSecondary)
                    Text(roundingMode.formatGrams(converted, isMicroIngredient: true))
                        .monospacedDigit()
                        .foregroundStyle(type == currentType ? accentBrown : inkPrimary)
                }
                .font(.system(size: 6.7, weight: type == currentType ? .bold : .regular))
                .lineLimit(1)
                .fixedSize()
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Color(red: 0.965, green: 0.965, blue: 0.97), in: RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(ruleLight.opacity(0.65), lineWidth: 0.5))
    }

    // MARK: - Right Column: Overall Formula, Levain Build & Straight-Dough Yeast Equivalents

    private var overallMasterCompactBox: some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text("OVERALL (100% FLOUR)")
                .font(.system(size: 7.4, weight: .bold))
                .tracking(0.35)
                .foregroundStyle(accentBrown)
                .lineLimit(1)

            horizontalRule(color: ruleLight, height: 0.75)

            compactRow(
                "Total Flour",
                solved.totalFlour.map { roundingMode.formatGrams($0.value) } ?? "—",
                "100%"
            )
            compactRow(
                "Total Water",
                solved.totalWater.map { roundingMode.formatGrams($0.value) } ?? "—",
                solved.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
            )
            if solved.hasDairy, let d = solved.dairyGrams?.value {
                compactRow(
                    solved.dairyKind.shortName,
                    roundingMode.formatGrams(d),
                    solved.dairyPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                )
            }
            if solved.hasEggs, let e = solved.eggGrams?.value {
                compactRow(
                    solved.eggKind.shortName,
                    roundingMode.formatGrams(e),
                    solved.eggPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                )
            }
            if solved.hasFat, let f = solved.fatGrams?.value {
                compactRow(
                    solved.fatKind.shortName,
                    roundingMode.formatGrams(f),
                    solved.fatPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                )
            }
            if solved.hasSweetener, let sw = solved.sweetenerGrams?.value {
                compactRow(
                    solved.sweetenerKind.shortName,
                    roundingMode.formatGrams(sw, isMicroIngredient: solved.sweetenerKind.isMicroIngredient),
                    solved.sweetenerPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: solved.sweetenerKind.isMicroIngredient) } ?? "—"
                )
            }
            if solved.hasYeast, let y = solved.yeastGrams?.value {
                compactRow(
                    "Yeast (\(solved.yeastType.shortName))",
                    roundingMode.formatGrams(y, isMicroIngredient: true),
                    solved.yeastPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—"
                )
            }
            if solved.hasSalt, let s = solved.saltGrams?.value {
                compactRow(
                    "Salt",
                    roundingMode.formatGrams(s, isMicroIngredient: true),
                    solved.saltPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—"
                )
            }

            horizontalRule(color: ruleLight, height: 0.75)

            compactRow(
                "Total Mass",
                solved.totalDoughWeight.map { roundingMode.formatGrams($0.value) } ?? "—",
                solved.totalMassPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—",
                bold: true
            )

            if solved.hasLevain {
                Text("Levain distributed in net mix.")
                    .font(.system(size: 6.5))
                    .foregroundStyle(inkSecondary)
                    .lineLimit(1)
                    .padding(.top, 0.5)
            }
        }
    }

    private func levainCompactBox(_ lb: LevainBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            HStack(spacing: 3) {
                Text("\(solved.prefermentType.shortName.uppercased()) BUILD")
                    .font(.system(size: 7.4, weight: .bold))
                    .tracking(0.35)
                    .foregroundStyle(accentBrown)
                    .lineLimit(1)
                Spacer(minLength: 2)
                Text("\(WeightRoundingMode.formatPercent(lb.hydrationPercent)) · \(WeightRoundingMode.formatPercent(lb.prefermentedFlourPercent)) PFF")
                    .font(.system(size: 6.6).monospacedDigit())
                    .foregroundStyle(inkSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }

            horizontalRule(color: ruleLight, height: 0.75)

            compactRow(
                "\(solved.prefermentType.shortName) Flour",
                roundingMode.formatGrams(lb.flourGrams),
                WeightRoundingMode.formatPercent(lb.prefermentedFlourPercent)
            )
            compactRow(
                "\(solved.prefermentType.shortName) Water",
                roundingMode.formatGrams(lb.waterGrams),
                solved.totalFlour.map { WeightRoundingMode.formatPercent((lb.waterGrams / $0.value) * 100) } ?? "—"
            )

            horizontalRule(color: ruleLight, height: 0.75)

            compactRow(
                "Total \(solved.prefermentType.shortName)",
                roundingMode.formatGrams(lb.totalGrams),
                WeightRoundingMode.formatPercent(lb.levainPercent),
                bold: true
            )
        }
    }

    private func scaldCompactBox(_ scald: ScaldOrSoakerBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(scald.label.uppercased())
                .font(.system(size: 7.2, weight: .bold))
                .tracking(0.35)
                .foregroundStyle(accentTeal)
                .lineLimit(1)
            horizontalRule(color: ruleLight, height: 0.65)
            compactRow("Dry", roundingMode.formatGrams(scald.dryGrams), WeightRoundingMode.formatPercent(scald.dryPercentOfTotalFlour))
            compactRow("Liquid", roundingMode.formatGrams(scald.liquidGrams), WeightRoundingMode.formatPercent(scald.liquidPercentOfTotalFlour))
        }
    }

    private func finishingCompactBox(_ items: [FinishingSpecItem]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("FINISHING / BATH")
                .font(.system(size: 7.0, weight: .bold))
                .tracking(0.35)
                .foregroundStyle(accentBrown)
                .lineLimit(1)
            horizontalRule(color: ruleLight, height: 0.65)
            ForEach(items.prefix(2)) { item in
                if !item.name.isEmpty || !item.amountDescription.isEmpty {
                    Text("\(item.name): \(item.amountDescription)")
                        .font(.system(size: 6.5))
                        .foregroundStyle(inkPrimary)
                        .lineLimit(2)
                }
            }
        }
    }

    private func yeastEquivalentsCompactBox(grams: Double, currentType: YeastType) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text("YEAST EQUIV. (1:1.25:3)")
                .font(.system(size: 7.4, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(inkSecondary)
                .lineLimit(1)

            horizontalRule(color: ruleLight, height: 0.75)

            ForEach(YeastType.allCases) { type in
                let converted = currentType.convert(grams, to: type)
                HStack(spacing: 3) {
                    Text(type.shortName)
                        .font(.system(size: 7.6, weight: type == currentType ? .bold : .regular))
                        .foregroundStyle(type == currentType ? inkPrimary : inkSecondary)
                        .lineLimit(1)
                    Spacer(minLength: 2)
                    Text(roundingMode.formatGrams(converted, isMicroIngredient: true))
                        .font(.system(size: 7.6, weight: type == currentType ? .bold : .medium).monospacedDigit())
                        .lineLimit(1)
                }
                .padding(.vertical, 1)
            }
        }
    }

    private func compactRow(_ name: String, _ grams: String, _ pct: String, bold: Bool = false) -> some View {
        HStack(spacing: 3) {
            Text(name)
                .font(.system(size: 7.6, weight: bold ? .bold : .regular))
                .lineLimit(1)
                .minimumScaleFactor(0.88)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(grams)
                .font(.system(size: 7.6, weight: bold ? .bold : .medium).monospacedDigit())
                .lineLimit(1)
                .frame(width: 40, alignment: .trailing)
            Text(pct)
                .font(.system(size: 7.0, weight: bold ? .semibold : .regular).monospacedDigit())
                .foregroundStyle(inkSecondary)
                .lineLimit(1)
                .frame(width: 31, alignment: .trailing)
        }
        .padding(.vertical, 1)
    }

    // MARK: - Compact Recipe Metadata (Flour, Environment & Baking Setup)

    private var compactMetadataSummary: [(label: String, value: String)]? {
        var rows: [(String, String)] = []
        let blendMetrics = bakingContext.flourBlendMetrics
        if !blendMetrics.isEmpty {
            let flourItems = blendMetrics.components.map { item -> String in
                let pctText = abs(item.percentage.rounded() - item.percentage) < 0.05
                    ? String(format: "%.0f%%", item.percentage)
                    : String(format: "%.1f%%", item.percentage)
                if let tf = solved.totalFlour?.value {
                    let g = roundingMode.formatGrams(tf * (item.percentage / 100.0))
                    return "\(pctText) \(item.snapshot.displayName) (\(g))"
                }
                return "\(pctText) \(item.snapshot.displayName)"
            }
            var flourLine = flourItems.joined(separator: " + ")
            let specs = blendMetrics.compositeSpecsSummary
            if !specs.isEmpty {
                flourLine += " [\(specs)]"
            }
            let extraNotes = bakingContext.flourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            if !extraNotes.isEmpty {
                flourLine += " — \(extraNotes)"
            }
            rows.append(("Flour", flourLine))
        } else {
            let flour = bakingContext.flourDescription.trimmingCharacters(in: .whitespacesAndNewlines)
            if !flour.isEmpty { rows.append(("Flour", flour)) }
        }

        var envParts: [String] = []
        let ambient = BakingContext.formatTemperatureDisplay(bakingContext.ambientTempC)
        if !ambient.isEmpty { envParts.append("Room \(ambient)") }
        let retard = BakingContext.formatTemperatureDisplay(bakingContext.coldRetardTempC)
        if !retard.isEmpty { envParts.append("Retard \(retard)") }
        let waterT = BakingContext.formatTemperatureDisplay(bakingContext.waterTemperatureC)
        if !waterT.isEmpty { envParts.append("Water \(waterT)") }
        let vessel = bakingContext.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines)
        if !vessel.isEmpty { envParts.append(vessel) }
        if !envParts.isEmpty { rows.append(("Env", envParts.joined(separator: " · "))) }

        let bake = bakingContext.bakingSetup.trimmingCharacters(in: .whitespacesAndNewlines)
        if !bake.isEmpty { rows.append(("Bake", bake)) }

        return rows.isEmpty ? nil : rows
    }

    private func metadataSection(_ rows: [(label: String, value: String)]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("ENVIRONMENT & SETUP")
                .font(.system(size: 7.5, weight: .bold))
                .tracking(0.5)
                .foregroundStyle(inkSecondary)

            horizontalRule(color: ruleLight, height: 0.75)

            ForEach(rows, id: \.label) { row in
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(row.label):")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(inkSecondary)
                    Text(row.value)
                        .font(.system(size: 7.5))
                        .foregroundStyle(inkPrimary)
                        .lineLimit(2)
                }
            }
        }
    }

    // MARK: - Baker's Notes (Auto-Scaling to Always Fit A5 Print Bounds)

    private struct NotesScaleSpec {
        let scale: CGFloat
        let inlinePhase: Bool

        var outerPadding: CGFloat { max(3.0, 7.5 * scale) }
        var headerSpacing: CGFloat { max(1.8, 5.0 * scale) }
        var headerIconSize: CGFloat { max(4.8, 7.0 * min(1.0, scale + 0.10)) }
        var headerFontSize: CGFloat { max(5.0, 7.2 * min(1.0, scale + 0.10)) }
        var pillFontSize: CGFloat { max(4.5, 6.2 * min(1.0, scale + 0.10)) }
        var innerPadding: CGFloat { max(3.0, 7.0 * scale) }
        var rowSpacing: CGFloat { max(1.0, (inlinePhase ? 2.6 : 4.2) * scale) }
        var horizontalGap: CGFloat { max(2.8, 5.0 * scale) }
        var badgeSize: CGFloat { max(6.8, (inlinePhase ? 11.5 : 13.5) * scale) }
        var badgeFontSize: CGFloat { max(4.2, (inlinePhase ? 6.5 : 7.2) * scale) }
        var timelineWidth: CGFloat { max(19.0, (inlinePhase ? 29.0 : 32.0) * scale) }
        var timeFontSize: CGFloat { max(3.4, (inlinePhase ? 6.3 : 6.8) * scale) }
        var durationFontSize: CGFloat { max(3.0, (inlinePhase ? 5.5 : 5.9) * scale) }
        var showStepDuration: Bool { scale >= 0.55 }
        var railWidth: CGFloat { max(0.7, 1.0 * scale) }
        var phaseFontSize: CGFloat { max(3.2, 6.8 * scale) }
        var bodyFontSize: CGFloat { max(3.2, 7.3 * scale) }
        var proseFontSize: CGFloat { max(3.2, 7.8 * scale) }
        var lineSpacing: CGFloat { max(0.2, (inlinePhase ? 0.75 : 1.2) * scale) }
        var proseLineSpacing: CGFloat { max(0.3, 1.8 * scale) }
    }

    @ViewBuilder
    private func notesSection(_ notes: String, parsedSteps: [BakingProcessStep]?) -> some View {
        if let steps = parsedSteps, !steps.isEmpty {
            let timeline = BakingProcessTimeline.build(from: steps)
            ViewThatFits(in: .vertical) {
                // Tier group 1: Stacked AI-Check parity layout (standard -> compact)
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 1.00, inlinePhase: false))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.92, inlinePhase: false))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.84, inlinePhase: false))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.76, inlinePhase: false))
                // Tier group 2: Inline phase headers (keeps full width, circular badges, teal labels & dividers)
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.95, inlinePhase: true))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.88, inlinePhase: true))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.80, inlinePhase: true))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.73, inlinePhase: true))
                phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.66, inlinePhase: true))
                // Tier group 3: Deep auto-scaling for very verbose or many-phase notes
                ViewThatFits(in: .vertical) {
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.60, inlinePhase: true))
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.54, inlinePhase: true))
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.48, inlinePhase: true))
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.42, inlinePhase: true))
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.36, inlinePhase: true))
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.30, inlinePhase: true))
                    phasedNotesCard(timeline: timeline, spec: NotesScaleSpec(scale: 0.25, inlinePhase: true))
                }
            }
        } else {
            ViewThatFits(in: .vertical) {
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 1.00, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.92, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.84, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.76, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.68, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.60, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.52, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.45, inlinePhase: false))
                proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.38, inlinePhase: false))
                ViewThatFits(in: .vertical) {
                    proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.32, inlinePhase: false))
                    proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.27, inlinePhase: false))
                    proseNotesCard(notes, spec: NotesScaleSpec(scale: 0.22, inlinePhase: false))
                }
            }
        }
    }

    private func phasedNotesCard(timeline: BakingProcessTimeline, spec: NotesScaleSpec) -> some View {
        let entries = timeline.entries
        let showTimeline = timeline.hasTimeline

        return VStack(alignment: .leading, spacing: spec.headerSpacing) {
            HStack(spacing: 4) {
                Image(systemName: "list.number")
                    .font(.system(size: spec.headerIconSize, weight: .bold))
                    .foregroundStyle(accentAmber)

                Text("BAKER'S PROCESS & NOTES")
                    .font(.system(size: spec.headerFontSize, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(accentAmber)

                Spacer()

                if let totalLabel = timeline.formattedTotalDuration {
                    HStack(spacing: max(1.5, 2.5 * spec.scale)) {
                        Image(systemName: "clock")
                            .font(.system(size: max(4.0, spec.pillFontSize - 0.4), weight: .semibold))
                        Text(totalLabel)
                            .font(.system(size: spec.pillFontSize, weight: .bold).monospacedDigit())
                    }
                    .foregroundStyle(accentBrown)
                    .padding(.horizontal, max(3.5, 5 * spec.scale))
                    .padding(.vertical, max(0.8, 1.5 * spec.scale))
                    .background(accentAmber.opacity(0.12), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(entries, id: \.stepIndex) { entry in
                    let index = entry.stepIndex
                    let step = entry.step
                    let isFirst = index == 0
                    let isLast = index == entries.count - 1
                    let topPad: CGFloat = isFirst ? 0 : spec.rowSpacing
                    let bottomPad: CGFloat = isLast ? 0 : spec.rowSpacing
                    let badgeTopOffset: CGFloat = topPad + (spec.inlinePhase ? 0.2 : 0.4)
                    let badgeCenterY: CGFloat = badgeTopOffset + (spec.badgeSize / 2.0)

                    HStack(alignment: .top, spacing: spec.horizontalGap) {
                        if showTimeline {
                            VStack(alignment: .trailing, spacing: max(0.3, 0.7 * spec.scale)) {
                                Text(entry.formattedStartOffset)
                                    .font(.system(size: spec.timeFontSize, weight: .bold).monospacedDigit())
                                    .foregroundStyle(accentBrown)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.78)
                                if spec.showStepDuration, let dur = entry.formattedDuration {
                                    Text(dur)
                                        .font(.system(size: spec.durationFontSize, weight: .medium).monospacedDigit())
                                        .foregroundStyle(inkSecondary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                }
                            }
                            .frame(width: spec.timelineWidth, alignment: .trailing)
                            .padding(.top, badgeTopOffset + max(0, (spec.badgeSize - spec.timeFontSize) * 0.22))
                            .padding(.bottom, bottomPad)
                        }

                        // Step badge with continuous vertical timeline rail connecting phases
                        Color.clear
                            .frame(width: spec.badgeSize)
                            .frame(minHeight: badgeTopOffset + spec.badgeSize + bottomPad, maxHeight: .infinity)
                            .overlay(alignment: .top) {
                                ZStack(alignment: .top) {
                                    if showTimeline && entries.count > 1 {
                                        if !isFirst {
                                            Rectangle()
                                                .fill(accentAmber.opacity(0.34))
                                                .frame(width: spec.railWidth, height: badgeCenterY)
                                        }
                                        if !isLast {
                                            Rectangle()
                                                .fill(accentAmber.opacity(0.34))
                                                .frame(width: spec.railWidth)
                                                .frame(maxHeight: .infinity)
                                                .padding(.top, badgeCenterY)
                                        }
                                    }

                                    Text("\(index + 1)")
                                        .font(.system(size: spec.badgeFontSize, weight: .bold).monospacedDigit())
                                        .foregroundStyle(accentAmber)
                                        .frame(width: spec.badgeSize, height: spec.badgeSize)
                                        .background(
                                            Circle()
                                                .fill(Color.white)
                                                .overlay(Circle().fill(accentAmber.opacity(0.14)))
                                        )
                                        .overlay(Circle().stroke(accentAmber.opacity(0.30), lineWidth: 0.5))
                                        .padding(.top, badgeTopOffset)
                                }
                                .frame(width: spec.badgeSize, alignment: .top)
                                .frame(maxHeight: .infinity, alignment: .top)
                            }

                        let phaseTitle = step.phase.trimmingCharacters(in: .whitespacesAndNewlines)
                        VStack(alignment: .leading, spacing: 0) {
                            Group {
                                if spec.inlinePhase {
                                    inlinePhaseText(phase: phaseTitle, instruction: step.instruction, spec: spec)
                                        .lineSpacing(spec.lineSpacing)
                                        .fixedSize(horizontal: false, vertical: true)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    VStack(alignment: .leading, spacing: max(0.4, 0.8 * spec.scale)) {
                                        if !phaseTitle.isEmpty {
                                            Text(phaseTitle.uppercased())
                                                .font(.system(size: spec.phaseFontSize, weight: .bold))
                                                .tracking(0.3)
                                                .foregroundStyle(accentTeal)
                                        }
                                        Text(step.instruction)
                                            .font(.system(size: spec.bodyFontSize))
                                            .foregroundStyle(inkPrimary)
                                            .lineSpacing(spec.lineSpacing)
                                            .fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                }
                            }
                            .padding(.top, topPad)
                            .padding(.bottom, bottomPad)

                            if !isLast {
                                Rectangle()
                                    .fill(ruleLight.opacity(0.55))
                                    .frame(height: 0.45)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(spec.innerPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 5.5))
            .overlay(RoundedRectangle(cornerRadius: 5.5).stroke(ruleLight.opacity(0.75), lineWidth: 0.6))
        }
        .padding(spec.outerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(notesCardSurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(accentAmber.opacity(0.32), lineWidth: 0.8))
    }

    private func inlinePhaseText(phase: String, instruction: String, spec: NotesScaleSpec) -> Text {
        if phase.isEmpty {
            return Text(instruction)
                .font(.system(size: spec.bodyFontSize))
                .foregroundColor(inkPrimary)
        }
        return Text("\(phase.uppercased()): ")
            .font(.system(size: spec.phaseFontSize, weight: .bold))
            .foregroundColor(accentTeal)
            + Text(instruction)
                .font(.system(size: spec.bodyFontSize))
                .foregroundColor(inkPrimary)
    }

    private func proseNotesCard(_ notes: String, spec: NotesScaleSpec) -> some View {
        VStack(alignment: .leading, spacing: spec.headerSpacing) {
            HStack(spacing: 4) {
                Image(systemName: "note.text")
                    .font(.system(size: spec.headerIconSize, weight: .bold))
                    .foregroundStyle(accentAmber)

                Text("BAKER'S NOTES")
                    .font(.system(size: spec.headerFontSize, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(accentAmber)
            }

            Text(notes)
                .font(.system(size: spec.proseFontSize))
                .foregroundStyle(inkPrimary)
                .lineSpacing(spec.proseLineSpacing)
                .fixedSize(horizontal: false, vertical: true)
                .padding(spec.innerPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.white, in: RoundedRectangle(cornerRadius: 5.5))
                .overlay(RoundedRectangle(cornerRadius: 5.5).stroke(ruleLight.opacity(0.75), lineWidth: 0.6))
        }
        .padding(spec.outerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(notesCardSurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(accentAmber.opacity(0.32), lineWidth: 0.8))
    }

    // MARK: - Footer

    private var footerSection: some View {
        VStack(spacing: 3) {
            horizontalRule(color: ruleLight, height: 0.5)
            HStack {
                Text("BakerCalc · SFBI / Hamelman Baker's Math")
                Spacer()
                Text("A5 Template (2-Up on A4) · \(roundingMode.rawValue)")
            }
            .font(.system(size: 7))
            .foregroundStyle(inkSecondary)
        }
    }

    private func horizontalRule(color: Color, height: CGFloat) -> some View {
        GeometryReader { geo in
            Path { path in
                let y = height / 2
                path.move(to: CGPoint(x: 0, y: y))
                path.addLine(to: CGPoint(x: geo.size.width, y: y))
            }
            .stroke(color, lineWidth: height)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
    }
}

/// Companion A5 Fermentation & Bake Log template for the right half of an A4 sheet (optional layout mode).
/// Mirrors the header alignment, warm card design, numbered amber badges, teal phase headers, and dynamic baking
/// phases of `PrintableRecipeView` so both A5 halves form a cohesive bench spread.
struct PrintableBenchLogView: View {
    let recipeName: String
    let bakerNotes: String
    let bakingContext: BakingContext
    let loafCount: Int?
    let geometrySpec: BatchGeometrySpec?
    let roundingMode: WeightRoundingMode
    let solved: SolvedRecipe
    let date: Date

    private var styleTemplate: BreadStyleTemplate {
        BreadStyleRegistry.template(for: solved.breadStyle)
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.dateStyle = .medium
        df.timeStyle = .none
        return df
    }()

    private let inkPrimary = Color(red: 0.10, green: 0.10, blue: 0.11)
    private let inkSecondary = Color(red: 0.38, green: 0.38, blue: 0.41)
    private let ruleLight = Color(red: 0.78, green: 0.78, blue: 0.80)
    private let accentBrown = Color(red: 0.56, green: 0.29, blue: 0.06)
    private let accentAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    private let accentTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    private let cardSurface = Color(red: 0.986, green: 0.980, blue: 0.970)

    private struct BenchLogStage {
        let index: Int
        let title: String
        let startOffset: String?
        let duration: String?
    }

    private var parsedTimeline: BakingProcessTimeline? {
        guard let parsed = BakingProcessStep.parse(from: bakerNotes), !parsed.isEmpty else {
            return nil
        }
        return BakingProcessTimeline.build(from: parsed)
    }

    /// Timeline phases synchronized 1:1 with the recipe's formal baking phases when present,
    /// or smart dough-aware defaults (omitting Levain Build for straight-yeast doughs).
    private var timelineStages: [BenchLogStage] {
        if let timeline = parsedTimeline {
            return timeline.entries.map { entry in
                let trimmed = entry.step.phase.trimmingCharacters(in: .whitespacesAndNewlines)
                return BenchLogStage(
                    index: entry.stepIndex,
                    title: trimmed.isEmpty ? "Step \(entry.stepIndex + 1)" : trimmed,
                    startOffset: timeline.hasTimeline ? entry.formattedStartOffset : nil,
                    duration: timeline.hasTimeline ? entry.formattedDuration : nil
                )
            }
        }
        if solved.breadStyle != .sourdoughBread {
            return styleTemplate.defaultPhases.enumerated().map { idx, title in
                BenchLogStage(index: idx, title: title, startOffset: nil, duration: nil)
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
        return defaults.enumerated().map { idx, title in
            BenchLogStage(index: idx, title: title, startOffset: nil, duration: nil)
        }
    }

    private var hasSyncedRecipePhases: Bool {
        parsedTimeline != nil
    }

    var body: some View {
        let stages = timelineStages
        let dense = stages.count >= 7

        VStack(alignment: .leading, spacing: dense ? 7.5 : 9.0) {
            headerSection
                .layoutPriority(1)

            temperaturesStrip
                .layoutPriority(1)

            timelineCard(stages: stages)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            evaluationCard(compact: dense)
                .layoutPriority(1)

            footerSection
                .layoutPriority(1)
        }
        .frame(width: PrintableRecipeView.contentWidth, height: PrintableRecipeView.maxContentHeight, alignment: .topLeading)
        .background(Color.white)
        .foregroundStyle(inkPrimary)
        .environment(\.colorScheme, .light)
    }

    // MARK: - Header (Pixel-Aligned with PrintableRecipeView)

    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("FERMENTATION & BAKE LOG")
                    .font(.system(size: 7.5, weight: .bold))
                    .tracking(1.2)
                    .foregroundStyle(accentBrown)
                Text("·")
                    .font(.system(size: 7.5))
                    .foregroundStyle(inkSecondary)
                Text(Self.dateFormatter.string(from: date))
                    .font(.system(size: 7.5))
                    .foregroundStyle(inkSecondary)
                Spacer()
                Text("A5 BENCH LOG")
                    .font(.system(size: 7, weight: .semibold))
                    .tracking(0.8)
                    .foregroundStyle(inkSecondary)
            }

            HStack(alignment: .lastTextBaseline, spacing: 8) {
                Text(recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Untitled Bread Formula" : recipeName)
                    .font(.system(size: 16.5, weight: .bold))
                    .foregroundStyle(inkPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer()
                if let total = solved.totalDoughWeight?.value {
                    VStack(alignment: .trailing, spacing: 0.5) {
                        Text(roundingMode.formatGrams(total))
                            .font(.system(size: 13.5, weight: .bold).monospacedDigit())
                            .foregroundStyle(accentBrown)
                        let hydr = solved.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
                        if let count = loafCount, count > 1 {
                            Text("\(hydr) · \(count) × \(roundingMode.formatGrams(total / Double(count)))")
                                .font(.system(size: 8).monospacedDigit())
                                .foregroundStyle(inkSecondary)
                        } else {
                            Text("\(hydr) Hydration")
                                .font(.system(size: 7.5).monospacedDigit())
                                .foregroundStyle(inkSecondary)
                        }
                    }
                }
            }

            rule(color: accentBrown, height: 1.5)
                .padding(.top, 2)
        }
    }

    // MARK: - Temperatures Strip (Matches Metrics Strip Rhythm + Target Hints)

    private var temperaturesStrip: some View {
        let ambientTarget = BakingContext.formatTemperatureDisplay(bakingContext.ambientTempC)
        let waterTarget = BakingContext.formatTemperatureDisplay(bakingContext.waterTemperatureC)
        let retardTarget = BakingContext.formatTemperatureDisplay(bakingContext.coldRetardTempC)
        let hasAnyTarget = !ambientTarget.isEmpty || !waterTarget.isEmpty || !retardTarget.isEmpty

        return VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("TEMPERATURES (°C / °F)")
                    .font(.system(size: 7.2, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(accentBrown)
                Spacer()
                if hasAnyTarget {
                    Text("Planned targets shown in teal")
                        .font(.system(size: 6.5))
                        .foregroundStyle(accentTeal)
                }
            }

            HStack(spacing: 8) {
                temperatureField(label: "AMBIENT", target: ambientTarget)
                temperatureField(label: "FLOUR", target: "")
                temperatureField(label: "WATER", target: waterTarget)
                temperatureField(label: "DOUGH (FDT)", target: "")
                temperatureField(label: "RETARD", target: retardTarget)
                if let styleMetric = styleTemplate.styleMetricLabel {
                    temperatureField(label: styleMetric, target: "")
                }
            }
        }
    }

    private func temperatureField(label: String, target: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 2) {
                Text(label)
                    .font(.system(size: 6.2, weight: .semibold))
                    .tracking(0.3)
                    .foregroundStyle(inkSecondary)
                    .lineLimit(1)
                if !target.isEmpty {
                    Text(target)
                        .font(.system(size: 6.2, weight: .semibold).monospacedDigit())
                        .foregroundStyle(accentTeal)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
            }
            Spacer(minLength: 10)
                .frame(height: 11)
            Rectangle()
                .fill(ruleLight)
                .frame(height: 0.65)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Production Timeline Card (Visual & Content Parity with Baker's Process Card)

    private struct TimelineScaleSpec {
        let scale: CGFloat
        let singleLineRow: Bool

        var outerPadding: CGFloat { max(4.5, 7.5 * scale) }
        var headerSpacing: CGFloat { max(2.5, 5.0 * scale) }
        var innerPadding: CGFloat { max(4.0, 7.0 * scale) }
        var rowSpacing: CGFloat { max(2.0, (singleLineRow ? 3.5 : 5.0) * scale) }
        var badgeSize: CGFloat { max(9.5, 13.5 * scale) }
        var badgeFont: CGFloat { max(5.5, 7.2 * scale) }
        var timelineWidth: CGFloat { max(24.0, (singleLineRow ? 26.0 : 32.0) * scale) }
        var timeFont: CGFloat { max(5.4, 6.8 * scale) }
        var durationFont: CGFloat { max(4.8, 5.8 * scale) }
        var railWidth: CGFloat { max(0.75, 1.0 * scale) }
        var phaseFont: CGFloat { max(5.8, 7.0 * scale) }
        var fieldLabelFont: CGFloat { max(5.5, 6.7 * scale) }
        var notesLineGap: CGFloat { max(5.0, 9.0 * scale) }
    }

    private func timelineCard(stages: [BenchLogStage]) -> some View {
        let totalDuration = parsedTimeline?.formattedTotalDuration
        return ViewThatFits(in: .vertical) {
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 1.00, singleLineRow: false))
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 0.90, singleLineRow: false))
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 0.80, singleLineRow: false))
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 0.72, singleLineRow: false))
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 0.90, singleLineRow: true))
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 0.78, singleLineRow: true))
            timelineCardContent(stages: stages, totalDuration: totalDuration, spec: TimelineScaleSpec(scale: 0.65, singleLineRow: true))
        }
    }

    private func timelineCardContent(stages: [BenchLogStage], totalDuration: String?, spec: TimelineScaleSpec) -> some View {
        let showRelativeTimeline = stages.contains { $0.startOffset != nil }

        return VStack(alignment: .leading, spacing: spec.headerSpacing) {
            HStack(spacing: 4) {
                Image(systemName: "clock")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(accentAmber)

                Text("PRODUCTION TIMELINE")
                    .font(.system(size: 7.2, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(accentAmber)

                Spacer()

                if let totalDuration {
                    HStack(spacing: 2.5) {
                        Image(systemName: "clock")
                            .font(.system(size: 5.8, weight: .semibold))
                        Text(totalDuration)
                            .font(.system(size: 6.2, weight: .bold).monospacedDigit())
                    }
                    .foregroundStyle(accentBrown)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(accentAmber.opacity(0.12), in: Capsule())
                }
            }

            VStack(alignment: .leading, spacing: 0) {
                ForEach(stages, id: \.index) { stage in
                    let index = stage.index
                    let isFirst = index == 0
                    let isLast = index == stages.count - 1
                    let topPad: CGFloat = isFirst ? 0 : spec.rowSpacing
                    let bottomPad: CGFloat = isLast ? 0 : spec.rowSpacing

                    if spec.singleLineRow {
                        HStack(alignment: .bottom, spacing: 5) {
                            if showRelativeTimeline {
                                Text(stage.startOffset ?? "")
                                    .font(.system(size: spec.timeFont, weight: .bold).monospacedDigit())
                                    .foregroundStyle(accentBrown)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                                    .frame(width: spec.timelineWidth, alignment: .trailing)
                            }

                            phaseBadge(number: index + 1, spec: spec)

                            Text(stage.title.uppercased())
                                .font(.system(size: spec.phaseFont, weight: .bold))
                                .tracking(0.25)
                                .foregroundStyle(accentTeal)
                                .lineLimit(1)
                                .minimumScaleFactor(0.78)
                                .frame(width: showRelativeTimeline ? 86 : 96, alignment: .leading)

                            Text("Time")
                                .font(.system(size: spec.fieldLabelFont))
                                .foregroundStyle(inkSecondary)
                            Rectangle()
                                .fill(ruleLight)
                                .frame(width: 34, height: 0.6)
                                .padding(.bottom, 1.5)

                            Text("Notes")
                                .font(.system(size: spec.fieldLabelFont))
                                .foregroundStyle(inkSecondary)
                            Rectangle()
                                .fill(ruleLight)
                                .frame(maxWidth: .infinity)
                                .frame(height: 0.6)
                                .padding(.bottom, 1.5)
                        }
                        .padding(.top, topPad + 1)
                        .padding(.bottom, bottomPad + 1)

                        if !isLast {
                            Rectangle()
                                .fill(ruleLight.opacity(0.55))
                                .frame(height: 0.45)
                        }
                    } else {
                        let badgeTopOffset: CGFloat = topPad + 0.5
                        let badgeCenterY: CGFloat = badgeTopOffset + (spec.badgeSize / 2.0)

                        HStack(alignment: .top, spacing: 5.5) {
                            if showRelativeTimeline {
                                VStack(alignment: .trailing, spacing: max(0.3, 0.8 * spec.scale)) {
                                    Text(stage.startOffset ?? "")
                                        .font(.system(size: spec.timeFont, weight: .bold).monospacedDigit())
                                        .foregroundStyle(accentBrown)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.78)
                                    if let dur = stage.duration {
                                        Text(dur)
                                            .font(.system(size: spec.durationFont, weight: .medium).monospacedDigit())
                                            .foregroundStyle(inkSecondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)
                                    }
                                }
                                .frame(width: spec.timelineWidth, alignment: .trailing)
                                .padding(.top, badgeTopOffset + max(0, (spec.badgeSize - spec.timeFont) * 0.22))
                                .padding(.bottom, bottomPad)
                            }

                            Color.clear
                                .frame(width: spec.badgeSize)
                                .frame(minHeight: badgeTopOffset + spec.badgeSize + bottomPad, maxHeight: .infinity)
                                .overlay(alignment: .top) {
                                    ZStack(alignment: .top) {
                                        if showRelativeTimeline && stages.count > 1 {
                                            if !isFirst {
                                                Rectangle()
                                                    .fill(accentAmber.opacity(0.34))
                                                    .frame(width: spec.railWidth, height: badgeCenterY)
                                            }
                                            if !isLast {
                                                Rectangle()
                                                    .fill(accentAmber.opacity(0.34))
                                                    .frame(width: spec.railWidth)
                                                    .frame(maxHeight: .infinity)
                                                    .padding(.top, badgeCenterY)
                                            }
                                        }

                                        phaseBadge(number: index + 1, spec: spec)
                                            .padding(.top, badgeTopOffset)
                                    }
                                    .frame(width: spec.badgeSize, alignment: .top)
                                    .frame(maxHeight: .infinity, alignment: .top)
                                }

                            VStack(alignment: .leading, spacing: 0) {
                                VStack(alignment: .leading, spacing: spec.notesLineGap) {
                                    // Line 1: Phase Title + Time + Temp/Rise write-ins
                                    HStack(alignment: .bottom, spacing: 4.5) {
                                        Text(stage.title.uppercased())
                                            .font(.system(size: spec.phaseFont, weight: .bold))
                                            .tracking(0.3)
                                            .foregroundStyle(accentTeal)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.78)

                                        Spacer(minLength: 3)

                                        Text("Time:")
                                            .font(.system(size: spec.fieldLabelFont))
                                            .foregroundStyle(inkSecondary)
                                        Rectangle()
                                            .fill(ruleLight)
                                            .frame(width: showRelativeTimeline ? 34 : 40, height: 0.6)
                                            .padding(.bottom, 1)

                                        Text("Temp/Rise:")
                                            .font(.system(size: spec.fieldLabelFont))
                                            .foregroundStyle(inkSecondary)
                                        Rectangle()
                                            .fill(ruleLight)
                                            .frame(width: showRelativeTimeline ? 38 : 44, height: 0.6)
                                            .padding(.bottom, 1)
                                    }

                                    // Line 2: Full-width pen write-in line for phase observations
                                    HStack(alignment: .bottom, spacing: 4) {
                                        Text("Notes:")
                                            .font(.system(size: spec.fieldLabelFont))
                                            .foregroundStyle(inkSecondary)
                                        Rectangle()
                                            .fill(ruleLight.opacity(0.85))
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 0.6)
                                            .padding(.bottom, 1)
                                    }
                                }
                                .padding(.top, topPad)
                                .padding(.bottom, bottomPad)

                                if !isLast {
                                    Rectangle()
                                        .fill(ruleLight.opacity(0.55))
                                        .frame(height: 0.45)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(spec.innerPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 5.5))
            .overlay(RoundedRectangle(cornerRadius: 5.5).stroke(ruleLight.opacity(0.75), lineWidth: 0.6))
        }
        .padding(spec.outerPadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(accentAmber.opacity(0.32), lineWidth: 0.8))
    }

    private func phaseBadge(number: Int, spec: TimelineScaleSpec) -> some View {
        Text("\(number)")
            .font(.system(size: spec.badgeFont, weight: .bold).monospacedDigit())
            .foregroundStyle(accentAmber)
            .frame(width: spec.badgeSize, height: spec.badgeSize)
            .background(
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().fill(accentAmber.opacity(0.14)))
            )
            .overlay(Circle().stroke(accentAmber.opacity(0.30), lineWidth: 0.5))
    }

    // MARK: - Bake Evaluation & Next-Bake Adjustments Card

    private func evaluationCard(compact: Bool) -> some View {
        let lineCount = compact ? 3 : 4
        let lineGap: CGFloat = compact ? 13 : 15

        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Image(systemName: "checklist")
                    .font(.system(size: 7, weight: .bold))
                    .foregroundStyle(accentAmber)

                Text("BAKE EVALUATION & ADJUSTMENTS")
                    .font(.system(size: 7.2, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(accentAmber)

                Spacer()

                if hasSyncedRecipePhases {
                    Text("SYNCED TO PROCESS")
                        .font(.system(size: 5.8, weight: .semibold))
                        .tracking(0.3)
                        .foregroundStyle(inkSecondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                // Quick pen-friendly style-matched rating checkboxes
                HStack(spacing: 8) {
                    let dims = Array(styleTemplate.evaluationDimensions.prefix(3))
                    ForEach(Array(dims.enumerated()), id: \.element.id) { idx, dim in
                        if idx > 0 {
                            Rectangle()
                                .fill(ruleLight.opacity(0.6))
                                .frame(width: 0.5, height: 18)
                        }
                        evaluationCheckGroup(
                            title: dim.title.components(separatedBy: " ").first ?? dim.title,
                            options: dim.printOptions
                        )
                    }
                }

                Rectangle()
                    .fill(ruleLight.opacity(0.55))
                    .frame(height: 0.45)

                VStack(alignment: .leading, spacing: lineGap) {
                    HStack(alignment: .bottom, spacing: 4) {
                        Text("Next bake tweaks:")
                            .font(.system(size: 6.7, weight: .medium))
                            .foregroundStyle(inkSecondary)
                        Rectangle()
                            .fill(ruleLight.opacity(0.85))
                            .frame(maxWidth: .infinity)
                            .frame(height: 0.6)
                            .padding(.bottom, 1)
                    }

                    ForEach(0..<(lineCount - 1), id: \.self) { _ in
                        Rectangle()
                            .fill(ruleLight.opacity(0.85))
                            .frame(maxWidth: .infinity)
                            .frame(height: 0.6)
                    }
                }
                .padding(.top, 2)
            }
            .padding(7)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 5.5))
            .overlay(RoundedRectangle(cornerRadius: 5.5).stroke(ruleLight.opacity(0.75), lineWidth: 0.6))
        }
        .padding(7.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(cardSurface, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(accentAmber.opacity(0.32), lineWidth: 0.8))
    }

    private func evaluationCheckGroup(title: String, options: [String]) -> some View {
        VStack(alignment: .leading, spacing: 2.5) {
            Text(title)
                .font(.system(size: 6.0, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(accentTeal)
            HStack(spacing: 4.5) {
                ForEach(options, id: \.self) { option in
                    HStack(spacing: 2) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .stroke(ruleLight, lineWidth: 0.7)
                            .frame(width: 6.5, height: 6.5)
                        Text(option)
                            .font(.system(size: 6.3))
                            .foregroundStyle(inkPrimary)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Footer (Pixel-Aligned with PrintableRecipeView)

    private var footerSection: some View {
        VStack(spacing: 3) {
            rule(color: ruleLight, height: 0.5)
            HStack {
                Text("BakerCalc · Fermentation & Bake Log")
                Spacer()
                Text("A5 Template (2-Up on A4) · \(roundingMode.rawValue)")
            }
            .font(.system(size: 7))
            .foregroundStyle(inkSecondary)
        }
    }

    private func rule(color: Color, height: CGFloat) -> some View {
        Rectangle()
            .fill(color)
            .frame(maxWidth: .infinity)
            .frame(height: height)
    }
}
