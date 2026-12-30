import SwiftUI
import BakerCalcCore

private extension Color {
    static let blendAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let blendWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let blendTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let blendSurface = Color(nsColor: .controlBackgroundColor)
    static let blendBorder = Color(nsColor: .separatorColor)
}

/// Interactive left-pane card for selecting one or more flours from the Flour Brand Properties Database
/// as part of the active recipe, with live percentage splits and gram previews.
struct RecipeFlourBlendCard: View {
    @Bindable var viewModel: RecipeViewModel
    let solved: SolvedRecipe

    var body: some View {
        @Bindable var ui = viewModel.flourUI
        let blend = viewModel.bakingContext.flourBlend
        let metrics = viewModel.bakingContext.flourBlendMetrics

        VStack(alignment: .leading, spacing: 10) {
            // Header
            HStack(spacing: 6) {
                Label("RECIPE FLOURS (DATABASE)", systemImage: "leaf")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                Spacer()

                if !blend.isEmpty {
                    let isBalanced = metrics.isComplete
                    HStack(spacing: 4) {
                        Circle()
                            .fill(isBalanced ? Color.blendTeal : Color.orange)
                            .frame(width: 6, height: 6)
                        Text(String(format: "%.0f%%", metrics.totalPercentage))
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(isBalanced ? Color.blendTeal : Color.orange)
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background((isBalanced ? Color.blendTeal : Color.orange).opacity(0.12), in: Capsule())
                }

                Button {
                    viewModel.openFlourDatabase(selecting: metrics.components.first?.flourID)
                } label: {
                    Label("Flour DB", systemImage: "leaf")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Open the Flour Brand Properties Database to view, add, modify, or delete flours (⇧⌘F)")
            }

            if blend.isEmpty {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No database flour selected")
                            .font(.callout.weight(.medium))
                        Text("Pick built-in or custom flours so BakerCalc computes per-flour weights and shares exact W, P/L, protein & ash specs with AI.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                    Button {
                        ui.isQuickPickerPresented = true
                    } label: {
                        Label("Select Flour", systemImage: "plus")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blendAmber)
                    .controlSize(.small)
                    .popover(isPresented: $ui.isQuickPickerPresented, arrowEdge: .trailing) {
                        FlourQuickPickerPopover(viewModel: viewModel) { flour, replaceAll in
                            if replaceAll {
                                viewModel.setSingleRecipeFlour(flour)
                            } else {
                                viewModel.addFlourToRecipe(flour)
                            }
                            ui.isQuickPickerPresented = false
                        }
                    }
                }
            } else {
                // Selected flour rows
                VStack(spacing: 7) {
                    ForEach(blend) { component in
                        RecipeFlourRow(
                            component: component,
                            totalFlourGrams: solved.totalFlour?.value,
                            roundingMode: viewModel.roundingMode,
                            onChangePercent: { newPct in
                                viewModel.updateRecipeFlourPercentage(componentID: component.id, percentage: newPct)
                            },
                            onInspect: {
                                viewModel.openFlourDatabase(selecting: component.flourID)
                            },
                            onRemove: {
                                viewModel.removeRecipeFlour(componentID: component.id)
                            }
                        )
                    }
                }

                // Quick 2-flour split ratios
                if blend.count == 2 {
                    HStack(spacing: 5) {
                        Text("Quick split:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        ForEach([90, 85, 80, 70, 50], id: \.self) { primary in
                            let isCurrent = abs(blend[0].percentage - Double(primary)) < 0.2 && abs(blend[1].percentage - Double(100 - primary)) < 0.2
                            Button("\(primary)/\(100 - primary)") {
                                viewModel.applyTwoFlourSplit(primaryPercent: Double(primary))
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: isCurrent ? .semibold : .regular).monospacedDigit())
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                isCurrent ? Color.blendAmber.opacity(0.20) : Color.secondary.opacity(0.10),
                                in: Capsule()
                            )
                            .foregroundStyle(isCurrent ? Color.blendAmber : .secondary)
                        }
                        Spacer()
                    }
                }

                // Balance warning if blend != 100%
                if !metrics.isComplete {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text(String(format: "Blend totals %.1f%% instead of 100%%.", metrics.totalPercentage))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Balance to 100%") {
                            viewModel.normalizeFlourBlendTo100()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                    .padding(7)
                    .background(Color.orange.opacity(0.10), in: RoundedRectangle(cornerRadius: 7))
                }

                // Weighted technical properties summary
                if !metrics.compositeSpecsSummary.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "sparkles")
                            .font(.caption2)
                            .foregroundStyle(Color.blendTeal)
                        Text(metrics.compositeSpecsSummary)
                            .font(.caption2.monospacedDigit().weight(.medium))
                            .foregroundStyle(Color.blendTeal)
                            .lineLimit(1)
                        Spacer()
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .background(Color.blendTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 6))
                }

                // Bottom action row
                HStack(spacing: 8) {
                    Button {
                        ui.isQuickPickerPresented = true
                    } label: {
                        Label("Add Flour to Blend", systemImage: "plus.circle")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .popover(isPresented: $ui.isQuickPickerPresented, arrowEdge: .trailing) {
                        FlourQuickPickerPopover(viewModel: viewModel) { flour, replaceAll in
                            if replaceAll {
                                viewModel.setSingleRecipeFlour(flour)
                            } else {
                                viewModel.addFlourToRecipe(flour)
                            }
                            ui.isQuickPickerPresented = false
                        }
                    }

                    Spacer()

                    Button("Clear") {
                        viewModel.clearRecipeFlours()
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
            }
        }
        .padding(14)
        .background(Color.blendSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(blend.isEmpty ? Color.blendBorder.opacity(0.6) : Color.blendTeal.opacity(0.35), lineWidth: 1)
        )
    }
}

