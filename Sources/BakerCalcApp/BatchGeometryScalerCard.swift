import SwiftUI
import BakerCalcCore

private extension Color {
    static let scalerAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let scalerTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let scalerCard = Color(nsColor: .controlBackgroundColor)
    static let scalerBorder = Color(nsColor: .separatorColor)
}

/// Style-adaptive batch scaling & geometry card supporting:
/// - Unit Count × Target Piece Weight (Loaves, Baguettes, Bagels, Flatbreads, Buns)
/// - Pizza Round Balls (Balls × Diameter Ø cm × Thickness g/cm² + Waste Margin %)
/// - Pan Pizza & Focaccia Pan Area (Rectangular L×W cm or Round Ø cm × g/cm²)
/// - Loaf Tin / Pullman Volume (L×W×H cm or ml volume × g/cm³ fill ratio)
/// alongside direct Target Total Dough Weight backwards scaling.
struct BatchGeometryScalerCard: View {
    @Bindable var viewModel: RecipeViewModel
    let solved: SolvedRecipe

    private var template: BreadStyleTemplate {
        viewModel.activeTemplate
    }

    private var specBinding: Binding<BatchGeometrySpec> {
        Binding(
            get: { viewModel.geometrySpec ?? template.defaultGeometrySpec },
            set: { viewModel.geometrySpec = $0 }
        )
    }

