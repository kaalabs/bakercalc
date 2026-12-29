import AppKit
import SwiftUI
import UniformTypeIdentifiers
import BakerCalcCore

private extension Color {
    static let logAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let logWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let logTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let logCardSurface = Color(nsColor: .controlBackgroundColor)
    static let logBorder = Color(nsColor: .separatorColor)
}

/// Split-view Baker's Log manager & bench-aligned bake log editor with loaf/crumb photo support
/// and 1-click handoff into Interactive AI Bake Coaching.
struct BakeLogSheetView: View {
    @Bindable var recipeVM: RecipeViewModel
    @Bindable var bakeLogVM: BakeLogViewModel
    let onStartCoaching: (BakeLogEntry) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            sheetHeaderBar
            Divider()

            HSplitView {
                sidebarPane
                    .frame(minWidth: 250, idealWidth: 278, maxWidth: 330)

                detailPane
                    .frame(minWidth: 560, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(minWidth: 900, idealWidth: 980, minHeight: 640, idealHeight: 710)
        .alert(
            "Delete Bake Log?",
            isPresented: Binding(
                get: { bakeLogVM.pendingDeleteLog != nil },
                set: { if !$0 { bakeLogVM.pendingDeleteLog = nil } }
            ),
            presenting: bakeLogVM.pendingDeleteLog
        ) { log in
            Button("Delete", role: .destructive) {
                bakeLogVM.deleteLog(id: log.id)
                bakeLogVM.pendingDeleteLog = nil
            }
            Button("Cancel", role: .cancel) {
                bakeLogVM.pendingDeleteLog = nil
            }
        } message: { log in
            Text("“\(log.displayTitle)” for \(log.recipeSnapshot.recipeName) and its attached photos will be permanently deleted.")
        }
        .sheet(item: $bakeLogVM.previewPhoto) { photo in
            photoPreviewModal(photo)
        }
        .onDisappear {
            bakeLogVM.flushPendingSaves()
        }
    }

    // MARK: - Top Header Bar

    private var sheetHeaderBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "list.clipboard.fill")
                .font(.title2)
                .foregroundStyle(Color.logAmber)

            VStack(alignment: .leading, spacing: 2) {
                Text("Baker's Log")
                    .font(.headline)
                Text("Record bench temperatures, fermentation phases, sensory results & crumb photos for tailored AI coaching.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            newLogMenuButton

            Button("Done") {
                bakeLogVM.flushPendingSaves()
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(Color(nsColor: .controlBackgroundColor))
    }

    @ViewBuilder
    private var newLogMenuButton: some View {
        if recipeVM.savedRecipes.count > 1 {
            Menu {
                Button {
                    bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
                } label: {
                    if let active = recipeVM.activeSavedRecipe {
                        Label("Log Bake for \"\(active.name)\" (Active)", systemImage: "plus.circle.fill")
                    } else {
                        Label("Save Current Formula & Log Bake…", systemImage: "square.and.arrow.down")
                    }
                }

                Divider()

                Section("Saved Recipes") {
                    ForEach(recipeVM.savedRecipes) { preset in
                        Button {
                            _ = bakeLogVM.createNewLog(for: preset, kitchenContext: recipeVM.bakingContext)
                        } label: {
                            Text(preset.name)
                        }
                    }
                }
            } label: {
                Label("New Bake Log", systemImage: "plus")
            } primaryAction: {
                bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
            }
            .buttonStyle(.borderedProminent)
            .tint(.logAmber)
            .controlSize(.regular)
        } else {
            Button {
                bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
            } label: {
                Label("New Bake Log", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(.logAmber)
        }
    }

    // MARK: - Left Sidebar (Recipe Filter & Chronological Bakes)

    private var sidebarPane: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text("FILTER BY RECIPE")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)

                Picker("Recipe Filter", selection: $bakeLogVM.selectedRecipeFilterID) {
                    Text("All Recipes (\(bakeLogVM.logs.count))")
                        .tag(BakeLogViewModel.allRecipesFilterID)

                    if !recipeVM.savedRecipes.isEmpty {
                        Divider()
                        ForEach(recipeVM.savedRecipes) { recipe in
                            let count = bakeLogVM.logs(forRecipeID: recipe.id).count
                            Text("\(recipe.name) (\(count))")
                                .tag(recipe.id)
                        }
                    }
                }
                .labelsHidden()
                .onChange(of: bakeLogVM.selectedRecipeFilterID) { _, _ in
                    if let currentID = bakeLogVM.selectedLogID,
                       bakeLogVM.filteredLogs.contains(where: { $0.id == currentID }) {
                        return
                    }
                    bakeLogVM.selectedLogID = bakeLogVM.filteredLogs.first?.id
                }
            }
            .padding(12)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.6))

