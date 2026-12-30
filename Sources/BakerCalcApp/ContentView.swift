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
                    BatchGeometryScalerCard(viewModel: viewModel, solved: result)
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
                        levainBreakdownCard(levain: levain, result: result)
                    }

                    if let scald = result.scaldBreakdown {
                        scaldBreakdownCard(scald: scald)
                    }

                    if result.hasFinishingItems {
                        finishingSummaryCard(items: result.finishingItems)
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
        .sheet(isPresented: $viewModel.isQuickTemplatePickerPresented) {
            QuickTemplatePickerSheet(viewModel: viewModel)
        }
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
                    Button {
                        viewModel.isQuickTemplatePickerPresented = true
                    } label: {
                        Label("New from Bread-Style Template…", systemImage: "square.grid.2x2")
                    }

                    Divider()

                    if !viewModel.savedRecipes.isEmpty {
                        Section("Saved Recipes") {
                            ForEach(viewModel.savedRecipes) { recipe in
                                Button {
                                    viewModel.applyPreset(recipe)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text(viewModel.activeRecipeID == recipe.id ? "✓ \(recipe.name)" : recipe.name)
                                        Text("\(recipe.input.breadStyle.shortName) · \(recipe.subtitle)")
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
                .help("Browse, add, modify, or delete built-in & custom flours (⇧⌘F)")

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
        let template = viewModel.activeTemplate
        return VStack(alignment: .leading, spacing: 10) {
            BreadStylePickerBar(viewModel: viewModel)

            Divider()

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RECIPE NAME")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. \(template.starterPresets.first?.name ?? template.displayName)", text: $viewModel.recipeName)
                        .textFieldStyle(.roundedBorder)
                        .font(.headline)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(template.unitLabelPlural.uppercased())
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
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
        let template = viewModel.activeTemplate
        let flourDisplayValue = (viewModel.inputBasis == .totalFormula)
            ? result.totalFlour?.value
            : result.netFlour?.value
        let waterDisplayValue = (viewModel.inputBasis == .totalFormula)
            ? result.totalWater?.value
            : result.netWater?.value

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("FORMULA VARIABLES · \(template.shortName.uppercased())")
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

            // 1. FLOUR (Always visible)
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

            // 2. WATER (Always visible)
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(viewModel.inputBasis == .totalFormula ? "Total Water" : "Net Water")
                        .font(.body.weight(.medium))
                    if result.hasLiquidBearingEnrichments, let eff = result.effectiveLiquidHydrationPercent {
                        Text("Eff. liquid: \(WeightRoundingMode.formatPercent(eff))")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(Color.bakeryTeal)
                    } else {
                        Text("True hydration %")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SolverNumberField(
                    text: $viewModel.waterGramsText,
                    unit: "g",
                    calculatedText: waterDisplayValue.map { viewModel.roundingMode.formatGrams($0) },
                    isMicro: false,
                    isZeroDefault: result.totalWater?.origin == .defaultZero
                )
                .frame(width: 112)

                SolverNumberField(
                    text: $viewModel.waterPercentText,
                    unit: "%",
                    calculatedText: result.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) },
                    isMicro: false,
                    isZeroDefault: result.trueHydrationPercent?.origin == .defaultZero
                )
                .frame(width: 102)
            }

            // 3. PREFERMENT (Progressive disclosure: Levain / Poolish / Biga / Pâte Fermentée / Rye Sauerteig)
            if viewModel.isSlotVisible(.preferment) {
                Divider()
                prefermentVariableSection(result: result, template: template)
            }

            // 4. COMMERCIAL YEAST (Progressive disclosure)
            if viewModel.isSlotVisible(.yeast) {
                Divider()
                yeastVariableSection(result: result)
            }

            // 5. SALT (Progressive disclosure; primary for all templates)
            if viewModel.isSlotVisible(.salt) {
                Divider()
                saltVariableSection(result: result, template: template)
            }

            // 6. OIL / FAT ENRICHMENT (Progressive disclosure)
            if viewModel.isSlotVisible(.fat) {
                Divider()
                enrichmentVariableSection(
                    slot: .fat,
                    title: viewModel.fatKind.shortName,
                    subtitle: viewModel.fatKind == .butter ? "16% water · adds to eff. hydr." : "Tenderizer & crust crispness",
                    gramsText: $viewModel.fatGramsText,
                    percentText: $viewModel.fatPercentText,
                    solvedGrams: result.fatGrams,
                    solvedPercent: result.fatPercent,
                    isMicro: false,
                    quickPercents: template.fatQuickPercents
                ) {
                    Picker("Fat Kind", selection: $viewModel.fatKind) {
                        ForEach(FatKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                }
            }

            // 7. SUGAR / SWEETENER / MALT (Progressive disclosure)
            if viewModel.isSlotVisible(.sweetener) {
                Divider()
                enrichmentVariableSection(
                    slot: .sweetener,
                    title: viewModel.sweetenerKind.shortName,
                    subtitle: viewModel.sweetenerKind == .diastaticMalt ? "Enzymatic browning (0.2–0.5%)" : "Browning, flavor & tenderness",
                    gramsText: $viewModel.sweetenerGramsText,
                    percentText: $viewModel.sweetenerPercentText,
                    solvedGrams: result.sweetenerGrams,
                    solvedPercent: result.sweetenerPercent,
                    isMicro: viewModel.sweetenerKind.isMicroIngredient,
                    quickPercents: template.sweetenerQuickPercents
                ) {
                    Picker("Sweetener Kind", selection: $viewModel.sweetenerKind) {
                        ForEach(SweetenerKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                }
            }

            // 8. EGGS (Progressive disclosure)
            if viewModel.isSlotVisible(.eggs) {
                Divider()
                let eggUnitNote: String = {
                    if let g = result.eggGrams?.value, g > 0.1 {
                        let count = g / viewModel.eggKind.approxGramsPerUnit
                        return String(format: "≈ %.1f %@ (%.0f%% water)", count, viewModel.eggKind == .wholeEgg ? "large eggs" : "yolks", viewModel.eggKind.waterContentFraction * 100)
                    }
                    return String(format: "%.0f%% water · contributes to eff. hydr.", viewModel.eggKind.waterContentFraction * 100)
                }()
                enrichmentVariableSection(
                    slot: .eggs,
                    title: viewModel.eggKind.shortName,
                    subtitle: eggUnitNote,
                    gramsText: $viewModel.eggGramsText,
                    percentText: $viewModel.eggPercentText,
                    solvedGrams: result.eggGrams,
                    solvedPercent: result.eggPercent,
                    isMicro: false,
                    quickPercents: [10, 25, 50]
                ) {
                    Picker("Egg Kind", selection: $viewModel.eggKind) {
                        ForEach(EggKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                }
            }

            // 9. DAIRY / MILK / YOGURT (Progressive disclosure)
            if viewModel.isSlotVisible(.dairy) {
                Divider()
                enrichmentVariableSection(
                    slot: .dairy,
                    title: viewModel.dairyKind.shortName,
                    subtitle: viewModel.dairyKind.waterContentFraction > 0
                        ? String(format: "%.0f%% water · counts toward eff. hydr.", viewModel.dairyKind.waterContentFraction * 100)
                        : "Dry milk solids (0% water)",
                    gramsText: $viewModel.dairyGramsText,
                    percentText: $viewModel.dairyPercentText,
                    solvedGrams: result.dairyGrams,
                    solvedPercent: result.dairyPercent,
                    isMicro: false,
                    quickPercents: viewModel.breadStyle == .flatbreads ? [15, 25, 35] : [15, 40, 60]
                ) {
                    Picker("Dairy Kind", selection: $viewModel.dairyKind) {
                        ForEach(DairyKind.allCases) { kind in
                            Text(kind.displayName).tag(kind)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                    .controlSize(.mini)
                }
            }

            // 10. TANGZHONG / SCALD / SOAKER (Progressive disclosure)
            if viewModel.isSlotVisible(.scaldOrSoaker) {
                Divider()
                scaldOrSoakerEditor(result: result)
            }

            // 11. DOUGH INCLUSIONS (Progressive disclosure)
            if viewModel.isSlotVisible(.inclusions) {
                Divider()
                inclusionsEditor(result: result)
            }

            // 12. FINISHING / BRINE / BATH / TOPPINGS (Progressive disclosure)
            if viewModel.isSlotVisible(.finishing) {
                Divider()
                finishingEditor()
            }

            // Progressive Disclosure `+ Add Ingredient` Chip Bar
            let addable = viewModel.availableAddableSlots
            if !addable.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 5) {
                    Text("ADD OPTIONAL INGREDIENT")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 5) {
                            ForEach(addable) { slot in
                                Button {
                                    viewModel.revealSlot(slot)
                                } label: {
                                    Label(addChipTitle(for: slot), systemImage: "plus")
                                        .font(.system(size: 10, weight: .medium))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 3)
                                        .background(Color.secondary.opacity(0.10), in: Capsule())
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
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

    // MARK: - Progressive-Disclosure Variable Rows

    @ViewBuilder
    private func carriedOverBadge(for slot: IngredientSlot) -> some View {
        if viewModel.isCarriedOverSlot(slot) {
            HStack(spacing: 3) {
                Text("Carried over")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.bakeryAmber)
                Button {
                    viewModel.clearSlot(slot)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 9.5))
                        .foregroundStyle(Color.bakeryAmber)
                }
                .buttonStyle(.plain)
                .help("Clear carried-over ingredient")
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(Color.bakeryAmber.opacity(0.14), in: Capsule())
        }
    }

    private func prefermentVariableSection(result: SolvedRecipe, template: BreadStyleTemplate) -> some View {
        let isActive = viewModel.prefermentType != .straightDough
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(isActive ? viewModel.prefermentType.shortName : "Preferment")
                            .font(.body.weight(.medium))
                        carriedOverBadge(for: .preferment)
                    }
                    Text(isActive ? "Distributed into net flour & water" : "Straight dough (disabled)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                if isActive {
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
            }

            // Preferment Type Picker + Hydration Sub-row
            HStack(spacing: 6) {
                Picker("Preferment", selection: Binding(
                    get: { viewModel.prefermentType },
                    set: { newType in
                        viewModel.prefermentType = newType
                        if newType == .straightDough {
                            viewModel.levainGramsText = ""
                            viewModel.levainPercentText = ""
                            viewModel.prefermentYeastPercentText = ""
                        } else {
                            viewModel.levainHydrationText = RecipeViewModel.formatEditableNumber(newType.defaultHydration, maxDecimals: 0)
                        }
                    }
                )) {
                    ForEach(PrefermentType.allCases) { pType in
                        Text(pType.displayName).tag(pType)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)

                if isActive {
                    Spacer(minLength: 4)
                    Text("Hydr:")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("100", text: $viewModel.levainHydrationText)
                        .textFieldStyle(.roundedBorder)
                        .multilineTextAlignment(.trailing)
                        .monospacedDigit()
                        .font(.caption)
                        .frame(width: 48)
                    Text("%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 8)

            if isActive {
                HStack(spacing: 5) {
                    ForEach(viewModel.prefermentType.hydrationQuickPills, id: \.self) { hydr in
                        let isSelected = abs((RecipeViewModel.parseNumber(viewModel.levainHydrationText) ?? -1) - Double(hydr)) < 0.1
                        Button("\(hydr)%") {
                            viewModel.levainHydrationText = "\(hydr)"
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.monospacedDigit().weight(isSelected ? .semibold : .regular))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(isSelected ? Color.bakeryAmber.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                        .foregroundStyle(isSelected ? Color.bakeryAmber : .secondary)
                    }

                    Spacer()

                    if viewModel.prefermentType.usesCommercialYeastInPreferment {
                        Text("Pref. Yeast:")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        TextField("0.05", text: $viewModel.prefermentYeastPercentText)
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.trailing)
                            .monospacedDigit()
                            .font(.caption2)
                            .frame(width: 46)
                        Text("%")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.leading, 8)
            }
        }
    }

    private func yeastVariableSection(result: SolvedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text("Yeast")
                            .font(.body.weight(.medium))
                        carriedOverBadge(for: .yeast)
                    }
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
    }

    private func saltVariableSection(result: SolvedRecipe, template: BreadStyleTemplate) -> some View {
        let quickSalt = template.defaultSaltQuickPercent
        let quickLabel = RecipeViewModel.formatEditableNumber(quickSalt, maxDecimals: 1)
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text("Salt")
                        .font(.body.weight(.medium))
                    if viewModel.saltGramsText.isEmpty && viewModel.saltPercentText.isEmpty {
                        Button("\(quickLabel)%") {
                            viewModel.saltPercentText = quickLabel
                        }
                        .buttonStyle(.plain)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(Color.secondary.opacity(0.12), in: Capsule())
                        .foregroundStyle(.secondary)
                        .help("Quick-fill \(template.shortName) standard \(quickLabel)% salt")
                    }
                }
                Text("Typ. \(RecipeViewModel.formatEditableNumber(template.advisoryProfile.saltRange.lowerBound, maxDecimals: 1))–\(RecipeViewModel.formatEditableNumber(template.advisoryProfile.saltRange.upperBound, maxDecimals: 1))%")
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
    }

    private func enrichmentVariableSection<KindPicker: View>(
        slot: IngredientSlot,
        title: String,
        subtitle: String,
        gramsText: Binding<String>,
        percentText: Binding<String>,
        solvedGrams: SolvedValue?,
        solvedPercent: SolvedValue?,
        isMicro: Bool,
        quickPercents: [Double],
        @ViewBuilder kindPicker: () -> KindPicker
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(title)
                            .font(.body.weight(.medium))
                        carriedOverBadge(for: slot)
                    }
                    Text(subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                SolverNumberField(
                    text: gramsText,
                    unit: "g",
                    calculatedText: solvedGrams.flatMap {
                        $0.origin == .defaultZero ? "0 g" : viewModel.roundingMode.formatGrams($0.value, isMicroIngredient: isMicro)
                    },
                    isMicro: isMicro,
                    isZeroDefault: solvedGrams?.origin == .defaultZero
                )
                .frame(width: 112)

                SolverNumberField(
                    text: percentText,
                    unit: "%",
                    calculatedText: solvedPercent.flatMap {
                        $0.origin == .defaultZero ? "0%" : WeightRoundingMode.formatPercent($0.value, isMicroIngredient: isMicro)
                    },
                    isMicro: isMicro,
                    isZeroDefault: solvedPercent?.origin == .defaultZero
                )
                .frame(width: 102)
            }

            HStack(spacing: 6) {
                kindPicker()
                Spacer()
                ForEach(quickPercents, id: \.self) { pct in
                    let isSel = abs((RecipeViewModel.parseNumber(percentText.wrappedValue) ?? -1) - pct) < 0.05
                    Button("\(RecipeViewModel.formatEditableNumber(pct, maxDecimals: 1))%") {
                        gramsText.wrappedValue = ""
                        percentText.wrappedValue = pct == 0 ? "" : RecipeViewModel.formatEditableNumber(pct, maxDecimals: 1)
                    }
                    .buttonStyle(.plain)
                    .font(.caption2.monospacedDigit().weight(isSel ? .semibold : .regular))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(isSel ? Color.bakeryAmber.opacity(0.2) : Color.secondary.opacity(0.1), in: Capsule())
                    .foregroundStyle(isSel ? Color.bakeryAmber : .secondary)
                }
            }
            .padding(.leading, 8)
        }
    }

    private func scaldOrSoakerEditor(result: SolvedRecipe) -> some View {
        let activeScald = viewModel.scaldOrSoaker ?? ScaldOrSoakerInput(kind: viewModel.activeTemplate.defaultScaldKind ?? .tangzhong)
        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Text("SCALD / TANGZHONG / SOAKER")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.bakeryTeal)
                carriedOverBadge(for: .scaldOrSoaker)
                Spacer()
                Button("Remove") {
                    viewModel.clearSlot(.scaldOrSoaker)
                }
                .buttonStyle(.link)
                .font(.caption2)
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Picker("Kind", selection: Binding(
                    get: { activeScald.kind },
                    set: { newKind in
                        viewModel.scaldOrSoaker = ScaldOrSoakerInput(kind: newKind)
                    }
                )) {
                    ForEach(ScaldOrSoakerKind.allCases) { k in
                        Text(k.displayName).tag(k)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)

                Spacer()

                Text("Dry %:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                TextField("6", text: Binding(
                    get: { RecipeViewModel.formatEditableNumber(activeScald.dryPercentOfTotalFlour, maxDecimals: 1) },
                    set: { txt in
                        var copy = activeScald
                        copy.dryPercentOfTotalFlour = max(0, RecipeViewModel.parseNumber(txt) ?? 0)
                        viewModel.scaldOrSoaker = copy
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .font(.caption)
                .frame(width: 46)

                Text("Water %:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                TextField("500", text: Binding(
                    get: { RecipeViewModel.formatEditableNumber(activeScald.liquidRatioPercent, maxDecimals: 0) },
                    set: { txt in
                        var copy = activeScald
                        copy.liquidRatioPercent = max(0, RecipeViewModel.parseNumber(txt) ?? 0)
                        viewModel.scaldOrSoaker = copy
                    }
                ))
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .font(.caption)
                .frame(width: 52)
            }

            if let bd = result.scaldBreakdown {
                Text("\(bd.label): \(viewModel.roundingMode.formatGrams(bd.dryGrams)) dry + \(viewModel.roundingMode.formatGrams(bd.liquidGrams)) water = \(viewModel.roundingMode.formatGrams(bd.totalGrams)) (\(bd.isSubtractedFromNetMix ? "subtracted from net mix" : "added alongside base dough"))")
                    .font(.caption2)
                    .foregroundStyle(Color.bakeryTeal)
            }
        }
    }

    private func inclusionsEditor(result: SolvedRecipe) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("DOUGH INCLUSIONS (MIX-INS)")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.bakeryTeal)
                Spacer()
                Button {
                    viewModel.inclusions.append(DoughInclusionItem(name: "", percent: 15))
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            ForEach(viewModel.inclusions) { item in
                let itemID = item.id
                let solvedItem = result.solvedInclusions.first(where: { $0.id == itemID })
                HStack(spacing: 6) {
                    TextField("e.g. Toasted seeds, olives, walnuts…", text: Binding(
                        get: { viewModel.inclusions.first(where: { $0.id == itemID })?.name ?? "" },
                        set: { newValue in
                            if let i = viewModel.inclusions.firstIndex(where: { $0.id == itemID }) {
                                viewModel.inclusions[i].name = newValue
                            }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)

                    TextField("%", text: Binding(
                        get: {
                            viewModel.inclusions.first(where: { $0.id == itemID })?.percent
                                .map { RecipeViewModel.formatEditableNumber($0, maxDecimals: 1) } ?? ""
                        },
                        set: { txt in
                            if let i = viewModel.inclusions.firstIndex(where: { $0.id == itemID }) {
                                viewModel.inclusions[i].percent = RecipeViewModel.parseNumber(txt)
                                viewModel.inclusions[i].grams = nil
                            }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .multilineTextAlignment(.trailing)
                    .monospacedDigit()
                    .font(.caption)
                    .frame(width: 50)
                    Text("%")
                        .font(.caption2)
                        .foregroundStyle(.secondary)

                    if let sg = solvedItem?.grams {
                        Text(viewModel.roundingMode.formatGrams(sg))
                            .font(.caption2.monospacedDigit().weight(.semibold))
                            .foregroundStyle(Color.bakeryTeal)
                            .frame(width: 52, alignment: .trailing)
                    }

                    Button {
                        viewModel.inclusions.removeAll { $0.id == itemID }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func finishingEditor() -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("FINISHING / BRINE / BATH / TOPPINGS")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.bakeryAmber)
                Spacer()
                Button {
                    viewModel.finishingItems.append(FinishingSpecItem(name: "", amountDescription: ""))
                } label: {
                    Label("Add", systemImage: "plus")
                        .font(.caption2)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            ForEach(viewModel.finishingItems) { item in
                let itemID = item.id
                HStack(spacing: 6) {
                    TextField("Item (e.g. Salamoia, Boil Bath)", text: Binding(
                        get: { viewModel.finishingItems.first(where: { $0.id == itemID })?.name ?? "" },
                        set: { newValue in
                            if let i = viewModel.finishingItems.firstIndex(where: { $0.id == itemID }) {
                                viewModel.finishingItems[i].name = newValue
                            }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .frame(width: 132)

                    TextField("Amount / spec…", text: Binding(
                        get: { viewModel.finishingItems.first(where: { $0.id == itemID })?.amountDescription ?? "" },
                        set: { newValue in
                            if let i = viewModel.finishingItems.firstIndex(where: { $0.id == itemID }) {
                                viewModel.finishingItems[i].amountDescription = newValue
                            }
                        }
                    ))
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)

                    Button {
                        viewModel.finishingItems.removeAll { $0.id == itemID }
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func addChipTitle(for slot: IngredientSlot) -> String {
        switch slot {
        case .preferment: return "Preferment"
        case .yeast: return "Yeast"
        case .salt: return "Salt"
        case .fat: return viewModel.fatKind.shortName
        case .sweetener: return viewModel.sweetenerKind.shortName
        case .eggs: return viewModel.eggKind.shortName
        case .dairy: return viewModel.dairyKind.shortName
        case .scaldOrSoaker: return "Tangzhong / Scald"
        case .inclusions: return "Inclusions"
        case .finishing: return "Brine / Toppings"
        }
    }

    private var notesCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("BAKER'S NOTES (INCLUDED WHEN PRINTING)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    viewModel.insertActiveStylePhaseSkeleton()
                } label: {
                    Label("Insert \(viewModel.activeTemplate.shortName) Phases", systemImage: "list.number")
                        .font(.caption2.weight(.medium))
                }
                .buttonStyle(.link)
                .foregroundStyle(Color.bakeryTeal)
                .help("Insert numbered canonical \(viewModel.activeTemplate.displayName) phases into Baker's Notes")
            }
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
        let template = viewModel.activeTemplate
        let unitSubtitle: String = {
            guard let total = result.totalDoughWeight?.value else {
                return result.totalMassPercent.map { "Mass factor \(WeightRoundingMode.formatPercent($0))" } ?? "All ingredients"
            }
            if let count = viewModel.loafCount, count > 1 {
                return "\(count) × \(viewModel.roundingMode.formatGrams(total / Double(count)))"
            }
            if let geom = viewModel.geometrySpec,
               let geomSummary = BatchGeometryCalculator.summaryLabel(for: geom, unitSingular: template.unitLabelSingular, unitPlural: template.unitLabelPlural, roundingMode: viewModel.roundingMode) {
                return geomSummary
            }
            return result.totalMassPercent.map { "Mass factor \(WeightRoundingMode.formatPercent($0))" } ?? "Base dough"
        }()

        let hydrationTileTitle = result.hasLiquidBearingEnrichments ? "Eff. Hydration" : "True Hydration"
        let hydrationTileValue: String = {
            if result.hasLiquidBearingEnrichments, let eff = result.effectiveLiquidHydrationPercent {
                return WeightRoundingMode.formatPercent(eff)
            }
            return result.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—"
        }()
        let hydrationTileSubtitle: String = {
            if result.hasLiquidBearingEnrichments, let pureW = result.trueHydrationPercent?.value {
                return "Pure water \(WeightRoundingMode.formatPercent(pureW)) + dairy/eggs"
            }
            return "Total water ÷ total flour"
        }()

        let thirdTileTitle = result.hasLevain || result.hasScaldOrSoaker ? "Mix Hydration" : "Enrichments"
        let thirdTileValue: String = {
            if result.hasLevain || result.hasScaldOrSoaker {
                return result.mixHydrationPercent.map { WeightRoundingMode.formatPercent($0) } ?? "—"
            }
            return result.hasEnrichments ? WeightRoundingMode.formatPercent(result.totalEnrichmentPercent) : "Lean (0%)"
        }()
        let thirdTileSubtitle: String = {
            if result.hasLevain || result.hasScaldOrSoaker {
                guard let trueH = result.trueHydrationPercent?.value, let mixH = result.mixHydrationPercent else { return "Net bowl ratio" }
                let diff = mixH - trueH
                if abs(diff) < 0.05 { return "Matches true hydr." }
                return "\(diff > 0 ? "+" : "")\(String(format: "%.1f", diff))% vs true"
            }
            return result.hasEnrichments ? "Fat + sugar + eggs + dairy" : "Flour, water, salt, leaven"
        }()

        let fourthTileTitle = result.hasLevain ? "Pre-Fermented" : (result.hasInclusions ? "Total Batch" : "Style Template")
        let fourthTileValue: String = {
            if result.hasLevain {
                return result.prefermentedFlourPercent.map { WeightRoundingMode.formatPercent($0) } ?? "0%"
            }
            if result.hasInclusions, let batch = result.totalBatchWeightWithInclusions {
                return viewModel.roundingMode.formatGrams(batch)
            }
            return template.shortName
        }()
        let fourthTileSubtitle: String = {
            if result.hasLevain {
                return "PFF (\(WeightRoundingMode.formatPercent(result.levainPercent?.value ?? 0)) \(result.prefermentType.shortName.lowercased()))"
            }
            if result.hasInclusions {
                return "Incl. +\(viewModel.roundingMode.formatGrams(result.totalInclusionsGrams)) mix-ins"
            }
            return result.hasYeast ? "Straight dough" : template.defaultGeometryMode.displayName
        }()

        return LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ], spacing: 10) {
            MetricTile(
                title: result.hasInclusions ? "Base Dough" : "Total Dough",
                value: result.totalDoughWeight.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                subtitle: unitSubtitle,
                accent: .bakeryAmber
            )
            MetricTile(
                title: hydrationTileTitle,
                value: hydrationTileValue,
                subtitle: hydrationTileSubtitle,
                accent: .bakeryTeal
            )
            MetricTile(
                title: thirdTileTitle,
                value: thirdTileValue,
                subtitle: thirdTileSubtitle,
                accent: .secondary
            )
            MetricTile(
                title: fourthTileTitle,
                value: fourthTileValue,
                subtitle: fourthTileSubtitle,
                accent: .bakeryWheat
            )
        }
    }

    private func finalMixCard(result: SolvedRecipe) -> some View {
        let hasNetDeductions = result.hasLevain || (result.scaldBreakdown?.isSubtractedFromNetMix == true)
        let template = viewModel.activeTemplate

        return VStack(alignment: .leading, spacing: 12) {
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
                if hasNetDeductions {
                    Label(
                        result.hasLevain && result.scaldBreakdown?.isSubtractedFromNetMix == true
                            ? "\(result.prefermentType.shortName) & \(result.scaldBreakdown?.label ?? "Scald") split"
                            : (result.hasLevain ? "\(result.prefermentType.shortName) distributed" : "\(result.scaldBreakdown?.label ?? "Scald") distributed"),
                        systemImage: "arrow.triangle.branch"
                    )
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.bakeryTeal.opacity(0.12), in: Capsule())
                    .foregroundStyle(Color.bakeryTeal)
                }
            }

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

            if let nf = result.netFlour?.value {
                let flourSub: String? = hasNetDeductions ? "\(viewModel.roundingMode.formatGrams(tf)) total − \(viewModel.roundingMode.formatGrams(tf - nf)) pre-mixed flour" : nil
                FormulaTableRow(
                    name: hasNetDeductions ? "Net Flour (Final Mix)" : "Flour",
                    detail: flourSub,
                    grams: viewModel.roundingMode.formatGrams(nf),
                    percent: tf > 0 ? WeightRoundingMode.formatPercent((nf / tf) * 100) : "—",
                    isEmphasized: true
                )
            }

            if let nw = result.netWater?.value, let tw = result.totalWater?.value, (tw > 0.0001 || !result.hasLiquidBearingEnrichments) {
                let waterSub: String? = hasNetDeductions ? "\(viewModel.roundingMode.formatGrams(tw)) total − \(viewModel.roundingMode.formatGrams(tw - nw)) pre-mixed water" : nil
                FormulaTableRow(
                    name: hasNetDeductions ? "Net Water (Final Mix)" : "Water",
                    detail: waterSub,
                    grams: viewModel.roundingMode.formatGrams(nw),
                    percent: tf > 0 ? WeightRoundingMode.formatPercent((nw / tf) * 100) : "—",
                    isEmphasized: true
                )
            }

            if let lb = result.levainBreakdown {
                FormulaTableRow(
                    name: "Ripe \(result.prefermentType.shortName) (\(WeightRoundingMode.formatPercent(lb.hydrationPercent)) hydr.)",
                    detail: "Contains \(viewModel.roundingMode.formatGrams(lb.flourGrams)) flour + \(viewModel.roundingMode.formatGrams(lb.waterGrams)) water",
                    grams: viewModel.roundingMode.formatGrams(lb.totalGrams),
                    percent: WeightRoundingMode.formatPercent(lb.levainPercent),
                    isEmphasized: true
                )
            }

            if let scald = result.scaldBreakdown, scald.isSubtractedFromNetMix {
                FormulaTableRow(
                    name: "Cooled \(scald.label) (\(scald.kind.shortName))",
                    detail: "Contains \(viewModel.roundingMode.formatGrams(scald.dryGrams)) flour + \(viewModel.roundingMode.formatGrams(scald.liquidGrams)) water",
                    grams: viewModel.roundingMode.formatGrams(scald.totalGrams),
                    percent: WeightRoundingMode.formatPercent(scald.dryPercentOfTotalFlour + scald.liquidPercentOfTotalFlour),
                    isEmphasized: true
                )
            }

            if let d = result.dairyGrams?.value, d > 0.0001 {
                FormulaTableRow(
                    name: result.dairyKind.displayName,
                    detail: result.dairyKind.waterContentFraction > 0 ? "Contributes \(viewModel.roundingMode.formatGrams(d * result.dairyKind.waterContentFraction)) liquid water" : nil,
                    grams: viewModel.roundingMode.formatGrams(d),
                    percent: result.dairyPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                    isEmphasized: true
                )
            }

            if let e = result.eggGrams?.value, e > 0.0001 {
                let approxUnits = e / result.eggKind.approxGramsPerUnit
                FormulaTableRow(
                    name: result.eggKind.displayName,
                    detail: String(format: "≈ %.1f %@ · contributes %@", approxUnits, result.eggKind == .wholeEgg ? "large eggs" : "yolks", viewModel.roundingMode.formatGrams(e * result.eggKind.waterContentFraction)),
                    grams: viewModel.roundingMode.formatGrams(e),
                    percent: result.eggPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                    isEmphasized: true
                )
            }

            if let f = result.fatGrams?.value, f > 0.0001 {
                let fatCue: String? = (result.breadStyle == .enrichedAndBrioche && result.fatKind == .butter)
                    ? "Incorporate cool pliable butter after gluten window forms"
                    : (result.breadStyle == .focaccia ? "Fold / bassinage into dough after hydration" : nil)
                FormulaTableRow(
                    name: result.fatKind.displayName,
                    detail: fatCue,
                    grams: viewModel.roundingMode.formatGrams(f),
                    percent: result.fatPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                    isEmphasized: false
                )
            }

            if let sw = result.sweetenerGrams?.value, sw > 0.0001 {
                FormulaTableRow(
                    name: result.sweetenerKind.displayName,
                    detail: nil,
                    grams: viewModel.roundingMode.formatGrams(sw, isMicroIngredient: result.sweetenerKind.isMicroIngredient),
                    percent: result.sweetenerPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: result.sweetenerKind.isMicroIngredient) } ?? "—",
                    isEmphasized: false
                )
            }

            if let y = result.yeastGrams?.value, y > 0.0001 {
                let netYeastNote: String? = result.prefermentYeastGrams.map { py in
                    let finalMixY = max(0, y - py)
                    return "\(viewModel.roundingMode.formatGrams(py, isMicroIngredient: true)) in \(result.prefermentType.shortName.lowercased()) + \(viewModel.roundingMode.formatGrams(finalMixY, isMicroIngredient: true)) in final mix"
                }
                FormulaTableRow(
                    name: "Yeast (\(result.yeastType.shortName))",
                    detail: netYeastNote,
                    grams: viewModel.roundingMode.formatGrams(y, isMicroIngredient: true),
                    percent: result.yeastPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: true) } ?? "—",
                    isEmphasized: false
                )
            }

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

            // Base Dough Row
            if let total = result.totalDoughWeight?.value {
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(result.hasInclusions || (result.scaldBreakdown?.isSubtractedFromNetMix == false) ? "Base Dough Weight" : "Total Dough Weight")
                            .font(.body.weight(.bold))
                        if let count = viewModel.loafCount, count > 1 {
                            Text("Yields \(count) \(template.unitLabel(for: count)) at \(viewModel.roundingMode.formatGrams(total / Double(count))) each")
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

            // Optional Folded-In Inclusions & Non-Flour Seed Soakers
            if result.hasInclusions || (result.scaldBreakdown?.isSubtractedFromNetMix == false) {
                Divider()
                if let soaker = result.scaldBreakdown, !soaker.isSubtractedFromNetMix {
                    FormulaTableRow(
                        name: "\(soaker.label) (Soaked)",
                        detail: "\(viewModel.roundingMode.formatGrams(soaker.dryGrams)) dry + \(viewModel.roundingMode.formatGrams(soaker.liquidGrams)) soaking water",
                        grams: viewModel.roundingMode.formatGrams(soaker.totalGrams),
                        percent: WeightRoundingMode.formatPercent(soaker.dryPercentOfTotalFlour),
                        isEmphasized: false
                    )
                }
                ForEach(result.solvedInclusions) { incl in
                    FormulaTableRow(
                        name: "Inclusion: \(incl.name)",
                        detail: nil,
                        grams: viewModel.roundingMode.formatGrams(incl.grams),
                        percent: WeightRoundingMode.formatPercent(incl.percent),
                        isEmphasized: false
                    )
                }
                if let grandTotal = result.totalBatchWeightWithInclusions {
                    HStack {
                        Text("Total Batch (Incl. Mix-Ins)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(Color.bakeryTeal)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(viewModel.roundingMode.formatGrams(grandTotal))
                            .font(.subheadline.monospacedDigit().weight(.bold))
                            .foregroundStyle(Color.bakeryTeal)
                            .frame(width: 96, alignment: .trailing)
                        Text("—")
                            .font(.subheadline)
                            .foregroundStyle(.tertiary)
                            .frame(width: 106, alignment: .trailing)
                    }
                }
            }
        }
        .padding(16)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bakeryAmber.opacity(0.35), lineWidth: 1.2))
    }

    private func levainBreakdownCard(levain: LevainBreakdown, result: SolvedRecipe) -> some View {
        let flourRatio = levain.totalGrams > 0 ? levain.flourGrams / levain.totalGrams : 0.5
        let prefName = result.prefermentType.displayName.uppercased()

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(prefName) BREAKDOWN")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(WeightRoundingMode.formatPercent(levain.hydrationPercent)) Hydration · \(WeightRoundingMode.formatPercent(levain.prefermentedFlourPercent)) PFF")
                    .font(.caption.monospacedDigit().weight(.medium))
                    .foregroundStyle(Color.bakeryTeal)
            }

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
                        Text("Flour in \(result.prefermentType.shortName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(viewModel.roundingMode.formatGrams(levain.flourGrams))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                }

                HStack(spacing: 6) {
                    Circle().fill(Color.bakeryTeal).frame(width: 8, height: 8)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Water in \(result.prefermentType.shortName)")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(viewModel.roundingMode.formatGrams(levain.waterGrams))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                }

                if let py = result.prefermentYeastGrams {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Pref. Yeast")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(viewModel.roundingMode.formatGrams(py, isMicroIngredient: true))
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                    }
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 1) {
                    Text("Total \(result.prefermentType.shortName)")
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

    private func scaldBreakdownCard(scald: ScaldOrSoakerBreakdown) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(scald.label.uppercased()) (\(scald.kind.displayName.uppercased()))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.bakeryTeal)
                Spacer()
                Text(scald.isSubtractedFromNetMix ? "Part of 100% Total Flour" : "External Grain Soaker")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(scald.isSubtractedFromNetMix ? "Flour" : "Dry Grains / Seeds")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text("\(viewModel.roundingMode.formatGrams(scald.dryGrams)) (\(WeightRoundingMode.formatPercent(scald.dryPercentOfTotalFlour)))")
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("Hot / Boiling Liquid")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(viewModel.roundingMode.formatGrams(scald.liquidGrams))
                        .font(.subheadline.monospacedDigit().weight(.semibold))
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 1) {
                    Text("Total \(scald.kind.shortName)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(viewModel.roundingMode.formatGrams(scald.totalGrams))
                        .font(.subheadline.monospacedDigit().weight(.bold))
                }
            }
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bakeryTeal.opacity(0.32), lineWidth: 1))
    }

    private func finishingSummaryCard(items: [FinishingSpecItem]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text("BENCH FINISHING / BRINE / BATH / TOPPINGS")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.bakeryAmber)

            ForEach(items) { item in
                if !item.name.isEmpty || !item.amountDescription.isEmpty {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.name.isEmpty ? "Finishing" : item.name)
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        Text(item.amountDescription)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
        }
        .padding(14)
        .background(Color.cardSurface, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color.bakeryAmber.opacity(0.28), lineWidth: 1))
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
                name: result.hasLevain ? "Total Flour (Net + \(result.prefermentType.shortName) Flour)" : "Total Flour",
                detail: nil,
                grams: result.totalFlour.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                percent: "100%",
                isEmphasized: false
            )

            FormulaTableRow(
                name: result.hasLevain ? "Total Water (Net + \(result.prefermentType.shortName) Water)" : "Total Water",
                detail: result.hasLiquidBearingEnrichments ? result.effectiveLiquidHydrationPercent.map { "Effective Liquid Hydration: \(WeightRoundingMode.formatPercent($0))" } : nil,
                grams: result.totalWater.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                percent: result.trueHydrationPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                isEmphasized: false
            )

            if result.hasDairy {
                FormulaTableRow(
                    name: result.dairyKind.displayName,
                    detail: nil,
                    grams: result.dairyGrams.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                    percent: result.dairyPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                    isEmphasized: false
                )
            }

            if result.hasEggs {
                FormulaTableRow(
                    name: result.eggKind.displayName,
                    detail: nil,
                    grams: result.eggGrams.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                    percent: result.eggPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                    isEmphasized: false
                )
            }

            if result.hasFat {
                FormulaTableRow(
                    name: result.fatKind.displayName,
                    detail: nil,
                    grams: result.fatGrams.map { viewModel.roundingMode.formatGrams($0.value) } ?? "—",
                    percent: result.fatPercent.map { WeightRoundingMode.formatPercent($0.value) } ?? "—",
                    isEmphasized: false
                )
            }

            if result.hasSweetener {
                FormulaTableRow(
                    name: result.sweetenerKind.displayName,
                    detail: nil,
                    grams: result.sweetenerGrams.map { viewModel.roundingMode.formatGrams($0.value, isMicroIngredient: result.sweetenerKind.isMicroIngredient) } ?? "—",
                    percent: result.sweetenerPercent.map { WeightRoundingMode.formatPercent($0.value, isMicroIngredient: result.sweetenerKind.isMicroIngredient) } ?? "—",
                    isEmphasized: false
                )
            }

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
                Text("Total Base Dough Mass")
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
                Text("Note: \(result.prefermentType.displayName) (\(WeightRoundingMode.formatPercent(result.levainPercent?.value ?? 0)) of flour, \(WeightRoundingMode.formatPercent(result.prefermentedFlourPercent ?? 0)) PFF) is already distributed into Total Flour and Total Water and is not double-counted.")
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