    var body: some View {
        let spec = specBinding.wrappedValue
        let recommendedTotal = BatchGeometryCalculator.recommendedTotalDoughWeight(for: spec)
        let perUnitWeight = BatchGeometryCalculator.singleUnitWeightGrams(for: spec)

        VStack(alignment: .leading, spacing: 10) {
            // Header + mode switcher when template supports multiple geometry scalers
            HStack(spacing: 8) {
                Label("BATCH SCALE & \(scalerHeaderSuffix(for: spec.mode))", systemImage: scalerIcon(for: spec.mode))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if template.supportedGeometryModes.count > 1 {
                    Picker("Scaler Mode", selection: Binding(
                        get: { spec.mode },
                        set: { newMode in
                            var updated = spec
                            updated.mode = newMode
                            if updated.densityFactor == nil || newMode != spec.mode {
                                updated.densityFactor = defaultDensity(for: newMode)
                            }
                            if newMode == .pizzaPan && (updated.lengthCm == nil || updated.widthCm == nil) {
                                updated.lengthCm = 40; updated.widthCm = 30
                            } else if newMode == .focacciaPan && !updated.isRoundPan && (updated.lengthCm == nil || updated.widthCm == nil) {
                                updated.lengthCm = 40; updated.widthCm = 30
                            } else if newMode == .tinVolume && updated.directVolumeCm3 == nil && updated.lengthCm == nil {
                                updated.lengthCm = 23; updated.widthCm = 10; updated.heightCm = 10; updated.directVolumeCm3 = 2300
                            } else if newMode == .pizzaRound && updated.diameterCm == nil {
                                updated.diameterCm = 30
                            }
                            viewModel.geometrySpec = updated
                        }
                    )) {
                        ForEach(template.supportedGeometryModes) { mode in
                            Text(shortModeLabel(mode)).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                }
            }

            // Style-specific geometry controls
            switch spec.mode {
            case .pieceCount:
                pieceCountControls(spec: spec)
            case .pizzaRound:
                pizzaRoundControls(spec: spec)
            case .pizzaPan, .focacciaPan:
                panAreaControls(spec: spec)
            case .tinVolume:
                tinVolumeControls(spec: spec)
            }

            // Recommended total bar + 1-click Apply to Target Dough Weight
            if let recommendedTotal, recommendedTotal > 0 {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(spacing: 5) {
                            Text("Geometry Target:")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text(viewModel.roundingMode.formatGrams(recommendedTotal))
                                .font(.caption.weight(.bold).monospacedDigit())
                                .foregroundStyle(Color.scalerTeal)
                            if let perUnitWeight, spec.unitCount > 1 {
                                Text("(\(spec.unitCount) × \(viewModel.roundingMode.formatGrams(perUnitWeight)))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if let area = BatchGeometryCalculator.singleUnitAreaCm2(for: spec) {
                            Text("Area: \(Int(area.rounded())) cm² · Density: \(String(format: "%.2f g/cm²", spec.densityFactor ?? 0))")
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        } else if let vol = BatchGeometryCalculator.singleUnitVolumeCm3(for: spec) {
                            Text("Volume: \(Int(vol.rounded())) ml · Fill: \(String(format: "%.2f g/cm³", spec.densityFactor ?? 0))")
                                .font(.system(size: 9.5).monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }

                    Spacer()

                    let alreadyApplied = abs((RecipeViewModel.parseNumber(viewModel.targetDoughWeightText) ?? -1) - recommendedTotal) < 1.0 && viewModel.flourGramsText.isEmpty
                    Button(alreadyApplied ? "Scaled ✓" : "Scale to \(Int(recommendedTotal.rounded())) g") {
                        viewModel.applyGeometrySpecToTargetDoughWeight()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(alreadyApplied ? .scalerTeal : .scalerAmber)
                    .controlSize(.mini)
                    .help("Clears Flour (g) and sets Target Dough Weight to \(Int(recommendedTotal.rounded())) g so every ingredient scales cleanly")
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.scalerTeal.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
            }

            Divider()

            // Direct Target Total Dough Weight field (bidirectional backwards scaling)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TARGET BASE DOUGH WEIGHT")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("Clear Flour (g) to scale backwards from target dough")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                HStack(spacing: 4) {
                    ZStack(alignment: .trailing) {
                        if viewModel.targetDoughWeightText.isEmpty, let calc = solved.totalDoughWeight?.value {
                            Text(viewModel.roundingMode.formatGrams(calc))
                                .font(.body.monospacedDigit())
                                .foregroundStyle(Color.scalerTeal)
                                .lineLimit(1)
                                .allowsHitTesting(false)
                        }
                        TextField("", text: $viewModel.targetDoughWeightText)
                            .textFieldStyle(.plain)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .font(.body)
                    }
                    if !viewModel.targetDoughWeightText.isEmpty {
                        Text("g")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Button {
                            viewModel.targetDoughWeightText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .frame(width: 126, height: 28)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(!viewModel.targetDoughWeightText.isEmpty ? Color.scalerAmber.opacity(0.6) : Color.scalerBorder.opacity(0.8), lineWidth: 1)
                )
            }
        }
        .padding(14)
        .background(Color.scalerCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.scalerBorder.opacity(0.6), lineWidth: 1))
    }

    // MARK: - Mode 1: Piece Count × Unit Weight

    private func pieceCountControls(spec: BatchGeometrySpec) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(template.unitLabelPlural.uppercased())
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                Stepper(value: Binding(
                    get: { spec.unitCount },
                    set: { newCount in
                        var copy = spec
                        copy.unitCount = max(1, newCount)
                        viewModel.geometrySpec = copy
                        viewModel.loafCountText = "\(copy.unitCount)"
                    }
                ), in: 1...60) {
                    Text("\(spec.unitCount)")
                        .font(.callout.monospacedDigit().weight(.semibold))
                }
                .controlSize(.small)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("TARGET PER \(template.unitLabelSingular.uppercased()) (G)")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
                TextField(
                    "e.g. \(Int(template.defaultGeometrySpec.targetPieceWeightGrams ?? 500))",
                    text: optionalDoubleBinding(get: { spec.targetPieceWeightGrams }, set: { val in
                        var copy = spec
                        copy.targetPieceWeightGrams = val
                        viewModel.geometrySpec = copy
                    })
                )
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .font(.caption)
                .frame(width: 96)
            }

            Spacer()
        }
    }

    // MARK: - Mode 2: Pizza Round Balls & Diameter

    private func pizzaRoundControls(spec: BatchGeometrySpec) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("BALLS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { spec.unitCount },
                        set: { newCount in
                            var copy = spec
                            copy.unitCount = max(1, newCount)
                            viewModel.geometrySpec = copy
                            viewModel.loafCountText = "\(copy.unitCount)"
                        }
                    ), in: 1...40) {
                        Text("\(spec.unitCount)")
                            .font(.callout.monospacedDigit().weight(.semibold))
                    }
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("DIAMETER (CM)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("30", text: optionalDoubleBinding(get: { spec.diameterCm }, set: { val in
                        var copy = spec
                        copy.diameterCm = val
                        viewModel.geometrySpec = copy
                    }))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .font(.caption)
                    .frame(width: 64)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("BOWL LOSS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Picker("Margin", selection: Binding(
                        get: { Int(spec.wasteMarginPercent.rounded()) },
                        set: { newVal in
                            var copy = spec
                            copy.wasteMarginPercent = Double(newVal)
                            viewModel.geometrySpec = copy
                        }
                    )) {
                        Text("0%").tag(0)
                        Text("+2%").tag(2)
                        Text("+4%").tag(4)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .controlSize(.mini)
                    .frame(width: 104)
                }
            }

            // Thickness presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(BatchGeometryCalculator.pizzaRoundThicknessPresets) { preset in
                        let isSel = abs((spec.densityFactor ?? -1) - preset.value) < 0.015
                        Button(preset.label) {
                            var copy = spec
                            copy.densityFactor = preset.value
                            if copy.diameterCm == nil { copy.diameterCm = 30 }
                            viewModel.geometrySpec = copy
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: isSel ? .semibold : .regular))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(isSel ? Color.scalerAmber.opacity(0.20) : Color.secondary.opacity(0.10), in: Capsule())
                        .foregroundStyle(isSel ? Color.scalerAmber : .secondary)
                        .help(preset.detail)
                    }
                }
            }
        }
    }

    // MARK: - Mode 3: Pan Pizza & Focaccia Pan Area

    private func panAreaControls(spec: BatchGeometrySpec) -> some View {
        let densityPresets = (spec.mode == .pizzaPan)
            ? BatchGeometryCalculator.pizzaPanThicknessPresets
            : BatchGeometryCalculator.focacciaDensityPresets

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("PANS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { spec.unitCount },
                        set: { newCount in
                            var copy = spec
                            copy.unitCount = max(1, newCount)
                            viewModel.geometrySpec = copy
                            viewModel.loafCountText = "\(copy.unitCount)"
                        }
                    ), in: 1...20) {
                        Text("\(spec.unitCount)")
                            .font(.callout.monospacedDigit().weight(.semibold))
                    }
                    .controlSize(.small)
                }

                if spec.mode == .focacciaPan && spec.isRoundPan {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("DIAMETER Ø (CM)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("30", text: optionalDoubleBinding(get: { spec.diameterCm }, set: { val in
                            var copy = spec
                            copy.diameterCm = val
                            viewModel.geometrySpec = copy
                        }))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .font(.caption)
                        .frame(width: 72)
                    }
                } else {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("WIDTH (CM)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("30", text: optionalDoubleBinding(get: { spec.widthCm }, set: { val in
                            var copy = spec
                            copy.widthCm = val
                            viewModel.geometrySpec = copy
                        }))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .font(.caption)
                        .frame(width: 60)
                    }

                    Text("×")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 12)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("LENGTH (CM)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(.secondary)
                        TextField("40", text: optionalDoubleBinding(get: { spec.lengthCm }, set: { val in
                            var copy = spec
                            copy.lengthCm = val
                            viewModel.geometrySpec = copy
                        }))
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .font(.caption)
                        .frame(width: 60)
                    }
                }

                Spacer()
            }

            // Quick pan dimension presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(BatchGeometryCalculator.focacciaAndPizzaPanPresets) { pan in
                        if spec.mode == .pizzaPan && pan.isRound {
                            EmptyView()
                        } else {
                            Button(pan.label) {
                                var copy = spec
                                copy.isRoundPan = pan.isRound
                                copy.diameterCm = pan.diameterCm
                                copy.lengthCm = pan.lengthCm
                                copy.widthCm = pan.widthCm
                                viewModel.geometrySpec = copy
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2.5)
                            .background(Color.secondary.opacity(0.10), in: Capsule())
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            // Density / thickness presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(densityPresets) { preset in
                        let isSel = abs((spec.densityFactor ?? -1) - preset.value) < 0.02
                        Button(preset.label) {
                            var copy = spec
                            copy.densityFactor = preset.value
                            viewModel.geometrySpec = copy
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: isSel ? .semibold : .regular))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(isSel ? Color.scalerAmber.opacity(0.20) : Color.secondary.opacity(0.10), in: Capsule())
                        .foregroundStyle(isSel ? Color.scalerAmber : .secondary)
                        .help(preset.detail)
                    }
                }
            }
        }
    }

    // MARK: - Mode 4: Tin / Pullman Volume

    private func tinVolumeControls(spec: BatchGeometrySpec) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("TINS")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Stepper(value: Binding(
                        get: { spec.unitCount },
                        set: { newCount in
                            var copy = spec
                            copy.unitCount = max(1, newCount)
                            viewModel.geometrySpec = copy
                            viewModel.loafCountText = "\(copy.unitCount)"
                        }
                    ), in: 1...16) {
                        Text("\(spec.unitCount)")
                            .font(.callout.monospacedDigit().weight(.semibold))
                    }
                    .controlSize(.small)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("L (CM)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("23", text: optionalDoubleBinding(get: { spec.lengthCm }, set: { val in
                        var copy = spec
                        copy.lengthCm = val
                        copy.directVolumeCm3 = nil
                        viewModel.geometrySpec = copy
                    }))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .font(.caption)
                    .frame(width: 48)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("W (CM)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("10", text: optionalDoubleBinding(get: { spec.widthCm }, set: { val in
                        var copy = spec
                        copy.widthCm = val
                        copy.directVolumeCm3 = nil
                        viewModel.geometrySpec = copy
                    }))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .font(.caption)
                    .frame(width: 48)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("H (CM)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField("10", text: optionalDoubleBinding(get: { spec.heightCm }, set: { val in
                        var copy = spec
                        copy.heightCm = val
                        copy.directVolumeCm3 = nil
                        viewModel.geometrySpec = copy
                    }))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .font(.caption)
                    .frame(width: 48)
                }
            }

            // Tin dimension presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(BatchGeometryCalculator.tinPresets) { tin in
                        Button(tin.label) {
                            var copy = spec
                            copy.lengthCm = tin.lengthCm
                            copy.widthCm = tin.widthCm
                            copy.heightCm = tin.heightCm
                            copy.directVolumeCm3 = tin.volumeCm3
                            viewModel.geometrySpec = copy
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10))
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2.5)
                        .background(Color.secondary.opacity(0.10), in: Capsule())
                        .foregroundStyle(.secondary)
                    }
                }
            }

            // Fill density presets
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(BatchGeometryCalculator.tinVolumeDensityPresets) { preset in
                        let isSel = abs((spec.densityFactor ?? -1) - preset.value) < 0.015
                        Button(preset.label) {
                            var copy = spec
                            copy.densityFactor = preset.value
                            viewModel.geometrySpec = copy
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: isSel ? .semibold : .regular))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(isSel ? Color.scalerAmber.opacity(0.20) : Color.secondary.opacity(0.10), in: Capsule())
                        .foregroundStyle(isSel ? Color.scalerAmber : .secondary)
                        .help(preset.detail)
                    }
                }
            }
        }
    }

    // MARK: - Helpers

    private func optionalDoubleBinding(get: @escaping () -> Double?, set: @escaping (Double?) -> Void) -> Binding<String> {
        Binding(
            get: { get().map { RecipeViewModel.formatEditableNumber($0, maxDecimals: 1) } ?? "" },
            set: { text in
                set(RecipeViewModel.parseNumber(text))
            }
        )
    }

    private func scalerHeaderSuffix(for mode: BatchGeometryMode) -> String {
        switch mode {
        case .pieceCount: return "\(template.unitLabelPlural.uppercased())"
        case .pizzaRound: return "DOUGH BALLS"
        case .pizzaPan: return "PAN PIZZA"
        case .focacciaPan: return "PAN AREA"
        case .tinVolume: return "TIN VOLUME"
        }
    }

    private func scalerIcon(for mode: BatchGeometryMode) -> String {
        switch mode {
        case .pieceCount: return "scalemass"
        case .pizzaRound: return "circle.dashed"
        case .pizzaPan, .focacciaPan: return "rectangle.dashed"
        case .tinVolume: return "cube"
        }
    }

    private func shortModeLabel(_ mode: BatchGeometryMode) -> String {
        switch mode {
        case .pieceCount: return "Piece Weight"
        case .pizzaRound: return "Round Balls"
        case .pizzaPan: return "Pan Pizza"
        case .focacciaPan: return "Pan Area"
        case .tinVolume: return "Tin Volume"
        }
    }

    private func defaultDensity(for mode: BatchGeometryMode) -> Double? {
        switch mode {
        case .pieceCount: return nil
        case .pizzaRound: return 0.37
        case .pizzaPan: return 0.58
        case .focacciaPan: return 0.65
        case .tinVolume: return viewModel.breadStyle == .ryeAndWholeGrain ? 0.45 : 0.26
        }
    }
}
