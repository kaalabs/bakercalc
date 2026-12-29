import SwiftUI
import BakerCalcCore

// Warm artisan bakery accent palette
private extension Color {
    static let bakeryAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let bakeryWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let bakeryTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let cardSurface = Color(nsColor: .controlBackgroundColor)
    static let subtleBorder = Color(nsColor: .separatorColor)
}

struct ContentView: View {
    @Bindable var viewModel: RecipeViewModel
    @Bindable var auditViewModel: RecipeAuditViewModel
    @Bindable var bakeLogViewModel: BakeLogViewModel
    @Bindable var updateViewModel: AppUpdateViewModel
    let onPrint: () -> Void
    let onExportPDF: () -> Void

    var body: some View {
        let result = viewModel.solved

        HSplitView {
            // Left Pane: Inputs
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    recipeHeaderCard
                    inputBasisCard
                    variablesCard(result: result)
                    RecipeFlourBlendCard(viewModel: viewModel, solved: result)
                    targetScalingCard(result: result)
                    notesCard
                    RecipeMetadataCard(
                        viewModel: viewModel,
                        isExpanded: $viewModel.isMetadataCardExpanded,
                        includeSpecificQuestion: false
                    )
                }
                .padding(18)
            }
            .frame(minWidth: 380, idealWidth: 440, maxWidth: 540)
            .background(Color(nsColor: .windowBackgroundColor))

            // Center Pane: Calculated Formula & Net Mixing Sheet
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    statusBanners(result: result)
                    heroMetricsStrip(result: result)

                    if result.status == .solved || result.totalFlour != nil {
                        finalMixCard(result: result)
                    }

                    if !viewModel.bakingContext.flourBlend.isEmpty {
                        FlourBlendAnalysisCard(viewModel: viewModel, solved: result)
                    }

                    if let levain = result.levainBreakdown {
                        levainBreakdownCard(levain: levain)
                    }

                    if result.status == .solved || result.status == .needsWeightAnchor {
                        masterFormulaCard(result: result)
                    }

