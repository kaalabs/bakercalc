import SwiftUI
import BakerCalcCore

private extension Color {
    static let searchAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let searchWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let searchTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let searchSurface = Color(nsColor: .controlBackgroundColor)
    static let searchBorder = Color(nsColor: .separatorColor)
}

/// AI-Assisted Web Search sheet powered by Gemini 4 + live Google Search grounding.
/// Lets the baker look up any flour or mill lineup, inspect grounded specs & citations,
/// optionally edit individual entries, and import selected flours into the database in one click.
struct AIFlourWebSearchSheet: View {
    @Bindable var viewModel: RecipeViewModel
    @Bindable var auditViewModel: RecipeAuditViewModel
    @Environment(\.dismiss) private var dismiss

    private var ui: FlourUIState { viewModel.flourUI }

    private let exampleQueries: [String] = [
        "Molino Pasini Tipo 00 Verde",
        "Windkorenmolen De Zwaluw flours",
        "Drax Mühle Weizen & Dinkel flours",
        "Molino Grassi Tipo 00 and Tipo 1",
        "King Arthur Bread Flour & Sir Lancelot",
        "Doves Farm Organic Strong White"
    ]

    var body: some View {
        @Bindable var bindableUI = viewModel.flourUI

        VStack(spacing: 0) {
            headerBar
            Divider()
            searchControlsBar(ui: bindableUI)
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !auditViewModel.hasAPIKey {
                        missingAPIKeyBanner
                    }

                    if ui.isSearchingWeb {
                        liveSearchProgressCard
                    } else if let error = ui.webSearchError {
                        errorBanner(error)
                    }

                    switch ui.webSearchPhase {
                    case .idle:
                        if !ui.isSearchingWeb {
                            emptySuggestionsSection
                        }
                    case .discoveringCatalog, .researchingFlours:
                        EmptyView()
                    case .selectingFromCatalog:
                        if let catalog = ui.catalogResult {
                            catalogSelectionSection(catalog, ui: bindableUI)
                        }
                    case .showingResults:
                        if let result = ui.webSearchResult {
                            resultsSection(result)
                        } else if !ui.isSearchingWeb {
                            emptySuggestionsSection
                        }
                    }
                }
                .padding(18)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .underPageBackgroundColor))

            Divider()
            footerBar
        }
        .frame(width: 840, height: 660)
        .onDisappear {
            ui.cancelWebSearch()
        }
        .sheet(isPresented: $auditViewModel.isSettingsSheetPresented) {
            AISettingsView(auditViewModel: auditViewModel)
        }
    }

    // MARK: - Header & Search Controls

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkle.magnifyingglass")
                .font(.system(size: 24))
                .foregroundStyle(Color.searchAmber)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text("AI-Assisted Flour Web Search")
                        .font(.headline)
                    Label("Search + URL Context", systemImage: "globe")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.searchTeal.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.searchTeal)
                }
                Text("Reads official mill product pages & spec sheets (protein, W, P/L, ash, absorption) and audits grounding before import.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func searchControlsBar(ui: FlourUIState) -> some View {
        @Bindable var bindableUI = ui

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Enter a flour name, brand, or mill (e.g. Molino Pasini Tipo 00, Windkorenmolen De Zwaluw)…", text: $bindableUI.webSearchQuery)
                        .textFieldStyle(.plain)
                        .font(.body)
                        .onSubmit {
                            triggerSearch()
                        }
                    if !ui.webSearchQuery.isEmpty && !ui.isSearchingWeb {
                        Button {
                            ui.webSearchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.searchBorder.opacity(0.75), lineWidth: 1))

                if ui.isSearchingWeb {
                    Button("Cancel", role: .cancel) {
                        ui.cancelWebSearch()
                    }
                    .buttonStyle(.bordered)
                } else {
                    Button {
                        triggerSearch()
                    } label: {
                        Label("Search Web", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.searchAmber)
                    .disabled(ui.webSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }

            HStack(spacing: 10) {
                Text("Search Scope:")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                Picker("Scope", selection: $bindableUI.webSearchMode) {
                    ForEach(FlourSearchMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 310)

                Spacer()

                Text(scopeHintText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color.searchSurface.opacity(0.55))
    }

    private var scopeHintText: String {
        switch ui.webSearchMode {
        case .auto: return "Auto-detects single flour (instant) or mill lineup (pick from full list)"
        case .singleFlour: return "Deep lookup on one specific flour (including updates)"
        case .millLineup: return "Lists the mill's bread flours first so you pick which ones to research"
        }
    }

    // MARK: - Banners & Progress

    private var missingAPIKeyBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "key.radiowaves.forward.fill")
                .foregroundStyle(Color.searchAmber)
                .font(.title3)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Gemini API Key Required")
                    .font(.subheadline.weight(.semibold))
                Text("Configure your Gemini API key once in AI Settings (macOS Keychain or GEMINI_API_KEY) to enable AI-assisted flour web search.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Configure API Key…") {
                auditViewModel.isSettingsSheetPresented = true
            }
            .buttonStyle(.borderedProminent)
            .tint(.searchAmber)
            .controlSize(.small)
        }
        .padding(12)
        .background(Color.searchAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.searchAmber.opacity(0.35), lineWidth: 1))
    }

    private var liveSearchProgressCard: some View {
        let percentText = "\(Int((ui.webSearchProgress * 100).rounded()))%"
        let elapsedText = String(format: "%.1fs", ui.webSearchElapsedSeconds)
        let totalStageCount = max(1, ui.webSearchStages.count)
        let activeStageNumber = min(totalStageCount, ui.activeWebSearchStageDisplayNumber)
        let batchSuffix: String = {
            guard ui.webSearchPhase == .researchingFlours && ui.activeDeepResearchBatchCount > 1 else {
                return ""
            }
            return " · Batch \(ui.activeDeepResearchBatchIndex) of \(ui.activeDeepResearchBatchCount)"
        }()

        return VStack(alignment: .leading, spacing: 13) {
            // Top Header: Current Activity + % / Elapsed / ETA
            HStack(alignment: .center, spacing: 10) {
                ProgressView()
                    .controlSize(.small)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ui.webSearchPhaseText.isEmpty ? "Searching the web…" : ui.webSearchPhaseText)
                        .font(.subheadline.weight(.semibold))
                    Text("Stage \(activeStageNumber) of \(totalStageCount)\(batchSuffix) · \(auditViewModel.routingMode.displayName)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(percentText)
                            .font(.subheadline.weight(.bold).monospacedDigit())
                            .foregroundStyle(Color.searchAmber)
                        if !ui.webSearchETAText.isEmpty {
                            Text(ui.webSearchETAText)
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.searchAmber.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.searchAmber)
                        }
                    }
                    Text("\(elapsedText) elapsed")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }

            // Smooth Graphical Progress Bar
            GeometryReader { geo in
                let clamped = max(0.02, min(1.0, ui.webSearchProgress))
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.secondary.opacity(0.14))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [Color.searchAmber, Color.searchWheat, Color.searchTeal],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(12, geo.size.width * clamped))
                        .animation(.easeOut(duration: 0.22), value: ui.webSearchProgress)
                }
            }
            .frame(height: 7)

            // Graphical Pipeline Stepper (4 stages for Single Flour, 6 stages for Mill Lineup)
            if !ui.webSearchStages.isEmpty {
                pipelineStepperStrip
            }

            if !ui.liveSearchQueries.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("GOOGLE SEARCH QUERIES")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(ui.liveSearchQueries, id: \.self) { q in
                                Label(q, systemImage: "magnifyingglass")
                                    .font(.caption2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.searchTeal.opacity(0.13), in: Capsule())
                                    .foregroundStyle(Color.searchTeal)
                            }
                        }
                    }
                }
            }

            if !ui.liveFetchedURLs.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("MILL SPEC PAGES READ (URL CONTEXT)")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.secondary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(ui.liveFetchedURLs, id: \.self) { rawURL in
                                let label = URL(string: rawURL)?.host ?? rawURL
                                Label(label, systemImage: "doc.text.magnifyingglass")
                                    .font(.caption2)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.searchAmber.opacity(0.13), in: Capsule())
                                    .foregroundStyle(Color.searchAmber)
                            }
                        }
                    }
                }
            }

            if !ui.liveSearchThought.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DisclosureGroup("Live Research Reasoning", isExpanded: Binding(
                    get: { ui.isSearchThoughtExpanded },
                    set: { ui.isSearchThoughtExpanded = $0 }
                )) {
                    Text(ui.liveSearchThought)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                }
                .font(.caption.weight(.medium))
            }
        }
        .padding(14)
        .background(Color.searchSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.searchAmber.opacity(0.40), lineWidth: 1))
    }

    private var pipelineStepperStrip: some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(ui.webSearchStages.enumerated()), id: \.element.id) { index, stageItem in
                workflowStageNode(
                    item: stageItem,
                    index: index,
                    totalCount: ui.webSearchStages.count
                )
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, 4)
        .background(Color(nsColor: .underPageBackgroundColor).opacity(0.55), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.searchBorder.opacity(0.45), lineWidth: 0.8))
    }

    private func workflowStageNode(
        item: FlourSearchStageDisplay,
        index: Int,
        totalCount: Int
    ) -> some View {
        let isCompleted = item.status == .completed
        let isSkipped = item.status == .skipped
        let isActive = item.status == .active
        let isWaiting = item.status == .waitingForUser
        let isHighlighted = isActive || isWaiting
        let prevCompleted: Bool = {
            guard index > 0, index - 1 < ui.webSearchStages.count else { return false }
            let prevStatus = ui.webSearchStages[index - 1].status
            return prevStatus == .completed || prevStatus == .skipped
        }()

        let leftLineColor: Color = {
            if !prevCompleted { return Color.secondary.opacity(0.20) }
            return isHighlighted ? Color.searchAmber : Color.searchTeal
        }()
        let rightLineColor: Color = (isCompleted || isSkipped) ? Color.searchTeal : Color.secondary.opacity(0.20)

        let statusSubtitle: String = {
            switch item.status {
            case .completed:
                if let sec = item.elapsedSeconds, sec > 0.01 {
                    let t = String(format: "%.1fs", sec)
                    return item.detail.isEmpty ? t : "\(t) · \(item.detail)"
                }
                return item.detail.isEmpty ? "Done" : item.detail
            case .skipped:
                return item.detail.isEmpty ? "Skipped" : item.detail
            case .waitingForUser:
                return item.detail.isEmpty ? "Your turn" : item.detail
            case .active:
                let sec = item.elapsedSeconds ?? 0
                let t = String(format: "%.1fs", sec)
                return item.detail.isEmpty ? t : "\(t) · \(item.detail)"
            case .pending:
                if item.stage == .userSelection {
                    return "After scan"
                }
                let est = max(1, Int(item.expectedSeconds.rounded()))
                return "Est. ~\(est)s"
            }
        }()

        return VStack(spacing: 6) {
            // Node circle with horizontal connectors
            ZStack {
                HStack(spacing: 0) {
                    Rectangle()
                        .fill(index == 0 ? Color.clear : leftLineColor)
                        .frame(height: 2.5)
                    Rectangle()
                        .fill(index == totalCount - 1 ? Color.clear : rightLineColor)
                        .frame(height: 2.5)
                }

                ZStack {
                    if isHighlighted {
                        Circle()
                            .fill(Color.searchAmber.opacity(0.18))
                            .frame(width: 34, height: 34)
                    }

                    Circle()
                        .fill(
                            isCompleted ? Color.searchTeal :
                            isHighlighted ? Color.searchAmber :
                            isSkipped ? Color.secondary.opacity(0.22) :
                            Color(nsColor: .controlBackgroundColor)
                        )
                        .frame(width: 26, height: 26)
                        .overlay(
                            Circle()
                                .stroke(
                                    isCompleted ? Color.searchTeal :
                                    isHighlighted ? Color.searchAmber :
                                    Color.secondary.opacity(0.32),
                                    lineWidth: isHighlighted ? 1.5 : 1
                                )
                        )

                    if isCompleted {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                    } else if isSkipped {
                        Image(systemName: "arrow.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                    } else {
                        Image(systemName: item.stage.systemImage)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(isHighlighted ? .white : .secondary)
                    }
                }
            }
            .frame(height: 34)

            // Stage title + model pill + timing/detail
            VStack(spacing: 2.5) {
                Text(item.stage.shortTitle(for: ui.webSearchResolvedScope))
                    .font(.caption.weight(isHighlighted ? .bold : .semibold))
                    .foregroundStyle(isCompleted ? Color.searchTeal : (isHighlighted ? .primary : .secondary))
                    .lineLimit(1)

                Text(item.modelLabel)
                    .font(.system(size: 9.5, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        (isCompleted ? Color.searchTeal : (isHighlighted ? Color.searchAmber : Color.secondary)).opacity(0.13),
                        in: Capsule()
                    )
                    .foregroundStyle(isCompleted ? Color.searchTeal : (isHighlighted ? Color.searchAmber : .secondary))
                    .lineLimit(1)

                Text(statusSubtitle)
                    .font(.system(size: 9.5).monospacedDigit())
                    .foregroundStyle(isHighlighted ? .primary : .tertiary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 3)
        }
        .frame(maxWidth: .infinity)
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text("Search Issue")
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(12)
        .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.red.opacity(0.30), lineWidth: 1))
    }

    private var emptySuggestionsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("TRY AN EXAMPLE SEARCH")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Text("Search for a specific bag of flour or an entire artisan mill. Unpublished specs (like W-value for stone-milled or rye flours) are left blank rather than guessed.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 8),
                GridItem(.flexible(), spacing: 8)
            ], spacing: 8) {
                ForEach(exampleQueries, id: \.self) { example in
                    Button {
                        ui.webSearchQuery = example
                        triggerSearch()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkle.magnifyingglass")
                                .font(.caption)
                                .foregroundStyle(Color.searchAmber)
                            Text(example)
                                .font(.callout)
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 9)
                        .background(Color.searchSurface, in: RoundedRectangle(cornerRadius: 8))
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.searchBorder.opacity(0.55), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(4)
    }

    // MARK: - Phase B: Mill Lineup Catalog Selection

    private func catalogSelectionSection(_ catalog: MillLineupCatalogResult, ui bindableUI: FlourUIState) -> some View {
        @Bindable var state = bindableUI
        let db = viewModel.flourDatabase
        let existingMatches = ui.catalogExistingMatches(against: db)
        let existingCount = catalog.flours.reduce(into: 0) { if existingMatches[$1.id] != nil { $0 += 1 } }
        let newCount = catalog.flours.count - existingCount
        let filtered = ui.filteredCatalogFlours(against: db, existingMatches: existingMatches)
        let visibleNewCount = filtered.reduce(into: 0) { if existingMatches[$1.id] == nil { $0 += 1 } }
        let grainsPresent = ui.catalogGrainTypesPresent()
        let selectedCount = ui.selectedCatalogIDs.count
        let batchCount = max(1, (selectedCount + FlourWebSearchPromptBuilder.maxFloursPerDeepBatch - 1) / FlourWebSearchPromptBuilder.maxFloursPerDeepBatch)

        return VStack(alignment: .leading, spacing: 12) {
            // Compact non-spinning pipeline stepper showing "Select" active
            if !ui.webSearchStages.isEmpty {
                pipelineStepperStrip
            }

            // Catalog summary header card
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 7) {
                            Text("\(catalog.millName) — \(catalog.flours.count) Bread Flour\(catalog.flours.count == 1 ? "" : "s") Found")
                                .font(.subheadline.weight(.bold))

                            if !catalog.country.isEmpty {
                                pill(catalog.country, tint: .secondary)
                            }
                            pill("\(newCount) New", tint: .searchTeal)
                            if existingCount > 0 {
                                pill("\(existingCount) Already in DB", tint: .orange)
                            }
                            if catalog.skippedNonBreadCount > 0 {
                                pill("Filtered \(catalog.skippedNonBreadCount) non-bread", tint: .searchAmber)
                            }
                        }

                        HStack(spacing: 6) {
                            let traceText = catalog.modelTrace.compactSummary.isEmpty
                                ? catalog.model.displayName
                                : catalog.modelTrace.compactSummary
                            let usageSuffix: String = {
                                guard let usage = catalog.usage else { return "" }
                                let costPart = catalog.modelTrace.estimatedCostUSD.map {
                                    " · \(AuditUsageStats.formatCostUSD($0))"
                                } ?? ""
                                return " · \(usage.compactSummary)\(costPart)"
                            }()
                            let traceTooltip: String = {
                                if let usage = catalog.usage {
                                    return "\(usage.detailedBreakdown)\n\(catalog.modelTrace.detailedBreakdown)"
                                }
                                return catalog.modelTrace.detailedBreakdown
                            }()
                            Text(String(format: "Lineup scan: %.1fs · %@%@", catalog.elapsedSeconds, traceText, usageSuffix))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .help(traceTooltip)
                        }

                        if !catalog.summary.isEmpty {
                            Text(catalog.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    Spacer()

                    Button {
                        ui.rescanMillLineupCatalog(
                            routingMode: auditViewModel.routingMode,
                            onMissingAPIKey: { auditViewModel.isSettingsSheetPresented = true }
                        )
                    } label: {
                        Label("Rescan Lineup", systemImage: "arrow.clockwise")
                            .font(.caption)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Force a fresh web scan for \(catalog.millName), bypassing the 24h local catalog cache")
                }

                if newCount == 0 {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(Color.searchAmber)
                        Text("All \(catalog.flours.count) bread flours found for \(catalog.millName) are already in your database. Select any flour below if you want to refresh its technical specs from the web.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(8)
                    .background(Color.searchAmber.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                }
            }
            .padding(12)
            .background(Color.searchSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.searchAmber.opacity(0.35), lineWidth: 1))

            // Filter & Bulk Selection Toolbar
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        TextField("Filter flour names or codes (e.g. T65, spelt, bio)…", text: $state.catalogFilterText)
                            .textFieldStyle(.plain)
                            .font(.callout)
                        if !ui.catalogFilterText.isEmpty {
                            Button {
                                ui.catalogFilterText = ""
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.caption)
                                    .foregroundStyle(.tertiary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.searchBorder.opacity(0.65), lineWidth: 0.9))

                    HStack(spacing: 6) {
                        Text("Selected: \(selectedCount)")
                            .font(.caption.weight(.semibold).monospacedDigit())
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background((selectedCount > 0 ? Color.searchAmber : Color.secondary).opacity(0.14), in: Capsule())
                            .foregroundStyle(selectedCount > 0 ? Color.searchAmber : .secondary)

                        if selectedCount > FlourWebSearchPromptBuilder.maxFloursPerDeepBatch {
                            Text("\(batchCount) auto-batches")
                                .font(.caption2.weight(.semibold).monospacedDigit())
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2.5)
                                .background(Color.searchTeal.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.searchTeal)
                                .help("Selections over 12 are researched automatically in \(batchCount) sequential batches of up to 12 flours")
                        }

                        if visibleNewCount > 0 {
                            Button("Select All New (\(visibleNewCount))") {
                                ui.selectAllNewVisibleCatalogFlours(against: db)
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }

                        if selectedCount > 0 {
                            Button("Clear") {
                                ui.clearCatalogSelection()
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                }

                // Grain & DB filter chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        catalogFilterChip(
                            title: "All Grains",
                            isSelected: ui.catalogSelectedGrainFilter == nil
                        ) {
                            ui.catalogSelectedGrainFilter = nil
                        }

                        ForEach(grainsPresent) { grain in
                            catalogFilterChip(
                                title: grain.rawValue,
                                isSelected: ui.catalogSelectedGrainFilter == grain
                            ) {
                                ui.catalogSelectedGrainFilter = (ui.catalogSelectedGrainFilter == grain) ? nil : grain
                            }
                        }

                        if existingCount > 0 {
                            Divider().frame(height: 14)
                            catalogFilterChip(
                                title: "Hide in DB",
                                isSelected: ui.catalogHideExistingInDB,
                                tint: .searchTeal
                            ) {
                                ui.catalogHideExistingInDB.toggle()
                            }
                        }

                        if ui.catalogHasOrganicFlours {
                            catalogFilterChip(
                                title: "Organic Only",
                                isSelected: ui.catalogOrganicOnly,
                                tint: .green
                            ) {
                                ui.catalogOrganicOnly.toggle()
                            }
                        }
                    }
                }
            }

            // Compact 2-Column Checklist Grid of Flour Names
            if filtered.isEmpty {
                VStack(spacing: 6) {
                    Text("No flours match the current filter.")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    Button("Reset Filters") {
                        ui.catalogFilterText = ""
                        ui.catalogSelectedGrainFilter = nil
                        ui.catalogHideExistingInDB = false
                        ui.catalogOrganicOnly = false
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
            } else {
                LazyVGrid(columns: [
                    GridItem(.flexible(), spacing: 8),
                    GridItem(.flexible(), spacing: 8)
                ], spacing: 8) {
                    ForEach(filtered) { entry in
                        catalogFlourRow(entry, existingMatch: existingMatches[entry.id])
                    }
                }
            }

            // Escape hatch for very large mills (if AI indicated additional catalog pages exist)
            if catalog.hasMoreInCatalog {
                HStack(spacing: 10) {
                    Image(systemName: "plus.magnifyingglass")
                        .foregroundStyle(Color.searchTeal)
                    Text("This mill may offer additional bread flours beyond the \(catalog.flours.count) listed above.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    if ui.isLoadingMoreCatalogNames {
                        ProgressView()
                            .controlSize(.small)
                    } else {
                        Button("Scan for More Names") {
                            ui.loadMoreCatalogNames(
                                routingMode: auditViewModel.routingMode,
                                onMissingAPIKey: { auditViewModel.isSettingsSheetPresented = true }
                            )
                        }
                        .buttonStyle(.bordered)
                        .tint(.searchTeal)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.searchTeal.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.searchTeal.opacity(0.28), lineWidth: 0.9))
            }

            // Manual "+ Missing a flour from this mill?" inline bar
            HStack(spacing: 8) {
                Image(systemName: "plus.circle")
                    .foregroundStyle(Color.searchAmber)
                    .font(.callout)
                TextField("Missing a flour from \(catalog.millName)? Type its exact name to add & select it…", text: $state.manualCatalogFlourNameDraft)
                    .textFieldStyle(.plain)
                    .font(.caption)
                    .onSubmit {
                        ui.addManualCatalogFlourName()
                    }
                Button("Add & Select") {
                    ui.addManualCatalogFlourName()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(ui.manualCatalogFlourNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color.searchSurface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.searchBorder.opacity(0.55), lineWidth: 0.9))

            // Grounded citations consulted during Phase A
            if !catalog.citations.isEmpty {
                citationsStrip(catalog.citations, title: "CATALOG SOURCES CONSULTED (\(catalog.citations.count))")
            }
        }
    }

    private func catalogFilterChip(
        title: String,
        isSelected: Bool,
        tint: Color = .searchAmber,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption2.weight(isSelected ? .semibold : .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    isSelected ? tint.opacity(0.18) : Color.searchSurface,
                    in: Capsule()
                )
                .overlay(
                    Capsule().stroke(isSelected ? tint.opacity(0.6) : Color.searchBorder.opacity(0.55), lineWidth: 0.9)
                )
                .foregroundStyle(isSelected ? tint : .secondary)
        }
        .buttonStyle(.plain)
    }

    private func catalogFlourRow(_ entry: DiscoveredCatalogFlour, existingMatch: FlourProfile?) -> some View {
        let isSelected = ui.selectedCatalogIDs.contains(entry.id)
        let isResearched = ui.researchedCatalogIDs.contains(entry.id)

        return HStack(alignment: .top, spacing: 8) {
            Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                .font(.system(size: 15))
                .foregroundStyle(isSelected ? Color.searchAmber : .secondary)
                .padding(.top, 1.5)

            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text(entry.name)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(existingMatch != nil && !isSelected ? .secondary : .primary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    Spacer(minLength: 4)

                    if let existingMatch {
                        Text(isSelected ? "Will update" : "Already in DB")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background((isSelected ? Color.searchAmber : Color.orange).opacity(0.14), in: Capsule())
                            .foregroundStyle(isSelected ? Color.searchAmber : .orange)
                            .help("Matches existing database flour: \(existingMatch.displayName). Check to refresh its specs.")
                    } else if isResearched {
                        Label("Researched", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.searchTeal)
                    } else {
                        Text("New")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Color.searchTeal.opacity(0.13), in: Capsule())
                            .foregroundStyle(Color.searchTeal)
                    }
                }

                HStack(spacing: 4) {
                    if !entry.classification.isEmpty {
                        pill(entry.classification, tint: .secondary)
                    }
                    pill(entry.grainType.rawValue, tint: .searchTeal)
                    if entry.isOrganic {
                        pill("Organic", tint: .green)
                    }
                    if entry.isManualEntry {
                        pill("Manual", tint: .searchAmber)
                    }
                    Spacer(minLength: 2)
                    if let url = entry.resolvedProductURL {
                        Link(destination: url) {
                            Image(systemName: "arrow.up.right.square")
                                .font(.system(size: 10))
                                .foregroundStyle(Color.searchTeal)
                        }
                        .help(entry.productURL ?? "")
                    }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            isSelected ? Color.searchAmber.opacity(0.07) : Color.searchSurface,
            in: RoundedRectangle(cornerRadius: 8)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(isSelected ? Color.searchAmber.opacity(0.55) : Color.searchBorder.opacity(0.5), lineWidth: isSelected ? 1.2 : 0.8)
        )
        .contentShape(Rectangle())
        .onTapGesture {
            ui.toggleCatalogSelection(entry.id)
        }
    }

    private func citationsStrip(_ citations: [WebCitation], title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: "link")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(citations) { cite in
                        if let url = URL(string: cite.url) {
                            Link(destination: url) {
                                HStack(spacing: 4) {
                                    Image(systemName: "globe")
                                        .font(.system(size: 10))
                                    Text(cite.title)
                                        .font(.caption2)
                                        .lineLimit(1)
                                    Image(systemName: "arrow.up.right")
                                        .font(.system(size: 9))
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.searchSurface, in: Capsule())
                                .overlay(Capsule().stroke(Color.searchBorder.opacity(0.6), lineWidth: 0.8))
                            }
                        }
                    }
                }
            }
        }
        .padding(.top, 4)
    }

    // MARK: - Results List

    private func resultsSection(_ result: FlourWebSearchResult) -> some View {
        let remainingNew = ui.remainingUnimportedNewCatalogCount(against: viewModel.flourDatabase)

        return VStack(alignment: .leading, spacing: 12) {
            // Breadcrumb back to Mill Lineup catalog (0 tokens!)
            if let catalog = ui.catalogResult {
                HStack(spacing: 8) {
                    Button {
                        ui.returnToCatalogSelection(existingDatabase: viewModel.flourDatabase)
                    } label: {
                        Label("Back to \(catalog.millName) Lineup", systemImage: "chevron.left")
                            .font(.caption.weight(.semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Text("\(catalog.flours.count) total in lineup · \(remainingNew) new remaining")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
            }

            // Notice when any user-selected flour had no published specs returned
            if !result.unmatchedSelectedNames.isEmpty {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.searchAmber)
                        .font(.callout)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("No Published Specs Found for \(result.unmatchedSelectedNames.count) Selected Flour\(result.unmatchedSelectedNames.count == 1 ? "" : "s")")
                            .font(.caption.weight(.semibold))
                        Text(result.unmatchedSelectedNames.joined(separator: ", "))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer()
                }
                .padding(10)
                .background(Color.searchAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.searchAmber.opacity(0.35), lineWidth: 0.9))
            }

            // Summary & selection controls
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 8) {
                            let isSingleOrSelected = (ui.webSearchMode == .singleFlour || result.resolvedMode == .singleFlour || result.wasUserSelectedSubset)
                            Text(isSingleOrSelected
                                 ? "Researched \(result.flours.count) Flour\(result.flours.count == 1 ? "" : "s")"
                                 : "Found \(result.flours.count) New Flour\(result.flours.count == 1 ? "" : "s")")
                                .font(.subheadline.weight(.bold))
                            if result.skippedExistingCount > 0 {
                                Text("Skipped \(result.skippedExistingCount) already in DB")
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Color.secondary.opacity(0.13), in: Capsule())
                                    .foregroundStyle(.secondary)
                            }
                            if result.skippedNonBreadCount > 0 {
                                Text("Filtered \(result.skippedNonBreadCount) non-bread")
                                    .font(.caption2.weight(.medium))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Color.searchAmber.opacity(0.13), in: Capsule())
                                    .foregroundStyle(Color.searchAmber)
                            }
                            let traceText = result.modelTrace.compactSummary.isEmpty
                                ? result.model.displayName
                                : result.modelTrace.compactSummary
                            let usageSuffix: String = {
                                guard let usage = result.usage else { return "" }
                                let costPart = result.modelTrace.estimatedCostUSD.map {
                                    " · \(AuditUsageStats.formatCostUSD($0))"
                                } ?? ""
                                return " · \(usage.compactSummary)\(costPart)"
                            }()
                            let traceTooltip: String = {
                                if let usage = result.usage {
                                    return "\(usage.detailedBreakdown)\n\(result.modelTrace.detailedBreakdown)"
                                }
                                return result.modelTrace.detailedBreakdown
                            }()
                            Text(String(format: "%.1fs · %@%@", result.elapsedSeconds, traceText, usageSuffix))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                                .help(traceTooltip)
                            if result.strippedUngroundedSpecCount > 0 {
                                Text("\(result.strippedUngroundedSpecCount) unverified spec\(result.strippedUngroundedSpecCount == 1 ? "" : "s") filtered")
                                    .font(.system(size: 9.5, weight: .semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1.5)
                                    .background(Color.searchTeal.opacity(0.13), in: Capsule())
                                    .foregroundStyle(Color.searchTeal)
                            }
                        }
                        if !result.summary.isEmpty {
                            Text(result.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer()

                    if !result.flours.isEmpty {
                        HStack(spacing: 8) {
                            Button("Select All") {
                                ui.selectedCandidateIDs = Set(result.flours.map(\.id))
                            }
                            .buttonStyle(.link)
                            .font(.caption)

                            Button("None") {
                                ui.selectedCandidateIDs = []
                            }
                            .buttonStyle(.link)
                            .font(.caption)
                        }
                    }
                }
            }
            .padding(12)
            .background(Color.searchSurface, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.searchTeal.opacity(0.30), lineWidth: 1))

            // Discovered flour candidate cards
            let existingResultMatches = ui.resultExistingMatches(against: viewModel.flourDatabase)
            ForEach(result.flours) { candidate in
                candidateCard(candidate, existingMatch: existingResultMatches[candidate.id])
            }

            // Grounded web citations
            if !result.citations.isEmpty {
                citationsStrip(result.citations, title: "WEB SOURCES CONSULTED (\(result.citations.count))")
            }
        }
    }

    private func candidateCard(_ candidate: DiscoveredFlourCandidate, existingMatch: FlourProfile?) -> some View {
        let isSelected = ui.selectedCandidateIDs.contains(candidate.id)
        let isImported = ui.importedCandidateIDs.contains(candidate.id)

        return HStack(alignment: .top, spacing: 10) {
            Button {
                if isSelected {
                    ui.selectedCandidateIDs.remove(candidate.id)
                } else {
                    ui.selectedCandidateIDs.insert(candidate.id)
                }
            } label: {
                Image(systemName: isSelected ? "checkmark.square.fill" : "square")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.searchAmber : .secondary)
                    .padding(.top, 2)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(candidate.brand)
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.searchAmber)
                    Text("·")
                        .foregroundStyle(.tertiary)
                    Text(candidate.name)
                        .font(.callout.weight(.semibold))

                    if !candidate.classification.isEmpty {
                        Text(candidate.classification)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if isImported {
                        Label("Added", systemImage: "checkmark.circle.fill")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.searchTeal)
                    } else if let existingMatch {
                        let willUpdate = (ui.webSearchMode == .singleFlour || ui.webSearchResult?.resolvedMode == .singleFlour || ui.webSearchResult?.wasUserSelectedSubset == true)
                        Text(willUpdate ? "In DB · will update" : "Already in DB")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(.orange)
                            .help("Matches existing database flour: \(existingMatch.displayName)")
                    } else if ui.webSearchResult?.potentialDuplicateCandidateIDs.contains(candidate.id) == true {
                        Text("Possible DB match")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.orange.opacity(0.15), in: Capsule())
                            .foregroundStyle(.orange)
                            .help("Decision 2 flagged this flour as a likely wording/language variant of an existing database entry. Unchecked by default — check if you still want to add it.")
                    } else {
                        Text("New")
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.searchTeal.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.searchTeal)
                    }
                }

                // Metadata & spec pills
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        if !candidate.country.isEmpty {
                            pill(candidate.country, tint: .secondary)
                        }
                        pill(candidate.grainType.rawValue, tint: .searchTeal)
                        if candidate.millingMethod != .unspecified {
                            pill(candidate.millingMethod.rawValue, tint: .secondary)
                        }
                        if candidate.isOrganic {
                            pill("Organic", tint: .green)
                        }
                        if let p = candidate.proteinPercent {
                            pill(String(format: "Protein %.1f%%", p), tint: .searchAmber)
                        }
                        if let w = candidate.wValue {
                            pill("W \(w)", tint: .searchTeal)
                        }
                        if let pl = candidate.plRatio {
                            pill(String(format: "P/L %.2f", pl), tint: .secondary)
                        }
                        if let ash = candidate.ashPercent {
                            pill(String(format: "Ash %.2f%%", ash), tint: .searchWheat)
                        }
                        if let absPct = candidate.waterAbsorptionPercent {
                            pill(String(format: "Abs %.0f%%", absPct), tint: .blue)
                        }
                        if let fn = candidate.fallingNumberSeconds {
                            pill("FN \(fn)s", tint: .secondary)
                        }
                        if let ext = candidate.extractionRatePercent {
                            pill(String(format: "Extr %.0f%%", ext), tint: .secondary)
                        }
                    }
                }

                if !candidate.recommendedUses.isEmpty {
                    Text("Uses: \(candidate.recommendedUses)")
                        .font(.caption)
                        .foregroundStyle(.primary)
                }

                if !candidate.notes.isEmpty {
                    Text(candidate.notes)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 8) {
                    if let url = candidate.resolvedSourceURL {
                        Link(destination: url) {
                            HStack(spacing: 3) {
                                Image(systemName: "link")
                                    .font(.system(size: 9.5))
                                Text(url.host ?? candidate.sourceURL ?? "Source")
                                    .font(.system(size: 10, weight: .medium))
                                    .lineLimit(1)
                                Image(systemName: "arrow.up.right")
                                    .font(.system(size: 8.5))
                            }
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Color.searchTeal.opacity(0.11), in: Capsule())
                            .foregroundStyle(Color.searchTeal)
                        }
                        .help(candidate.sourceURL ?? "")
                    }

                    if let sourceNote = candidate.sourceNote {
                        Text(sourceNote)
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }

                    Spacer()

                    Button("Review & Edit…") {
                        ui.resetEditorAutoFillState()
                        ui.editorDraft = FlourEditorDraft(fromCandidate: candidate, existingMatch: existingMatch)
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)

                    Button("Add & Use in Recipe") {
                        let profile = candidate.toFlourProfile(existingID: existingMatch?.id)
                        if viewModel.saveFlour(profile) {
                            viewModel.selectedFlourIDInBrowser = profile.id
                            viewModel.addFlourToRecipe(profile)
                            ui.importedCandidateIDs.insert(candidate.id)
                            ui.showToast("Saved \(profile.displayName) and added to recipe")
                        }
                    }
                    .buttonStyle(.bordered)
                    .tint(.searchTeal)
                    .controlSize(.mini)
                }
            }
        }
        .padding(12)
        .background(Color.searchSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isSelected ? Color.searchAmber.opacity(0.55) : Color.searchBorder.opacity(0.5), lineWidth: isSelected ? 1.2 : 0.8)
        )
    }

    private func pill(_ text: String, tint: Color) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .medium).monospacedDigit())
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2)
            .background(tint.opacity(0.13), in: Capsule())
            .foregroundStyle(tint)
    }

    // MARK: - Footer

    private var footerBar: some View {
        let selectedCandidates: [DiscoveredFlourCandidate] = (ui.webSearchResult?.flours ?? []).filter {
            ui.selectedCandidateIDs.contains($0.id)
        }
        let selectedCatalogCount = ui.selectedCatalogIDs.count
        let remainingCatalogNew = ui.remainingUnimportedNewCatalogCount(against: viewModel.flourDatabase)

        return HStack(spacing: 10) {
            Button("Close") {
                ui.cancelWebSearch()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)

            if ui.webSearchPhase == .showingResults, ui.catalogResult != nil {
                Button {
                    ui.returnToCatalogSelection(existingDatabase: viewModel.flourDatabase)
                } label: {
                    Label("Back to Lineup", systemImage: "chevron.left")
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            switch ui.webSearchPhase {
            case .selectingFromCatalog:
                if selectedCatalogCount > 0 {
                    let batchCount = max(1, (selectedCatalogCount + FlourWebSearchPromptBuilder.maxFloursPerDeepBatch - 1) / FlourWebSearchPromptBuilder.maxFloursPerDeepBatch)
                    Text(batchCount > 1
                         ? "\(selectedCatalogCount) selected · \(batchCount) sequential batches"
                         : "Deep specs + audit for \(selectedCatalogCount) flour\(selectedCatalogCount == 1 ? "" : "s")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Text("Check one or more flours above to research their technical specs")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Button {
                    triggerTargetedDeepResearch()
                } label: {
                    Label(
                        "Research Selected Flours (\(selectedCatalogCount))",
                        systemImage: "sparkles"
                    )
                }
                .buttonStyle(.borderedProminent)
                .tint(.searchAmber)
                .disabled(selectedCatalogCount == 0)
                .keyboardShortcut(.defaultAction)

            case .showingResults:
                if !selectedCandidates.isEmpty {
                    if ui.catalogResult != nil && remainingCatalogNew > 0 {
                        Button {
                            importSelected(selectedCandidates, returnToCatalogAfter: true)
                        } label: {
                            Label(
                                "Add \(selectedCandidates.count) & Pick More",
                                systemImage: "checklist"
                            )
                        }
                        .buttonStyle(.bordered)
                        .tint(.searchTeal)
                        .help("Save these \(selectedCandidates.count) flours and return instantly to the mill lineup list (0 tokens)")
                    }

                    Button {
                        importSelected(selectedCandidates, returnToCatalogAfter: false)
                    } label: {
                        Label(
                            "Add Selected to Database (\(selectedCandidates.count))",
                            systemImage: "square.and.arrow.down.on.square"
                        )
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.searchAmber)
                    .keyboardShortcut(.defaultAction)
                }

            default:
                EmptyView()
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Actions

    private func triggerSearch() {
        ui.runWebSearch(
            routingMode: auditViewModel.routingMode,
            existingDatabase: viewModel.flourDatabase,
            onMissingAPIKey: {
                auditViewModel.isSettingsSheetPresented = true
            }
        )
    }

    private func triggerTargetedDeepResearch() {
        ui.runTargetedDeepResearch(
            routingMode: auditViewModel.routingMode,
            existingDatabase: viewModel.flourDatabase,
            onMissingAPIKey: {
                auditViewModel.isSettingsSheetPresented = true
            }
        )
    }

    private func importSelected(_ candidates: [DiscoveredFlourCandidate], returnToCatalogAfter: Bool) {
        var addedCount = 0
        var updatedCount = 0
        var skippedExistingCount = 0
        var lastSavedID: String?

        let isUserSelectedSubset = (ui.webSearchResult?.wasUserSelectedSubset == true)
        let allowUpdatingExisting = (ui.webSearchMode == .singleFlour || ui.webSearchResult?.resolvedMode == .singleFlour || isUserSelectedSubset)
        let maxToAdd = isUserSelectedSubset ? Int.max : FlourWebSearchPromptBuilder.maxNewFloursPerSearch

        for candidate in candidates {
            let existing = FlourUIState.findExistingMatch(for: candidate, in: viewModel.flourDatabase)
            if existing != nil && !allowUpdatingExisting {
                skippedExistingCount += 1
                continue
            }
            if existing == nil && addedCount >= maxToAdd {
                break
            }
            let profile = candidate.toFlourProfile(existingID: existing?.id)
            if viewModel.saveFlour(profile) {
                lastSavedID = profile.id
                ui.importedCandidateIDs.insert(candidate.id)
                if existing != nil {
                    updatedCount += 1
                } else {
                    addedCount += 1
                }
            }
        }

        if let lastSavedID {
            viewModel.selectedFlourIDInBrowser = lastSavedID
        }

        var parts: [String] = []
        if addedCount > 0 { parts.append("Added \(addedCount) new") }
        if updatedCount > 0 { parts.append("Updated \(updatedCount)") }
        if skippedExistingCount > 0 { parts.append("Skipped \(skippedExistingCount) already in DB") }
        if !parts.isEmpty {
            ui.showToast(parts.joined(separator: " · ") + " flour\(addedCount + updatedCount == 1 ? "" : "s")")
        }

        if returnToCatalogAfter {
            ui.returnToCatalogSelection(existingDatabase: viewModel.flourDatabase)
        } else {
            dismiss()
        }
    }
}