private struct RecipeFlourRow: View {
    let component: RecipeFlourComponent
    let totalFlourGrams: Double?
    let roundingMode: WeightRoundingMode
    let onChangePercent: (Double) -> Void
    let onInspect: () -> Void
    let onRemove: () -> Void

    private var percentBinding: Binding<String> {
        Binding(
            get: { RecipeViewModel.formatEditableNumber(component.percentage, maxDecimals: 1) },
            set: { newValue in
                if let parsed = RecipeViewModel.parseNumber(newValue) {
                    onChangePercent(parsed)
                } else if newValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    onChangePercent(0)
                }
            }
        )
    }

    var body: some View {
        let flour = component.snapshot

        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(flour.displayName)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                    if !flour.classification.isEmpty {
                        Text(flour.classification)
                            .font(.system(size: 9.5, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.blendAmber.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.blendAmber)
                            .lineLimit(1)
                    }
                }
                HStack(spacing: 6) {
                    if !flour.compactSpecSummary.isEmpty {
                        Text(flour.compactSpecSummary)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if let tf = totalFlourGrams {
                        let g = tf * (component.percentage / 100.0)
                        Text("· \(roundingMode.formatGrams(g))")
                            .font(.caption2.weight(.semibold).monospacedDigit())
                            .foregroundStyle(Color.blendTeal)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            // Editable percentage field
            HStack(spacing: 2) {
                TextField("100", text: percentBinding)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .font(.caption.monospacedDigit().weight(.medium))
                    .frame(width: 40)
                Text("%")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.blendBorder.opacity(0.75), lineWidth: 1))

            Button(action: onInspect) {
                Image(systemName: "info.circle")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .help("Inspect or edit this flour in the Flour Database")

            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Remove from recipe")
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 7)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.blendBorder.opacity(0.45), lineWidth: 0.8))
    }
}

// MARK: - Inline Searchable Flour Picker Popover

struct FlourQuickPickerPopover: View {
    @Bindable var viewModel: RecipeViewModel
    let onSelect: (FlourProfile, _ replaceAll: Bool) -> Void

    private var ui: FlourUIState { viewModel.flourUI }

    private var countries: [String] {
        ["All"] + Array(Set(viewModel.flourDatabase.map(\.country).filter { !$0.isEmpty })).sorted()
    }