                    if let yeastGrams = result.yeastGrams?.value, yeastGrams > 0.0001 {
                        yeastEquivalentsCard(grams: yeastGrams, currentType: result.yeastType)
                    }
                }
                .padding(20)
            }
            .frame(minWidth: 460)
            .background(Color(nsColor: .underPageBackgroundColor))

            // Right Pane: Permanent AI Baker Consultant, Bake Coach & Recipe Check Panel
            AIRecipeAuditView(recipeVM: viewModel, auditVM: auditViewModel, bakeLogVM: bakeLogViewModel)
                .frame(minWidth: 400, idealWidth: 470, maxWidth: 620)
        }
        .frame(minWidth: 1240, minHeight: 680)
        .appUpdateOverlay(updateVM: updateViewModel)
        .sheet(isPresented: $viewModel.isSaveRecipeSheetPresented) {
            SaveRecipeSheet(
                viewModel: viewModel,
                onDidSaveRecipe: { saved in
                    auditViewModel.completePendingCoachingIterationSave(
                        savedRecipe: saved,
                        recipeVM: viewModel,
                        bakeLogVM: bakeLogViewModel
                    )
                },
                onDidCancel: {
                    auditViewModel.cancelPendingCoachingIterationSave()
                }
            )
        }
        .sheet(isPresented: $viewModel.isManageRecipesSheetPresented) {
            ManageSavedRecipesSheet(viewModel: viewModel, bakeLogVM: bakeLogViewModel)
        }
        .sheet(isPresented: $viewModel.isFlourDatabaseSheetPresented) {
            FlourDatabaseSheet(viewModel: viewModel, auditViewModel: auditViewModel)
        }
        .sheet(isPresented: $bakeLogViewModel.isSheetPresented) {
            BakeLogSheetView(
                recipeVM: viewModel,
                bakeLogVM: bakeLogViewModel,
                onStartCoaching: { log in
                    auditViewModel.startOrResumeBakeCoaching(
                        for: log,
                        recipeVM: viewModel,
                        bakeLogVM: bakeLogViewModel
                    )
                }
            )
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Menu {
                    if !viewModel.savedRecipes.isEmpty {
                        Section("Saved Recipes") {
                            ForEach(viewModel.savedRecipes) { recipe in
                                Button {
                                    viewModel.applyPreset(recipe)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(viewModel.activeRecipeID == recipe.id ? "✓ \(recipe.name)" : recipe.name)
                                        Text(recipe.subtitle)
                                    }
                                }
                            }
                        }
                    } else {
                        Text("No saved recipes yet")
                    }

                    Divider()

                    if let activeSaved = viewModel.activeSavedRecipe {
                        Button {
                            viewModel.updateActiveSavedRecipe()
                        } label: {
                            Label("Update \"\(activeSaved.name)\"", systemImage: "square.and.arrow.down")
                        }

                        Button {
                            viewModel.presentSaveAsNewSheet()
                        } label: {
                            Label("Save as New Recipe…", systemImage: "plus.square.on.square")
                        }
                    } else {
                        Button {
                            viewModel.presentSaveAsNewSheet()
                        } label: {
                            Label("Save Current Recipe…", systemImage: "square.and.arrow.down")
                        }
                    }

                    if !viewModel.savedRecipes.isEmpty {
                        Button {
                            viewModel.isManageRecipesSheetPresented = true
                        } label: {
                            Label("Manage Saved Recipes…", systemImage: "slider.horizontal.3")
                        }
                    }

                    Divider()

                    Button("Clear All Variables", role: .destructive) {
                        viewModel.clearAll()
                    }
                } label: {
                    Label("Recipes", systemImage: "book.pages")
                }
                .help("Load a saved or example recipe, or save your current formula")

                if let activeSaved = viewModel.activeSavedRecipe,
                   viewModel.hasUnsavedChangesForActiveSavedRecipe {
                    Button {
                        viewModel.updateActiveSavedRecipe()
                    } label: {
                        Label("Update", systemImage: "square.and.arrow.down")
                    }
                    .tint(.bakeryAmber)
                    .help("Save changes to \"\(activeSaved.name)\" (⌘S)")
                } else {
                    Button {
                        viewModel.presentSaveAsNewSheet()
                    } label: {
                        Label(
                            viewModel.recipeSavedConfirmation ?? "Save Recipe",
                            systemImage: viewModel.recipeSavedConfirmation != nil ? "checkmark.circle.fill" : "square.and.arrow.down"
                        )
                    }
                    .tint(viewModel.recipeSavedConfirmation != nil ? .bakeryTeal : nil)
                    .help("Save current formula to the Recipes picker (⌘S)")
                }
                Button {
                    viewModel.openFlourDatabase()
                } label: {
                    Label("Flour DB", systemImage: "leaf.circle")
                }
                .help("Browse, add, modify, or delete European & custom flours (⇧⌘F)")

                Button {
                    bakeLogViewModel.openBrowser(forRecipeID: viewModel.activeRecipeID)
                } label: {
                    let activeLogsCount = viewModel.activeRecipeID.map { bakeLogViewModel.logs(forRecipeID: $0).count } ?? 0
                    Label(
                        activeLogsCount > 0 ? "Baker's Log (\(activeLogsCount))" : "Baker's Log",
                        systemImage: "list.clipboard"
                    )
                }
                .help("Record or inspect Baker's Logs and launch Interactive AI Bake Coaching (⇧⌘L)")
            }

            ToolbarItemGroup(placement: .automatic) {
                Menu {
                    Picker("Rounding", selection: $viewModel.roundingMode) {
                        ForEach(WeightRoundingMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(viewModel.roundingMode.rawValue)
                        .lineLimit(1)
                        .fixedSize()
                }
                .fixedSize()
                .help("Choose gram display precision")

                Menu {
                    Picker("A4 Layout", selection: $viewModel.printLayout) {
                        ForEach(PrintSheetLayout.allCases) { layout in
                            Text(layout.rawValue).tag(layout)
                        }
                    }
                    .pickerStyle(.inline)
                } label: {
                    Text(viewModel.printLayout.rawValue)
                        .lineLimit(1)
                        .fixedSize()
                }
                .fixedSize()
                .help("Choose how two A5 templates are arranged on the A4 landscape sheet")

                Button(action: onExportPDF) {
                    Label("Export A4 PDF", systemImage: "doc.richtext")
                }
                .disabled(!result.isPrintable)
                .help("Save the A4 landscape sheet (2× A5 templates) as a PDF (⇧⌘E)")

                Button(action: onPrint) {
                    Label("Print A4", systemImage: "printer")
                }
                .buttonStyle(.borderedProminent)
                .tint(.bakeryAmber)
                .disabled(!result.isPrintable)
                .help("Print on A4 landscape media with 2× A5 templates (⌘P)")
            }
        }
    }

    // MARK: - Left Column Cards

    private var recipeHeaderCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RECIPE NAME")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. Country Sourdough", text: $viewModel.recipeName)
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("LOAVES")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("—", text: $viewModel.loafCountText)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .frame(width: 64)
                }
            }

            // Saved status & quick-save bar
            HStack(spacing: 8) {
                if let confirmation = viewModel.recipeSavedConfirmation {
                    Label("\(confirmation) to Recipes", systemImage: "checkmark.circle.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.bakeryTeal)
                } else if viewModel.activeSavedRecipe != nil {
                    if viewModel.hasUnsavedChangesForActiveSavedRecipe {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color.bakeryAmber)
                                .frame(width: 6, height: 6)
                            Text("Modified saved recipe")
                                .font(.caption)
                                .foregroundStyle(Color.bakeryAmber)
                        }
                    } else {
                        Label("Saved in Recipes", systemImage: "bookmark.fill")
                            .font(.caption)
                            .foregroundStyle(Color.bakeryTeal)
                    }
                } else {
                    Text("Unsaved formula")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                if viewModel.activeSavedRecipe != nil {
                    if viewModel.hasUnsavedChangesForActiveSavedRecipe {
                        Button("Update") {
                            viewModel.updateActiveSavedRecipe()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.bakeryAmber)
                        .controlSize(.small)
                        .help("Update this saved recipe with your latest edits (⌘S)")
                    }

                    Button("Save Copy…") {
                        viewModel.presentSaveAsNewSheet()
                    }
                    .buttonStyle(.link)
                    .font(.caption)
                    .help("Save a separate copy in the Recipes picker (⇧⌘S)")
                } else {
                    Button {
                        viewModel.presentSaveAsNewSheet()
                    } label: {
                        Label("Save Recipe…", systemImage: "square.and.arrow.down")
                            .font(.caption.weight(.medium))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Save this formula so it appears in the Recipes picker (⌘S)")
                }
            }

            if let storeError = viewModel.recipeStoreError {
                Text(storeError)
                    .font(.caption2)
                    .foregroundStyle(.red)
            }

            Divider()

            bakersLogQuickStrip
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    @ViewBuilder
    private var bakersLogQuickStrip: some View {
        let recipeLogs = viewModel.activeRecipeID.map { bakeLogViewModel.logs(forRecipeID: $0) } ?? []
        HStack(spacing: 8) {
            Image(systemName: "list.clipboard")
                .font(.caption)
                .foregroundStyle(Color.bakeryAmber)

            if let latest = recipeLogs.first {
                Button {
                    bakeLogViewModel.openBrowser(forRecipeID: latest.recipeID, selectingLogID: latest.id)
                } label: {
                    HStack(spacing: 4) {
                        Text("\(recipeLogs.count) bake\(recipeLogs.count == 1 ? "" : "s")")
                            .font(.caption.weight(.medium))
                        Text("·")
                            .foregroundStyle(.tertiary)
                        Text(latest.displayTitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        if let rating = latest.evaluation.overallRating {
                            Text("★\(rating)")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.bakeryAmber)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Open Baker's Log history for this recipe")
            } else {
                Text("No bakes logged yet")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: 4)

            Button {
                bakeLogViewModel.startNewLogFromWorkspace(recipeVM: viewModel)
            } label: {
                Label("Log Bake", systemImage: "plus")
                    .font(.caption2.weight(.medium))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
            .help("Record a new Baker's Log entry for this formula (⌥⌘L)")

            if let latest = recipeLogs.first {
                Button {
                    auditViewModel.startOrResumeBakeCoaching(
                        for: latest,
                        recipeVM: viewModel,
                        bakeLogVM: bakeLogViewModel
                    )
                } label: {
                    Label("Coach", systemImage: "sparkles")
                        .font(.caption2.weight(.semibold))
                }
                .buttonStyle(.borderedProminent)
                .tint(.bakeryAmber)
                .controlSize(.mini)
                .help("Collaborate with the AI Bake Coach on \(latest.displayTitle)")
            }
        }
    }

    private var inputBasisCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("FLOUR & WATER INPUT BASIS")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            Picker("Input Basis", selection: Binding(
                get: { viewModel.inputBasis },
                set: { viewModel.switchInputBasis(to: $0) }
            )) {
                ForEach(InputBasis.allCases) { basis in
                    Text(basis.rawValue).tag(basis)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(viewModel.inputBasis.subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    private func variablesCard(result: SolvedRecipe) -> some View {
        let flourDisplayValue = (viewModel.inputBasis == .totalFormula)
            ? result.totalFlour?.value
            : result.netFlour?.value
        let waterDisplayValue = (viewModel.inputBasis == .totalFormula)
            ? result.totalWater?.value
            : result.netWater?.value

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("FORMULA VARIABLES")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Clear") {
                    viewModel.clearAll()
                }
                .buttonStyle(.link)
                .font(.caption)
            }

            // Column Headers
            HStack(spacing: 10) {
                Text("Ingredient")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Grams (g)")
                    .frame(width: 112, alignment: .trailing)
                Text("Baker's %")
                    .frame(width: 102, alignment: .trailing)
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 2)

            Divider()

            // 1. FLOUR
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.inputBasis == .totalFormula ? "Total Flour" : "Net Flour")
                        .font(.body.weight(.medium))
                    Text(viewModel.inputBasis == .totalFormula ? "100% baseline" : "Bowl flour")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SolverNumberField(
                    text: $viewModel.flourGramsText,
                    unit: "g",
                    calculatedText: flourDisplayValue.map { viewModel.roundingMode.formatGrams($0) },
                    isMicro: false
                )
                .frame(width: 112)

                // Flour % is always 100% in Total Formula mode (or net flour % in Net Mix mode)
                HStack(spacing: 4) {
                    Spacer()
                    if viewModel.inputBasis == .totalFormula {
                        Text("100%")
                            .font(.body.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.secondary)
                    } else if let nf = result.netFlour?.value, let tf = result.totalFlour?.value, tf > 0 {
                        Text(WeightRoundingMode.formatPercent((nf / tf) * 100))
                            .font(.body.monospacedDigit())
                            .foregroundStyle(Color.bakeryTeal)
                    } else {
                        Text("100%")
                            .font(.body.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 8)
                .frame(width: 102, height: 28)
                .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
            }

            // 2. WATER
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.inputBasis == .totalFormula ? "Total Water" : "Net Water")
                        .font(.body.weight(.medium))
                    Text("True hydration %")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SolverNumberField(
                    text: $viewModel.waterGramsText,
                    unit: "g",
                    calculatedText: waterDisplayValue.map { viewModel.roundingMode.formatGrams($0) },
                    isMicro: false
                )
                .frame(width: 112)

                SolverNumberField(
                    text: $viewModel.waterPercentText,
                    unit: "%",
                    calculatedText: result.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) },
                    isMicro: false
                )
                .frame(width: 102)
            }

            Divider()

            // 3. LEVAIN + LEVAIN HYDRATION
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Levain")
                            .font(.body.weight(.medium))
                        Text("Inoculation / preferment")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    SolverNumberField(
                        text: $viewModel.levainGramsText,
                        unit: "g",
                        calculatedText: result.levainGrams.flatMap {
                            $0.origin == .defaultZero ? "0 g" : viewModel.roundingMode.formatGrams($0.value)
                        },
                        isMicro: false,
                        isZeroDefault: result.levainGrams?.origin == .defaultZero
                    )
                    .frame(width: 112)

                    SolverNumberField(
                        text: $viewModel.levainPercentText,
                        unit: "%",
                        calculatedText: result.levainPercent.flatMap {
                            $0.origin == .defaultZero ? "0%" : WeightRoundingMode.formatPercent($0.value)
                        },
                        isMicro: false,
                        isZeroDefault: result.levainPercent?.origin == .defaultZero
                    )
                    .frame(width: 102)
                }

                // Levain Hydration Sub-row
                HStack(spacing: 6) {
                    Image(systemName: "drop.halffull")
                        .font(.caption)
                        .foregroundStyle(Color.bakeryAmber)
                    Text("Levain Hydration:")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    TextField("100", text: $viewModel.levainHydrationText)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .font(.caption)
                        .frame(width: 52)
                    Text("%")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    Spacer()

                    ForEach([50, 60, 100, 125], id: \.self) { hydr in
                        let isSelected = abs((RecipeViewModel.parseNumber(viewModel.levainHydrationText) ?? -1) - Double(hydr)) < 0.1
                        Button("\(hydr)%") {
                            viewModel.levainHydrationText = "\(hydr)"
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.monospacedDigit().weight(isSelected ? .semibold : .regular))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(
                            isSelected ? Color.bakeryAmber.opacity(0.2) : Color.secondary.opacity(0.1),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.bakeryAmber : .secondary)
                    }
                }
                .padding(.leading, 8)
            }

            Divider()

            // 4. YEAST + YEAST TYPE
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Yeast")
                            .font(.body.weight(.medium))
                        Text(viewModel.yeastType.shortName)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    SolverNumberField(
                        text: $viewModel.yeastGramsText,
                        unit: "g",
                        calculatedText: result.yeastGrams.flatMap {
                            $0.origin == .defaultZero ? "0 g" : viewModel.roundingMode.formatGrams($0.value, isMicroIngredient: true)
                        },
                        isMicro: true,
                        isZeroDefault: result.yeastGrams?.origin == .defaultZero
                    )
                    .frame(width: 112)

                    SolverNumberField(
                        text: $viewModel.yeastPercentText,
                        unit: "%",
                        calculatedText: result.yeastPercent.flatMap {
                            $0.origin == .defaultZero ? "0%" : WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true)
                        },
                        isMicro: true,
                        isZeroDefault: result.yeastPercent?.origin == .defaultZero
                    )
                    .frame(width: 102)
                }

                HStack(spacing: 8) {
                    Text("Yeast Type:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Picker("Yeast Type", selection: Binding(
                        get: { viewModel.yeastType },
                        set: { viewModel.convertYeastType(to: $0, scaleExistingDosage: true) }
                    )) {
                        ForEach(YeastType.allCases) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.small)
                    Spacer()
                }
                .padding(.leading, 8)
            }

            Divider()

            // 5. SALT (OPTIONAL)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Salt")
                            .font(.body.weight(.medium))
                        if viewModel.saltGramsText.isEmpty && viewModel.saltPercentText.isEmpty {
                            Button("2%") {
                                viewModel.saltPercentText = "2"
                            }
                            .buttonStyle(.plain)
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                            .help("Quick-fill standard 2% bakery salt")
                        }
                    }
                    Text("Optional (typ. 1.8–2.2%)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SolverNumberField(
                    text: $viewModel.saltGramsText,
                    unit: "g",
                    calculatedText: result.saltGrams.flatMap {
                        $0.origin == .defaultZero ? "0 g" : viewModel.roundingMode.formatGrams($0.value, isMicroIngredient: true)
                    },
                    isMicro: true,
                    isZeroDefault: result.saltGrams?.origin == .defaultZero
                )
                .frame(width: 112)

                SolverNumberField(
                    text: $viewModel.saltPercentText,
                    unit: "%",
                    calculatedText: result.saltPercent.flatMap {
                        $0.origin == .defaultZero ? "0%" : WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true)
                    },
                    isMicro: true,
                    isZeroDefault: result.saltPercent?.origin == .defaultZero
                )
                .frame(width: 102)
            }

            Divider()

            HStack(spacing: 6) {
                Circle()
                    .fill(Color.bakeryTeal)
                    .frame(width: 7, height: 7)
                Text("Leave any field blank to calculate it automatically from the others.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    private func targetScalingCard(result: SolvedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TARGET TOTAL DOUGH WEIGHT")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text("Optional: clear Flour (g) to scale batch backwards")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()

                SolverNumberField(
                    text: $viewModel.targetDoughWeightText,
                    unit: "g",
                    calculatedText: result.totalDoughWeight.map { viewModel.roundingMode.formatGrams($0.value) },
                    isMicro: false
                )
                .frame(width: 126)
            }
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("BAKER'S NOTES (INCLUDED WHEN PRINTING)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextEditor(text: $viewModel.bakerNotes)
                .font(.callout)
                .frame(minHeight: 96, maxHeight: 180)
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.subtleBorder.opacity(0.7), lineWidth: 1))
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    // MARK: - Right Column Cards (Calculated Formula Sheet)

    @ViewBuilder
    private func statusBanners(result: SolvedRecipe) -> some View {
        ForEach(result.issues) { issue in
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: iconName(for: issue.severity))
                    .foregroundStyle(iconColor(for: issue.severity))
                    .font(.body)
                    .padding(.top, 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(issue.title)
                        .font(.subheadline.weight(.semibold))
                    Text(issue.detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer()

                if result.status == .needsWeightAnchor && issue.id == "needs-anchor" {
                    Button("Scale to 1,000 g Flour") {
                        viewModel.scaleToTotalFlour(1000)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.bakeryAmber)
                    .controlSize(.small)
                }
            }
            .padding(12)
            .background(iconColor(for: issue.severity).opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(iconColor(for: issue.severity).opacity(0.35), lineWidth: 1)
            )
        }
    }

    private func heroMetricsStrip(result: SolvedRecipe) -> some View {
        let loafSubtitle: String = {
            guard let total = result.totalDoughWeight?.value, let count = viewModel.loafCount, count > 1 else {
                return result.totalMassPercent.map { "Mass factor \(WeightRoundingMode.formatPercent($0))" } ?? "All ingredients"
            }
            return "\(count) × \(viewModel.roundingMode.formatGrams(total / Double(count)))"
        }()

        let mixHydrSubtitle: String = {
            guard result.hasLevain,
                  let trueH = result.trueHydrationPercent?.value,
                  let mixH = result.mixHydrationPercent else {
                return "No levain shift"
            }
            let diff = mixH - trueH
            if abs(diff) < 0.05 { return "Matches true hydr." }
            let sign = diff > 0 ? "+" : ""
            return "\(sign)\(String(format: "%.1f", diff))% vs true"
        }()

        return LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ], spacing: 10) {
            MetricTile(
                title: "Total Dough",
                value: result.totalDoughWeight.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                subtitle: loafSubtitle,
                accent: .bakeryAmber
            )
            MetricTile(
                title: "True Hydration",
                value: result.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                subtitle: "Total water ÷ total flour",
                accent: .bakeryTeal
            )
            MetricTile(
                title: "Mix Hydration",
                value: result.mixHydrationPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—",
                subtitle: mixHydrSubtitle,
                accent: .secondary
            )
            MetricTile(
                title: "Pre-Fermented",
                value: result.prefermentedFlourPercent.map { WeightRoundingMode.formatPercent($0) } ?? "0%",
                subtitle: result.hasLevain
                    ? "PFF (\(WeightRoundingMode.formatPercent(result.levainPercent?.value ?? 0)) levain)"
                    : "Straight dough",
                accent: .bakeryWheat
            )
        }
    }

    private func finalMixCard(result: SolvedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("FINAL DOUGH MIX (NET DOSAGES)")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Color.bakeryAmber)
                    Text("Exact weights to measure into the mixing bowl")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if result.hasLevain {
                    Label("Levain distributed", systemImage: "arrow.triangle.branch")
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color.bakeryTeal.opacity(0.12), in: Capsule())
                        .foregroundStyle(Color.bakeryTeal)
                }
            }

            // Table Header
            HStack {
                Text("Ingredient")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Net Weight")
                    .frame(width: 96, alignment: .trailing)
                Text("% of Total Flour")
                    .frame(width: 106, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            Divider()

            let tf = result.totalFlour?.value ?? 0

            // Net Flour
            if let nf = result.netFlour?.value {
                let flourSub: String? = result.levainBreakdown.map { lb in
                    "\(viewModel.roundingMode.formatGrams(tf)) total − \(viewModel.roundingMode.formatGrams(lb.flourGrams)) levain flour"
                }
                FormulaTableRow(
                    name: result.hasLevain ? "Net Flour (Final Mix)" : "Flour",
                    detail: flourSub,
                    grams: viewModel.roundingMode.formatGrams(nf),
                    percent: tf > 0 ? WeightRoundingMode.formatPercent((nf / tf) * 100) : "—",
                    isEmphasized: true
                )
            }

            // Net Water
            if let nw = result.netWater?.value, let tw = result.totalWater?.value {
                let waterSub: String? = result.levainBreakdown.map { lb in
                    "\(viewModel.roundingMode.formatGrams(tw)) total − \(viewModel.roundingMode.formatGrams(lb.waterGrams)) levain water"
                }
                FormulaTableRow(
                    name: result.hasLevain ? "Net Water (Final Mix)" : "Water",
                    detail: waterSub,
                    grams: viewModel.roundingMode.formatGrams(nw),
                    percent: tf > 0 ? WeightRoundingMode.formatPercent((nw / tf) * 100) : "—",
                    isEmphasized: true
                )
            }

            // Levain
            if let lb = result.levainBreakdown {
                FormulaTableRow(
                    name: "Ripe Levain (\(WeightRoundingMode.formatPercent(lb.hydrationPercent)) hydr.)",
                    detail: "Contains \(viewModel.roundingMode.formatGrams(lb.flourGrams)) flour + \(viewModel.roundingMode.formatGrams(lb.waterGrams)) water",
                    grams: viewModel.roundingMode.formatGrams(lb.totalGrams),
                    percent: WeightRoundingMode.formatPercent(lb.levainPercent),
                    isEmphasized: true
                )
            }

            // Yeast
            if let y = result.yeastGrams?.value, y > 0.0001 {
                FormulaTableRow(
                    name: "Yeast (\(result.yeastType.shortName))",
                    detail: nil,
                    grams: viewModel.roundingMode.formatGrams(y, isMicroIngredient: true),
                    percent: result.yeastPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—",
                    isEmphasized: false
                )
            }

            // Salt
            if let s = result.saltGrams?.value, s > 0.0001 {
                FormulaTableRow(
                    name: "Salt",
                    detail: nil,
                    grams: viewModel.roundingMode.formatGrams(s, isMicroIngredient: true),
                    percent: result.saltPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—",
                    isEmphasized: false
                )
            }

            Divider()

            // Total Dough Row
            if let total = result.totalDoughWeight?.value {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Total Dough Weight")
                            .font(.body.weight(.bold))
                        if let count = viewModel.loafCount, count > 1 {
                            Text("Yields \(count) loaves at \(viewModel.roundingMode.formatGrams(total / Double(count))) each")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Text(viewModel.roundingMode.formatGrams(total))
                        .font(.body.monospacedDigit().weight(.bold))
                        .frame(width: 96, alignment: .trailing)

                    Text(result.totalMassPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—")
                        .font(.body.monospacedDigit().weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 106, alignment: .trailing)
                }
            }
        }
        .padding(16)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bakeryAmber.opacity(0.35), lineWidth: 1.2))
    }

    private func levainBreakdownCard(levain: LevainBreakdown) -> some View {
        let flourRatio = levain.totalGrams > 0 ? levain.flourGrams / levain.totalGrams : 0.5

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("LEVAIN / PREFERMENT BREAKDOWN")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(WeightRoundingMode.formatPercent(levain.hydrationPercent)) Hydration · \(WeightRoundingMode.formatPercent(levain.prefermentedFlourPercent)) PFF")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(Color.bakeryTeal)
            }

            // Visual proportion bar
            GeometryReader { geo in
                HStack(spacing: 2) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.bakeryWheat)
                        .frame(width: max(8, geo.size.width * flourRatio - 1))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.bakeryTeal)
                        .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 10)

            HStack(spacing: 16) {
                HStack(spacing: 6) {
                    Circle().fill(Color.bakeryWheat).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Flour in Levain")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(viewModel.roundingMode.formatGrams(levain.flourGrams))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                }

                HStack(spacing: 6) {
                    Circle().fill(Color.bakeryTeal).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Water in Levain")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(viewModel.roundingMode.formatGrams(levain.waterGrams))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1) {
                    Text("Total Levain")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(viewModel.roundingMode.formatGrams(levain.totalGrams))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                }
            }
        }
        .padding(16)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    private func masterFormulaCard(result: SolvedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("OVERALL MASTER FORMULA (TOTAL FLOUR = 100%)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("SFBI / Hamelman Basis")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }

            HStack {
                Text("Component")
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text("Total Weight")
                    .frame(width: 96, alignment: .trailing)
                Text("Baker's %")
                    .frame(width: 106, alignment: .trailing)
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)

            Divider()

            FormulaTableRow(
                name: "Total Flour (Net + Levain Flour)",
                detail: nil,
                grams: result.totalFlour.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                percent: "100%",
                isEmphasized: false
            )

            FormulaTableRow(
                name: "Total Water (Net + Levain Water)",
                detail: nil,
                grams: result.totalWater.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                percent: result.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                isEmphasized: false
            )

            if result.hasYeast {
                FormulaTableRow(
                    name: "Yeast (\(result.yeastType.shortName))",
                    detail: nil,
                    grams: result.yeastGrams.map { viewModel.roundingMode.formatGrams($0.value, isMicroIngredient: true) } ?? "—",
                    percent: result.yeastPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—",
                    isEmphasized: false
                )
            }

            if result.hasSalt {
                FormulaTableRow(
                    name: "Salt",
                    detail: nil,
                    grams: result.saltGrams.map { viewModel.roundingMode.formatGrams($0.value, isMicroIngredient: true) } ?? "—",
                    percent: result.saltPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—",
                    isEmphasized: false
                )
            }

            Divider()

            HStack {
                Text("Total Formula Mass")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(result.totalDoughWeight.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .frame(width: 96, alignment: .trailing)
                Text(result.totalMassPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 106, alignment: .trailing)
            }

            if result.hasLevain {
                Text("Note: Levain (\(WeightRoundingMode.formatPercent(result.levainPercent?.value ?? 0)) of flour, \(WeightRoundingMode.formatPercent(result.prefermentedFlourPercent ?? 0)) PFF) is already distributed into Total Flour and Total Water and is not double-counted in Total Formula Mass.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    private func yeastEquivalentsCard(grams: Double, currentType: YeastType) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("YEAST CONVERSION EQUIVALENTS (1 : 1.25 : 3)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            HStack(spacing: 10) {
                ForEach(YeastType.allCases) { type in
                    let converted = currentType.convert(grams, to: type)
                    let isActive = (type == currentType)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(type.shortName)
                            .font(.caption2.weight(isActive ? .bold : .medium))
                            .foregroundStyle(isActive ? Color.bakeryAmber : .secondary)
                        Text(viewModel.roundingMode.formatGrams(converted, isMicroIngredient: true))
                            .font(.subheadline.monospacedDigit().weight(isActive ? .bold : .medium))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
                    .background(
                        isActive ? Color.bakeryAmber.opacity(0.10) : Color.secondary.opacity(0.06),
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(isActive ? Color.bakeryAmber.opacity(0.4) : Color.clear, lineWidth: 1)
                    )
                }
            }
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }

    private func iconName(for severity: IssueSeverity) -> String {
        switch severity {
        case .error: return "exclamationmark.octagon.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .info: return "info.circle.fill"
        }
    }

    private func iconColor(for severity: IssueSeverity) -> Color {
        switch severity {
        case .error: return .red
        case .warning: return .orange
        case .info: return .bakeryTeal
        }
    }
}

// MARK: - Reusable Subviews

/// Clean numeric text field that shows a live calculated value when empty, and a clear button when user-entered.
private struct SolverNumberField: View {
    @Binding var text: String
    let unit: String
    let calculatedText: String?
    let isMicro: Bool
    var isZeroDefault: Bool = false

    private var isInvalidSyntax: Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        return RecipeViewModel.parseNumber(trimmed) == nil
    }

    var body: some View {
        HStack(spacing: 4) {
            ZStack(alignment: .trailing) {
                if text.isEmpty, let calc = calculatedText {
                    Text(calc)
                        .font(.body.monospacedDigit())
                        .foregroundStyle(isZeroDefault ? Color.secondary.opacity(0.55) : Color.bakeryTeal)
                        .lineLimit(1)
                        .allowsHitTesting(false)
                }

                TextField("", text: $text)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .font(.body)
            }

            if !text.isEmpty {
                Text(unit)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Clear field to calculate automatically")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(
                    isInvalidSyntax
                        ? Color.red
                        : (!text.isEmpty ? Color.bakeryAmber.opacity(0.6) : Color.subtleBorder.opacity(0.8)),
                    lineWidth: isInvalidSyntax ? 1.5 : 1
                )
        )
    }
}

private struct MetricTile: View {
    let title: String
    let value: String
    let subtitle: String
    let accent: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased())
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.monospacedDigit().weight(.bold))
                .foregroundStyle(accent == .secondary ? .primary : accent)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.subtleBorder.opacity(0.6), lineWidth: 1))
    }
}

private struct FormulaTableRow: View {
    let name: String
    let detail: String?
    let grams: String
    let percent: String
    let isEmphasized: Bool

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name)
                    .font(isEmphasized ? .body.weight(.medium) : .subheadline)
                if let detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(grams)
                .font((isEmphasized ? Font.body.weight(.semibold) : Font.subheadline).monospacedDigit())
                .frame(width: 96, alignment: .trailing)

            Text(percent)
                .font(.subheadline.monospacedDigit())
                .foregroundStyle(.secondary)
                .frame(width: 106, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }
}