            Divider()

            let list = bakeLogVM.filteredLogs
            if list.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "notebook")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("No Bakes Logged Yet")
                        .font(.subheadline.weight(.semibold))
                    Text("Log temperatures, fermentation cues, and loaf outcomes from a recent bake to start collaborating with the AI Bake Coach.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(16)
            } else {
                ScrollView {
                    LazyVStack(spacing: 7) {
                        ForEach(list) { log in
                            sidebarLogRow(log)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func sidebarLogRow(_ log: BakeLogEntry) -> some View {
        let isSelected = (bakeLogVM.selectedLog?.id == log.id) && !bakeLogVM.showUnsavedRecipePrompt

        return Button {
            bakeLogVM.showUnsavedRecipePrompt = false
            bakeLogVM.selectedLogID = log.id
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(log.displayTitle)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    if let rating = log.evaluation.overallRating {
                        HStack(spacing: 2) {
                            Image(systemName: "star.fill")
                                .font(.system(size: 8.5))
                            Text("\(rating)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                        }
                        .foregroundStyle(Color.logAmber)
                    }
                }

                if bakeLogVM.selectedRecipeFilterID == BakeLogViewModel.allRecipesFilterID {
                    Text(log.recipeSnapshot.recipeName)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.logTeal)
                        .lineLimit(1)
                }

                HStack(spacing: 6) {
                    Text(log.bakedAt.formatted(date: .abbreviated, time: .omitted))
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if !log.photos.isEmpty {
                        Label("\(log.photos.count)", systemImage: "photo")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if log.hasCommittedPlan {
                        Text("Plan Saved ✓")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Color.logTeal.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.logTeal)
                    } else if log.isCoached {
                        Text("Coached")
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 5.5)
                            .padding(.vertical, 1.5)
                            .background(Color.logAmber.opacity(0.15), in: Capsule())
                            .foregroundStyle(Color.logAmber)
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.logAmber.opacity(0.14) : Color.logCardSurface,
                in: RoundedRectangle(cornerRadius: 9)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9)
                    .stroke(isSelected ? Color.logAmber.opacity(0.55) : Color.logBorder.opacity(0.5), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Detail Pane

    @ViewBuilder
    private var detailPane: some View {
        if bakeLogVM.showUnsavedRecipePrompt {
            unsavedRecipeOnboardingPane
        } else if let log = bakeLogVM.selectedLog {
            ScrollView {
                VStack(alignment: .leading, spacing: 15) {
                    if let err = bakeLogVM.storeError {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .padding(10)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                    }

                    logHeaderCard(log: log)

                    if let outcome = log.coaching?.commitOutcome {
                        committedCoachingPlanBanner(outcome: outcome, log: log)
                    }

                    temperaturesCard(log: log)
                    timelineStagesCard(log: log)
                    evaluationCard(log: log)
                    photosCard(log: log)
                }
                .padding(18)
            }
            .background(Color(nsColor: .underPageBackgroundColor))
        } else {
            emptyDetailPane
        }
    }

    private var unsavedRecipeOnboardingPane: some View {
        VStack(spacing: 14) {
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 9) {
                    Image(systemName: "bookmark.circle.fill")
                        .font(.title2)
                        .foregroundStyle(Color.logAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Save Formula to Start Your Baker's Log")
                            .font(.headline)
                        Text("Every bake log is tied to a saved recipe so the AI Bake Coach can track adjustments from bake to bake.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                Divider()

                VStack(alignment: .leading, spacing: 4) {
                    Text("RECIPE NAME")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. Weekend Country Sourdough", text: $bakeLogVM.unsavedRecipeNameDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            _ = bakeLogVM.saveUnsavedFormulaAndCreateLog(recipeVM: recipeVM)
                        }
                }

                Text("Formula: \(recipeVM.generatedSubtitleForCurrentRecipe)")
                    .font(.caption)
                    .foregroundStyle(Color.logTeal)

                HStack {
                    Button("Cancel") {
                        bakeLogVM.showUnsavedRecipePrompt = false
                    }
                    Spacer()
                    Button("Save Recipe & Create Bake #1") {
                        _ = bakeLogVM.saveUnsavedFormulaAndCreateLog(recipeVM: recipeVM)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.logAmber)
                }
            }
            .padding(20)
            .frame(maxWidth: 460)
            .background(Color.logCardSurface, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.logBorder.opacity(0.7), lineWidth: 1))
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private var emptyDetailPane: some View {
        VStack(spacing: 12) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 32))
                .foregroundStyle(Color.logAmber.opacity(0.7))
            Text("Log a Recent Bake & Coach Together with AI")
                .font(.headline)
            Text("Record your bench temperatures, bulk fermentation rise, crumb & crust observations, and optional loaf photos—then collaborate with the AI Bake Coach on improvements for your next bake.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            Button {
                bakeLogVM.startNewLogFromWorkspace(recipeVM: recipeVM)
            } label: {
                Label("Log a Bake Now", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(.logAmber)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    // MARK: - 1. Log Header & As-Baked Baseline Card

    private func logHeaderCard(log: BakeLogEntry) -> some View {
        let solved = log.recipeSnapshot.solved

        return VStack(alignment: .leading, spacing: 11) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 8) {
                        Text("BAKE #\(log.bakeNumber)")
                            .font(.system(size: 10.5, weight: .bold))
                            .tracking(0.6)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2.5)
                            .background(Color.logAmber.opacity(0.16), in: Capsule())
                            .foregroundStyle(Color.logAmber)

                        let styleTmpl = log.recipeSnapshot.breadStyleTemplate
                        Label(styleTmpl.shortName, systemImage: styleTmpl.systemImage)
                            .font(.system(size: 10, weight: .semibold))
                            .padding(.horizontal, 6.5)
                            .padding(.vertical, 2)
                            .background(Color.logTeal.opacity(0.13), in: Capsule())
                            .foregroundStyle(Color.logTeal)

                        Text(log.recipeSnapshot.recipeName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.logTeal)
                            .lineLimit(1)

                        DatePicker(
                            "Baked",
                            selection: Binding(
                                get: { log.bakedAt },
                                set: { newDate in
                                    bakeLogVM.updateLog(id: log.id) { $0.bakedAt = newDate }
                                }
                            ),
                            displayedComponents: [.date, .hourAndMinute]
                        )
                        .labelsHidden()
                        .controlSize(.small)
                    }

                    HStack(spacing: 10) {
                        TextField(
                            "Optional session label (e.g. Warm Kitchen Test, Overnight 16h Retard)…",
                            text: Binding(
                                get: { log.title },
                                set: { newTitle in
                                    bakeLogVM.updateLog(id: log.id) { $0.title = newTitle }
                                }
                            )
                        )
                        .textFieldStyle(.roundedBorder)
                        .font(.callout)

                        starRatingControl(log: log)
                    }
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 7) {
                    Button {
                        bakeLogVM.flushPendingSaves()
                        if let fresh = bakeLogVM.logs.first(where: { $0.id == log.id }) {
                            dismiss()
                            onStartCoaching(fresh)
                        }
                    } label: {
                        Label(
                            log.isCoached ? "Resume AI Coaching" : "Coach This Bake with AI",
                            systemImage: "sparkles"
                        )
                        .fontWeight(.semibold)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.logAmber)
                    .help("Open Interactive AI Bake Coach side-by-side with your calculator")

                    HStack(spacing: 6) {
                        Button {
                            bakeLogVM.copyMarkdown(for: log)
                        } label: {
                            Label(
                                bakeLogVM.copiedConfirmationLogID == log.id ? "Copied" : "Copy Log",
                                systemImage: bakeLogVM.copiedConfirmationLogID == log.id ? "checkmark" : "doc.on.doc"
                            )
                            .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)

                        Button(role: .destructive) {
                            bakeLogVM.pendingDeleteLog = log
                        } label: {
                            Image(systemName: "trash")
                                .font(.caption2)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Delete this bake log")
                    }
                }
            }

            Divider()

            // Snapshotted As-Baked Formula summary bar
            DisclosureGroup(isExpanded: $bakeLogVM.isAsBakedFormulaExpanded) {
                VStack(alignment: .leading, spacing: 4) {
                    if let tf = solved.totalFlour?.value, let tw = solved.totalWater?.value, let td = solved.totalDoughWeight?.value {
                        Text("Total Flour: \(WeightRoundingMode.bakeryPrecision.formatGrams(tf)) · Total Water: \(WeightRoundingMode.bakeryPrecision.formatGrams(tw)) · Total Dough: \(WeightRoundingMode.bakeryPrecision.formatGrams(td))\(log.recipeSnapshot.loafCount.map { " (\($0) loaves)" } ?? "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    let flourDesc = log.recipeSnapshot.bakingContext.effectiveFlourDescription
                    if !flourDesc.isEmpty {
                        Text("Flours: \(flourDesc)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if !log.recipeSnapshot.bakingContext.bakingSetup.isEmpty {
                        Text("Baking Setup: \(log.recipeSnapshot.bakingContext.bakingSetup)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 4)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "lock.doc")
                        .font(.caption2)
                        .foregroundStyle(Color.logTeal)
                    Text("As-Baked Baseline:")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(log.recipeSnapshot.subtitle)
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.primary)
                    Spacer()
                }
            }
        }
        .padding(14)
        .background(Color.logCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.logBorder.opacity(0.6), lineWidth: 1))
    }

    private func starRatingControl(log: BakeLogEntry) -> some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { star in
                let isFilled = (log.evaluation.overallRating ?? 0) >= star
                Button {
                    bakeLogVM.updateLog(id: log.id) { entry in
                        if entry.evaluation.overallRating == star {
                            entry.evaluation.overallRating = nil
                        } else {
                            entry.evaluation.overallRating = star
                        }
                    }
                } label: {
                    Image(systemName: isFilled ? "star.fill" : "star")
                        .font(.system(size: 13))
                        .foregroundStyle(isFilled ? Color.logAmber : Color.secondary.opacity(0.45))
                }
                .buttonStyle(.plain)
                .help("Rate bake \(star) of 5")
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 4)
        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    private func committedCoachingPlanBanner(outcome: CoachingCommitOutcome, log: BakeLogEntry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark.seal.fill")
                    .foregroundStyle(Color.logTeal)
                Text("AGREED NEXT-BAKE ACTION PLAN · \(outcome.badgeLabel.uppercased())")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.logTeal)
                Spacer()
                Text(outcome.committedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            ForEach(outcome.summaryLines, id: \.self) { line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("•")
                        .foregroundStyle(Color.logTeal)
                    Text(line)
                        .font(.caption)
                }
            }
        }
        .padding(12)
        .background(Color.logTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.logTeal.opacity(0.35), lineWidth: 1))
    }

    // MARK: - 2. Temperatures Strip Card (1:1 A5 Bench Log Parity)

    private func temperaturesCard(log: BakeLogEntry) -> some View {
        let planned = log.recipeSnapshot.bakingContext

        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Label("BENCH TEMPERATURES (°C)", systemImage: "thermometer.medium")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.logAmber)
                Spacer()
                Text("Planned recipe targets shown in teal")
                    .font(.caption2)
                    .foregroundStyle(Color.logTeal)
            }

            HStack(alignment: .top, spacing: 10) {
                tempFieldColumn(
                    label: "AMBIENT",
                    placeholder: "e.g. 22°C",
                    planned: BakingContext.formatTemperatureDisplay(planned.ambientTempC),
                    text: Binding(
                        get: { log.temperatures.ambientTempC },
                        set: { val in bakeLogVM.updateLog(id: log.id) { $0.temperatures.ambientTempC = val } }
                    )
                )
                tempFieldColumn(
                    label: "FLOUR",
                    placeholder: "e.g. 21°C",
                    planned: "",
                    text: Binding(
                        get: { log.temperatures.flourTempC },
                        set: { val in bakeLogVM.updateLog(id: log.id) { $0.temperatures.flourTempC = val } }
                    )
                )
                tempFieldColumn(
                    label: "MIX WATER",
                    placeholder: "e.g. 32°C",
                    planned: BakingContext.formatTemperatureDisplay(planned.waterTemperatureC),
                    text: Binding(
                        get: { log.temperatures.waterTempC },
                        set: { val in bakeLogVM.updateLog(id: log.id) { $0.temperatures.waterTempC = val } }
                    )
                )
                tempFieldColumn(
                    label: "DOUGH (FDT)",
                    placeholder: "e.g. 25.5°C",
                    planned: "",
                    text: Binding(
                        get: { log.temperatures.finalDoughTempC },
                        set: { val in bakeLogVM.updateLog(id: log.id) { $0.temperatures.finalDoughTempC = val } }
                    )
                )
                tempFieldColumn(
                    label: "COLD RETARD",
                    placeholder: "e.g. 4°C",
                    planned: BakingContext.formatTemperatureDisplay(planned.coldRetardTempC),
                    text: Binding(
                        get: { log.temperatures.coldRetardTempC },
                        set: { val in bakeLogVM.updateLog(id: log.id) { $0.temperatures.coldRetardTempC = val } }
                    )
                )
                if let styleLabel = log.recipeSnapshot.breadStyleTemplate.styleMetricLabel {
                    tempFieldColumn(
                        label: styleLabel,
                        placeholder: log.recipeSnapshot.breadStyleTemplate.styleMetricPlaceholder ?? "—",
                        planned: "",
                        text: Binding(
                            get: { log.temperatures.styleMetricValue },
                            set: { val in bakeLogVM.updateLog(id: log.id) { $0.temperatures.styleMetricValue = val } }
                        )
                    )
                }
            }
        }
        .padding(14)
        .background(Color.logCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.logBorder.opacity(0.6), lineWidth: 1))
    }

    private func tempFieldColumn(
        label: String,
        placeholder: String,
        planned: String,
        text: Binding<String>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                if !planned.isEmpty {
                    Text(planned)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.logTeal)
                        .lineLimit(1)
                }
            }

            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospacedDigit())
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 3. Production Timeline Card (1:1 A5 Bench Log Parity)

    private func timelineStagesCard(log: BakeLogEntry) -> some View {
        let plannedTotal = log.recipeSnapshot.plannedTimeline.formattedTotalDuration

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("PRODUCTION TIMELINE (PLANNED VS. ACTUAL)", systemImage: "clock.fill")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.logAmber)

                if let plannedTotal {
                    Text("Planned \(plannedTotal)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.logAmber.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.logAmber)
                }

                Spacer()

                Button {
                    bakeLogVM.addStage(to: log.id)
                } label: {
                    Label("Add Phase", systemImage: "plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            VStack(spacing: 8) {
                ForEach(Array(log.stages.enumerated()), id: \.element.id) { idx, stage in
                    timelineStageRow(logID: log.id, index: idx, stage: stage, canRemove: log.stages.count > 1)
                }
            }
        }
        .padding(14)
        .background(Color.logCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.logBorder.opacity(0.6), lineWidth: 1))
    }

    private func timelineStageRow(logID: String, index: Int, stage: BakeStageLogEntry, canRemove: Bool) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .center, spacing: 8) {
                Text("\(index + 1)")
                    .font(.system(size: 10.5, weight: .bold).monospacedDigit())
                    .foregroundStyle(Color.logAmber)
                    .frame(width: 20, height: 20)
                    .background(Color.logAmber.opacity(0.15), in: Circle())

                TextField(
                    "Phase name",
                    text: Binding(
                        get: { stage.phase },
                        set: { newPhase in
                            bakeLogVM.updateLog(id: logID) { entry in
                                if let sIdx = entry.stages.firstIndex(where: { $0.id == stage.id }) {
                                    entry.stages[sIdx].phase = newPhase
                                }
                            }
                        }
                    )
                )
                .textFieldStyle(.plain)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(Color.logTeal)
                .frame(minWidth: 120, maxWidth: 210)

                if let planDur = stage.plannedDuration {
                    Text("Target: \(planDur)")
                        .font(.caption2.monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.logTeal.opacity(0.11), in: Capsule())
                        .foregroundStyle(Color.logTeal)
                }

                Spacer()

                HStack(spacing: 6) {
                    Text("Time / Dur:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField(
                        "e.g. 4h 30m",
                        text: Binding(
                            get: { stage.actualTimeOrDuration },
                            set: { val in
                                bakeLogVM.updateLog(id: logID) { entry in
                                    if let sIdx = entry.stages.firstIndex(where: { $0.id == stage.id }) {
                                        entry.stages[sIdx].actualTimeOrDuration = val
                                    }
                                }
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospacedDigit())
                    .frame(width: 98)

                    Text("Temp / Rise:")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    TextField(
                        "e.g. 25°C / +60%",
                        text: Binding(
                            get: { stage.tempOrRise },
                            set: { val in
                                bakeLogVM.updateLog(id: logID) { entry in
                                    if let sIdx = entry.stages.firstIndex(where: { $0.id == stage.id }) {
                                        entry.stages[sIdx].tempOrRise = val
                                    }
                                }
                            }
                        )
                    )
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospacedDigit())
                    .frame(width: 118)

                    if canRemove {
                        Button {
                            bakeLogVM.removeStage(stageID: stage.id, from: logID)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("Remove phase row")
                    }
                }
            }

            if !stage.plannedInstruction.isEmpty {
                Text(stage.plannedInstruction)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 28)
                    .lineLimit(2)
            }

            HStack(spacing: 6) {
                Text("Notes:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 28)
                TextField(
                    "Dough feel, extensibility, bubbles, shaping tension, steam/crust cues…",
                    text: Binding(
                        get: { stage.notes },
                        set: { val in
                            bakeLogVM.updateLog(id: logID) { entry in
                                if let sIdx = entry.stages.firstIndex(where: { $0.id == stage.id }) {
                                    entry.stages[sIdx].notes = val
                                }
                            }
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            }
        }
        .padding(10)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.logBorder.opacity(0.45), lineWidth: 0.8))
    }

    // MARK: - 4. Bake Evaluation & Sensory Card

    private func evaluationCard(log: BakeLogEntry) -> some View {
        let ev = log.evaluation
        let styleTmpl = log.recipeSnapshot.breadStyleTemplate
        let useClassicSourdoughFacets = (styleTmpl.id == .sourdoughBread)

        return VStack(alignment: .leading, spacing: 11) {
            HStack {
                Label("BAKE EVALUATION · \(styleTmpl.displayName.uppercased())", systemImage: "checklist")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.logAmber)
                Spacer()
            }

            if useClassicSourdoughFacets {
                evaluationChipRow(
                    title: "CRUMB",
                    items: CrumbOutcome.allCases,
                    selected: ev.crumb,
                    label: \.displayLabel
                ) { chosen in
                    bakeLogVM.updateLog(id: log.id) { $0.evaluation.crumb = chosen }
                }

                evaluationChipRow(
                    title: "CRUST",
                    items: CrustOutcome.allCases,
                    selected: ev.crust,
                    label: \.displayLabel
                ) { chosen in
                    bakeLogVM.updateLog(id: log.id) { $0.evaluation.crust = chosen }
                }

                HStack(alignment: .top, spacing: 16) {
                    evaluationChipRow(
                        title: "ACIDITY",
                        items: AcidityOutcome.allCases,
                        selected: ev.acidity,
                        label: \.displayLabel
                    ) { chosen in
                        bakeLogVM.updateLog(id: log.id) { $0.evaluation.acidity = chosen }
                    }

                    evaluationChipRow(
                        title: "OVEN SPRING",
                        items: OvenSpringOutcome.allCases,
                        selected: ev.ovenSpring,
                        label: \.displayLabel
                    ) { chosen in
                        bakeLogVM.updateLog(id: log.id) { $0.evaluation.ovenSpring = chosen }
                    }
                }
            } else {
                ForEach(styleTmpl.evaluationDimensions) { dim in
                    styleFacetChipRow(
                        title: dim.title,
                        options: dim.options,
                        selected: ev.styleFacets[dim.id]
                    ) { chosen in
                        bakeLogVM.updateLog(id: log.id) { entry in
                            if let chosen {
                                entry.evaluation.styleFacets[dim.id] = chosen
                            } else {
                                entry.evaluation.styleFacets.removeValue(forKey: dim.id)
                            }
                        }
                    }
                }
            }

            evaluationChipRow(
                title: "DOUGH HANDLING",
                items: DoughHandlingOutcome.allCases,
                selected: ev.doughHandling,
                label: \.displayLabel
            ) { chosen in
                bakeLogVM.updateLog(id: log.id) { $0.evaluation.doughHandling = chosen }
            }

            Divider()

            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("WHAT WORKED WELL")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "e.g. Thin blistered crust, creamy interior, great aroma…",
                        text: Binding(
                            get: { ev.whatWorkedWell },
                            set: { val in bakeLogVM.updateLog(id: log.id) { $0.evaluation.whatWorkedWell = val } }
                        ),
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                }
                .frame(maxWidth: .infinity)

                VStack(alignment: .leading, spacing: 4) {
                    Text("WHAT TO IMPROVE NEXT BAKE")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                    TextField(
                        "e.g. Slightly gummy base, spread out after scoring, want milder tang…",
                        text: Binding(
                            get: { ev.whatToImprove },
                            set: { val in bakeLogVM.updateLog(id: log.id) { $0.evaluation.whatToImprove = val } }
                        ),
                        axis: .vertical
                    )
                    .lineLimit(2...4)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(14)
        .background(Color.logCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).stroke(Color.logBorder.opacity(0.6), lineWidth: 1))
    }

    private func styleFacetChipRow(
        title: String,
        options: [String],
        selected: String?,
        onSelect: @escaping (String?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(Color.logTeal)

            FlowChipWrap(spacing: 6) {
                ForEach(options, id: \.self) { option in
                    let isSelected = (selected == option)
                    Button {
                        onSelect(isSelected ? nil : option)
                    } label: {
                        Text(option)
                            .font(.caption2.weight(isSelected ? .semibold : .regular))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                isSelected ? Color.logAmber.opacity(0.20) : Color.secondary.opacity(0.09),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.logAmber.opacity(0.65) : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(isSelected ? Color.logAmber : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func evaluationChipRow<T: Identifiable & Equatable>(
        title: String,
        items: [T],
        selected: T?,
        label: KeyPath<T, String>,
        onSelect: @escaping (T?) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.system(size: 9.5, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(Color.logTeal)

            FlowChipWrap(spacing: 6) {
                ForEach(items) { item in
                    let isSelected = (selected == item)
                    Button {
                        onSelect(isSelected ? nil : item)
                    } label: {
                        Text(item[keyPath: label])
                            .font(.caption2.weight(isSelected ? .semibold : .regular))
                            .padding(.horizontal, 9)
                            .padding(.vertical, 4)
                            .background(
                                isSelected ? Color.logAmber.opacity(0.20) : Color.secondary.opacity(0.09),
                                in: Capsule()
                            )
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.logAmber.opacity(0.65) : Color.clear, lineWidth: 1)
                            )
                            .foregroundStyle(isSelected ? Color.logAmber : .primary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - 5. Loaf & Crumb Photos Card (Multimodal AI Visual Diagnosis)

    private func photosCard(log: BakeLogEntry) -> some View {
        let canAddMore = log.photos.count < BakePhotoAttachment.maxPhotosPerLog

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("LOAF & CRUMB PHOTOS (OPTIONAL · MULTIMODAL AI DIAGNOSIS)", systemImage: "camera.viewfinder")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.logAmber)

                Spacer()

                Text("\(log.photos.count)/\(BakePhotoAttachment.maxPhotosPerLog)")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                Button {
                    bakeLogVM.presentPhotoPicker(for: log.id)
                } label: {
                    Label("Attach Photos…", systemImage: "photo.badge.plus")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!canAddMore)
            }

            if log.photos.isEmpty {
                Button {
                    bakeLogVM.presentPhotoPicker(for: log.id)
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "photo.on.rectangle.angled")
                            .font(.title3)
                            .foregroundStyle(Color.logTeal)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Drop crumb, crust, or dough photos here — or click to browse")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.primary)
                            Text("Gemini 4 visually inspects crumb alveoli distribution, crust blistering, and scoring ear opening alongside your numbers.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        bakeLogVM.isPhotoDropTargeted ? Color.logTeal.opacity(0.12) : Color(nsColor: .textBackgroundColor).opacity(0.55),
                        in: RoundedRectangle(cornerRadius: 9)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 9)
                            .strokeBorder(
                                bakeLogVM.isPhotoDropTargeted ? Color.logTeal : Color.logBorder.opacity(0.7),
                                style: StrokeStyle(lineWidth: 1, dash: [5, 4])
                            )
                    )
                }
                .buttonStyle(.plain)
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(log.photos) { photo in
                        photoTile(logID: log.id, photo: photo, styleTemplate: log.recipeSnapshot.breadStyleTemplate)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.logCardSurface, in: RoundedRectangle(cornerRadius: 11))
        .overlay(
            RoundedRectangle(cornerRadius: 11)
                .stroke(bakeLogVM.isPhotoDropTargeted ? Color.logTeal : Color.logBorder.opacity(0.6), lineWidth: bakeLogVM.isPhotoDropTargeted ? 1.5 : 1)
        )
        .onDrop(of: [.fileURL], isTargeted: $bakeLogVM.isPhotoDropTargeted) { providers in
            handleDroppedFileProviders(providers, logID: log.id)
        }
    }

    private func photoTile(logID: String, photo: BakePhotoAttachment, styleTemplate: BreadStyleTemplate) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                bakeLogVM.previewPhoto = photo
            } label: {
                ZStack {
                    if let nsImg = bakeLogVM.nsImage(for: photo) {
                        Image(nsImage: nsImg)
                            .resizable()
                            .scaledToFill()
                    } else {
                        Color.secondary.opacity(0.15)
                        Image(systemName: "photo")
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 76, height: 76)
                .clipShape(RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.logBorder.opacity(0.5), lineWidth: 0.8))
            }
            .buttonStyle(.plain)
            .help("Click to inspect full image")

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Picker(
                        "Type",
                        selection: Binding(
                            get: { photo.kind },
                            set: { newKind in
                                bakeLogVM.updateLog(id: logID) { entry in
                                    if let idx = entry.photos.firstIndex(where: { $0.id == photo.id }) {
                                        entry.photos[idx].kind = newKind
                                    }
                                }
                            }
                        )
                    ) {
                        ForEach(BakePhotoKind.allCases) { kind in
                            Text(styleTemplate.photoLabel(for: kind)).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .controlSize(.small)

                    Spacer()

                    Button {
                        bakeLogVM.removePhoto(photo, from: logID)
                    } label: {
                        Image(systemName: "trash")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Remove photo")
                }

                TextField(
                    "Optional note (e.g. center cut)…",
                    text: Binding(
                        get: { photo.caption },
                        set: { val in
                            bakeLogVM.updateLog(id: logID) { entry in
                                if let idx = entry.photos.firstIndex(where: { $0.id == photo.id }) {
                                    entry.photos[idx].caption = val
                                }
                            }
                        }
                    )
                )
                .textFieldStyle(.roundedBorder)
                .font(.caption2)
            }
        }
        .padding(9)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.logBorder.opacity(0.5), lineWidth: 0.8))
    }

    private func photoPreviewModal(_ photo: BakePhotoAttachment) -> some View {
        VStack(spacing: 12) {
            HStack {
                Label(photo.promptLabel, systemImage: photo.kind.systemImage)
                    .font(.headline)
                Spacer()
                Button("Close") {
                    bakeLogVM.previewPhoto = nil
                }
                .keyboardShortcut(.cancelAction)
            }

            if let nsImg = bakeLogVM.nsImage(for: photo) {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 720, maxHeight: 520)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .padding(18)
        .frame(minWidth: 520, minHeight: 420)
    }

    private func handleDroppedFileProviders(_ providers: [NSItemProvider], logID: String) -> Bool {
        guard !providers.isEmpty else { return false }
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL? = {
                    if let data = item as? Data {
                        return URL(dataRepresentation: data, relativeTo: nil)
                    }
                    return item as? URL
                }()
                if let url = resolvedURL {
                    Task { @MainActor in
                        bakeLogVM.importPhotos(from: [url], for: logID)
                    }
                }
            }
        }
        return true
    }
}

/// Lightweight wrapping layout for evaluation chips.
private struct FlowChipWrap<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        FlowLayout(spacing: spacing) {
            content
        }
    }
}

private struct FlowLayout: Layout {
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var maxX: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
            maxX = max(maxX, x - spacing)
        }
        return CGSize(width: maxX, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            rowHeight = max(rowHeight, size.height)
            x += size.width + spacing
        }
    }
}