    private static func normalizeForSearch(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "œ", with: "oe")
    }

    private var matchingFlours: [FlourProfile] {
        let q = Self.normalizeForSearch(ui.quickPickerQuery.trimmingCharacters(in: .whitespacesAndNewlines))
        return viewModel.flourDatabase
            .filter { flour in
                if ui.quickPickerCountry != "All" && flour.country != ui.quickPickerCountry {
                    return false
                }
                guard !q.isEmpty else { return true }
                let text = Self.normalizeForSearch("\(flour.brand) \(flour.name) \(flour.country) \(flour.classification) \(flour.grainType.rawValue) \(flour.recommendedUses)")
                return text.contains(q)
            }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    var body: some View {
        @Bindable var bindableUI = viewModel.flourUI

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Select Flour from Database")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Manage DB…") {
                    ui.isQuickPickerPresented = false
                    viewModel.openFlourDatabase()
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("Search Caputo, Petra, T65, Adler, Shipton…", text: $bindableUI.quickPickerQuery)
                    .textFieldStyle(.plain)
                    .font(.callout)
                if !ui.quickPickerQuery.isEmpty {
                    Button { ui.quickPickerQuery = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.blendBorder.opacity(0.7), lineWidth: 1))

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 5) {
                    ForEach(countries, id: \.self) { country in
                        let isSel = ui.quickPickerCountry == country
                        Button(country) { ui.quickPickerCountry = country }
                            .buttonStyle(.plain)
                            .font(.caption2.weight(isSel ? .semibold : .regular))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(isSel ? Color.blendAmber.opacity(0.20) : Color.secondary.opacity(0.10), in: Capsule())
                            .foregroundStyle(isSel ? Color.blendAmber : .secondary)
                    }
                }
            }

            Divider()

            if matchingFlours.isEmpty {
                VStack(spacing: 8) {
                    Text("No flours match \"\(ui.quickPickerQuery)\"")
                        .font(.caption.weight(.medium))
                    Button {
                        let q = ui.quickPickerQuery
                        ui.isQuickPickerPresented = false
                        viewModel.openFlourWebSearch(prefillQuery: q)
                    } label: {
                        Label("AI Web Search for \"\(ui.quickPickerQuery)\"", systemImage: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.blendTeal)
                    .controlSize(.small)
                    Button("Open Flour Database") {
                        ui.isQuickPickerPresented = false
                        viewModel.openFlourDatabase()
                    }
                    .buttonStyle(.link)
                    .font(.caption2)
                }
                .frame(maxWidth: .infinity, minHeight: 140)
            } else {
                ScrollView {
                    LazyVStack(spacing: 5) {
                        ForEach(matchingFlours) { flour in
                            let alreadyAdded = viewModel.isFlourUsedInRecipe(flour.id)
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 5) {
                                        Text(flour.displayName)
                                            .font(.callout.weight(.medium))
                                            .lineLimit(1)
                                        if !flour.classification.isEmpty {
                                            Text(flour.classification)
                                                .font(.system(size: 9.5, weight: .medium))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(Color.secondary.opacity(0.12), in: Capsule())
                                                .foregroundStyle(.secondary)
                                        }
                                    }
                                    HStack(spacing: 5) {
                                        if !flour.country.isEmpty {
                                            Text(flour.country)
                                                .font(.caption2.weight(.medium))
                                                .foregroundStyle(Color.blendAmber)
                                        }
                                        if !flour.compactSpecSummary.isEmpty {
                                            Text(flour.country.isEmpty ? flour.compactSpecSummary : "· \(flour.compactSpecSummary)")
                                                .font(.caption2.monospacedDigit())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)

                                if alreadyAdded {
                                    Text("Added")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(Color.blendTeal)
                                } else {
                                    if !viewModel.bakingContext.flourBlend.isEmpty {
                                        Button("100%") {
                                            onSelect(flour, true)
                                        }
                                        .buttonStyle(.bordered)
                                        .controlSize(.mini)
                                        .help("Replace blend with 100% \(flour.displayName)")
                                    }

                                    Button(viewModel.bakingContext.flourBlend.isEmpty ? "Use" : "Add") {
                                        onSelect(flour, false)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.blendAmber)
                                    .controlSize(.mini)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color.blendSurface, in: RoundedRectangle(cornerRadius: 7))
                        }
                    }
                }
                .frame(maxHeight: 300)
            }
        }
        .padding(14)
        .frame(width: 410)
    }
}

// MARK: - Right-Pane Calculated Flour Blend & Technical Profile Card

struct FlourBlendAnalysisCard: View {
    @Bindable var viewModel: RecipeViewModel
    let solved: SolvedRecipe

    var body: some View {
        let metrics = viewModel.bakingContext.flourBlendMetrics
        let totalFlour = solved.totalFlour?.value
        let netFlour = solved.netFlour?.value

        VStack(alignment: .leading, spacing: 11) {
            VStack(alignment: .leading, spacing: 2) {
                Text("SELECTED FLOUR BLEND & TECHNICAL PROFILE")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.blendTeal)
                Text("Per-flour scaling & weighted rheological specs sent to AI Check and Baker Chat")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Table Header
            HStack {
                Text("Flour Brand & Type")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Total Flour")
                    .frame(width: 82, alignment: .trailing)
                if solved.hasLevain && netFlour != nil {
                    Text("Net Bowl")
                        .frame(width: 82, alignment: .trailing)
                }
                Text("Blend %")
                    .frame(width: 64, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            Divider()

            ForEach(metrics.components) { item in
                let flour = item.snapshot
                let totalG = totalFlour.map { $0 * (item.percentage / 100.0) }
                let netG = netFlour.map { $0 * (item.percentage / 100.0) }

                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text(flour.displayName)
                                .font(.callout.weight(.semibold))
                            if !flour.classification.isEmpty {
                                Text(flour.classification)
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(Color.blendAmber.opacity(0.14), in: Capsule())
                                    .foregroundStyle(Color.blendAmber)
                            }
                            if !flour.country.isEmpty {
                                Text(flour.country)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !flour.compactSpecSummary.isEmpty {
                            Text(flour.compactSpecSummary)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(totalG.map { viewModel.roundingMode.formatGrams($0) } ?? "—")
                        .font(.callout.monospacedDigit().weight(.semibold))
                        .frame(width: 82, alignment: .trailing)

                    if solved.hasLevain && netFlour != nil {
                        Text(netG.map { viewModel.roundingMode.formatGrams($0) } ?? "—")
                            .font(.callout.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 82, alignment: .trailing)
                    }

                    Text(WeightRoundingMode.formatPercent(item.percentage))
                        .font(.callout.monospacedDigit().weight(.medium))
                        .foregroundStyle(Color.blendTeal)
                        .frame(width: 64, alignment: .trailing)
                }
                .padding(.vertical, 2)
            }

            Divider()

            // Weighted Composite Metrics Strip
            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ], spacing: 8) {
                compositePill(
                    title: "Protein",
                    value: metrics.weightedProteinPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                    accent: .blendAmber
                )
                compositePill(
                    title: "Strength (W)",
                    value: metrics.weightedWValue.map { String(format: "W %.0f", $0) } ?? "—",
                    accent: .blendTeal
                )
                compositePill(
                    title: "Ash Content",
                    value: metrics.weightedAshPercent.map { String(format: "%.2f%%", $0) } ?? "—",
                    accent: .blendWheat
                )
                compositePill(
                    title: "Absorption",
                    value: metrics.weightedWaterAbsorptionPercent.map { String(format: "%.0f%%", $0) } ?? "—",
                    accent: .blue
                )
            }
        }
        .padding(16)
        .background(Color.blendSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.blendTeal.opacity(0.32), lineWidth: 1.1))
    }

    private func compositePill(title: String, value: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title.uppercased())
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.subheadline.weight(.bold).monospacedDigit())
                .foregroundStyle(value == "—" ? Color.secondary.opacity(0.5) : accent)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6), in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.blendBorder.opacity(0.45), lineWidth: 0.8))
    }
}
