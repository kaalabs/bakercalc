import AppKit
import SwiftUI
import BakerCalcCore

private extension Color {
    static let flourAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let flourWheat = Color(red: 0.85, green: 0.62, blue: 0.25)
    static let flourTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let flourSurface = Color(nsColor: .controlBackgroundColor)
    static let flourBorder = Color(nsColor: .separatorColor)
}

/// Full Flour Brand Properties Database manager: browse, search, filter, inspect technical specs,
/// select into the active recipe, and add, modify, duplicate, or delete any flour.
struct FlourDatabaseSheet: View {
    @Bindable var viewModel: RecipeViewModel
    @Bindable var auditViewModel: RecipeAuditViewModel
    @Environment(\.dismiss) private var dismiss

    private var ui: FlourUIState { viewModel.flourUI }

    private var availableCountries: [String] {
        let countries = Array(Set(viewModel.flourDatabase.map(\.country).filter { !$0.isEmpty })).sorted()
        return ["All Countries"] + countries
    }

    private var availableBrands: [String] {
        let pool = viewModel.flourDatabase.filter { flour in
            ui.selectedCountry == "All Countries" || flour.country == ui.selectedCountry
        }
        let brands = Array(Set(pool.map(\.brand).filter { !$0.isEmpty }))
            .sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        return ["All Brands / Mills"] + brands
    }

    private static func normalizeForSearch(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "œ", with: "oe")
    }

    private var filteredFlours: [FlourProfile] {
        let query = Self.normalizeForSearch(ui.searchText.trimmingCharacters(in: .whitespacesAndNewlines))

        let filtered = viewModel.flourDatabase.filter { flour in
            if ui.selectedBrand != "All Brands / Mills" && flour.brand != ui.selectedBrand {
                return false
            }
            if ui.selectedCountry != "All Countries" && flour.country != ui.selectedCountry {
                return false
            }
            if let grain = ui.selectedGrain, flour.grainType != grain {
                return false
            }
            if !query.isEmpty {
                let haystack = Self.normalizeForSearch([
                    flour.brand,
                    flour.name,
                    flour.country,
                    flour.classification,
                    flour.grainType.rawValue,
                    flour.millingMethod.rawValue,
                    flour.recommendedUses,
                    flour.notes
                ].joined(separator: " "))
                return haystack.contains(query)
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            switch ui.sortOption {
            case .brand:
                if lhs.brand.localizedCaseInsensitiveCompare(rhs.brand) != .orderedSame {
                    return lhs.brand.localizedCaseInsensitiveCompare(rhs.brand) == .orderedAscending
                }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            case .proteinDesc:
                let lp = lhs.proteinPercent ?? -1
                let rp = rhs.proteinPercent ?? -1
                if lp != rp { return lp > rp }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            case .strengthDesc:
                let lw = lhs.wValue ?? -1
                let rw = rhs.wValue ?? -1
                if lw != rw { return lw > rw }
                let lp = lhs.proteinPercent ?? -1
                let rp = rhs.proteinPercent ?? -1
                return lp > rp
            case .ashAsc:
                let la = lhs.ashPercent ?? 99
                let ra = rhs.ashPercent ?? 99
                if la != ra { return la < ra }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            case .country:
                if lhs.country.localizedCaseInsensitiveCompare(rhs.country) != .orderedSame {
                    return lhs.country.localizedCaseInsensitiveCompare(rhs.country) == .orderedAscending
                }
                return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
            }
        }
    }

    private var selectedFlour: FlourProfile? {
        if let id = viewModel.selectedFlourIDInBrowser,
           let match = viewModel.flourDatabase.first(where: { $0.id == id }) {
            return match
        }
        return filteredFlours.first
    }

    var body: some View {
        @Bindable var bindableUI = viewModel.flourUI

        VStack(spacing: 0) {
            headerBar
            Divider()
            filterBar(ui: bindableUI)
            Divider()

            HSplitView {
                flourListPane
                    .frame(minWidth: 310, idealWidth: 345, maxWidth: 420)

                flourDetailPane
                    .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
            }

            Divider()
            footerBar
        }
        .frame(width: 960, height: 660)
        .onAppear {
            if viewModel.selectedFlourIDInBrowser == nil {
                viewModel.selectedFlourIDInBrowser = viewModel.bakingContext.flourBlend.first?.flourID ?? filteredFlours.first?.id
            }
        }
        .onChange(of: ui.selectedCountry) { _, _ in
            if ui.selectedBrand != "All Brands / Mills" && !availableBrands.contains(ui.selectedBrand) {
                ui.selectedBrand = "All Brands / Mills"
            }
        }
        .onChange(of: viewModel.flourDatabase.count) { _, _ in
            if ui.selectedBrand != "All Brands / Mills" && !availableBrands.contains(ui.selectedBrand) {
                ui.selectedBrand = "All Brands / Mills"
            }
            if ui.selectedCountry != "All Countries" && !availableCountries.contains(ui.selectedCountry) {
                ui.selectedCountry = "All Countries"
            }
        }
        .sheet(item: $bindableUI.editorDraft) { draft in
            FlourEditorSheet(
                draft: draft,
                ui: viewModel.flourUI,
                auditViewModel: auditViewModel
            ) { savedFlour in
                if viewModel.saveFlour(savedFlour) {
                    viewModel.selectedFlourIDInBrowser = savedFlour.id
                    ui.showToast(draft.isEditing ? "Updated \(savedFlour.displayName)" : "Added \(savedFlour.displayName)")
                }
            }
        }
        .sheet(isPresented: $bindableUI.isWebSearchSheetPresented) {
            AIFlourWebSearchSheet(viewModel: viewModel, auditViewModel: auditViewModel)
        }
        .confirmationDialog(
            "Delete Flour from Database?",
            isPresented: Binding(
                get: { ui.flourPendingDelete != nil },
                set: { if !$0 { ui.flourPendingDelete = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let target = ui.flourPendingDelete {
                Button("Delete \"\(target.displayName)\"", role: .destructive) {
                    let name = target.displayName
                    if viewModel.deleteFlour(id: target.id) {
                        ui.showToast("Deleted \(name)")
                    }
                    ui.flourPendingDelete = nil
                }
            }
            Button("Cancel", role: .cancel) {
                ui.flourPendingDelete = nil
            }
        } message: {
            if let target = ui.flourPendingDelete {
                Text("This removes \"\(target.displayName)\" from your flour database. Any existing saved recipe that already uses it keeps its saved technical snapshot.")
            }
        }
        .confirmationDialog(
            "Reset Built-in Flours?",
            isPresented: $bindableUI.showResetConfirm,
            titleVisibility: .visible
        ) {
            Button("Restore Missing Flours Only") {
                if viewModel.restoreBuiltInFlours(overwriteModified: false) {
                    ui.showToast("Restored missing built-in flours")
                }
            }
            Button("Reset All Built-in Flours to Defaults", role: .destructive) {
                if viewModel.restoreBuiltInFlours(overwriteModified: true) {
                    ui.showToast("Reset built-in flour catalog (custom flours preserved)")
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Restore any deleted built-in catalog flours or reset modified built-in specs back to defaults. Your custom-added flours are always kept.")
        }
        .confirmationDialog(
            "Remove Duplicate Flours?",
            isPresented: $bindableUI.showDuplicatesCleanupConfirm,
            titleVisibility: .visible
        ) {
            Button("Remove \(ui.pendingDuplicatesCleanup.count) Duplicate\(ui.pendingDuplicatesCleanup.count == 1 ? "" : "s")", role: .destructive) {
                let removed = viewModel.removeDuplicateFlours(ui.pendingDuplicatesCleanup)
                ui.pendingDuplicatesCleanup = []
                if removed > 0 {
                    ui.showToast("Removed \(removed) duplicate flour\(removed == 1 ? "" : "s")")
                }
            }
            Button("Cancel", role: .cancel) {
                ui.pendingDuplicatesCleanup = []
            }
        } message: {
            let preview = ui.pendingDuplicatesCleanup.prefix(6).map { pair in
                "• Remove \"\(pair.duplicate.name)\" (keeping \"\(pair.keep.name)\")"
            }.joined(separator: "\n")
            let extra = ui.pendingDuplicatesCleanup.count > 6
                ? "\n…and \(ui.pendingDuplicatesCleanup.count - 6) more."
                : ""
            Text("Found \(ui.pendingDuplicatesCleanup.count) duplicate flour\(ui.pendingDuplicatesCleanup.count == 1 ? "" : "s") in your database:\n\n\(preview)\(extra)")
        }
    }

    // MARK: - Header & Filters

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "leaf.circle.fill")
                .font(.system(size: 26))
                .foregroundStyle(Color.flourAmber)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text("Flour Brand Properties Database")
                        .font(.headline)
                    Text("\(viewModel.flourDatabase.count) flours")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.flourAmber.opacity(0.14), in: Capsule())
                        .foregroundStyle(Color.flourAmber)
                }
                Text("Curated quality mills & custom flours — properties feed directly into BakerCalc formulas and AI analyses.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Menu {
                Button {
                    let duplicates = viewModel.scanForDuplicateFlours()
                    if duplicates.isEmpty {
                        ui.showToast("No duplicate flours found in your database")
                    } else {
                        ui.pendingDuplicatesCleanup = duplicates
                        ui.showDuplicatesCleanupConfirm = true
                    }
                } label: {
                    Label("Find & Clean Up Duplicates…", systemImage: "wand.and.stars")
                }

                Divider()

                Button {
                    if viewModel.restoreBuiltInFlours(overwriteModified: false) {
                        ui.showToast("Restored any missing built-in flours")
                    }
                } label: {
                    Label("Restore Missing Built-in Flours", systemImage: "arrow.clockwise")
                }

                Button {
                    ui.showResetConfirm = true
                } label: {
                    Label("Reset Built-in Catalog…", systemImage: "arrow.counterclockwise")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Database maintenance options")

            Button {
                ui.webSearchError = nil
                ui.isWebSearchSheetPresented = true
            } label: {
                Label("AI Web Search", systemImage: "sparkle.magnifyingglass")
            }
            .buttonStyle(.bordered)
            .tint(.flourTeal)
            .controlSize(.regular)
            .help("Search the web with Gemini AI to find and import new flours & technical specs (⌥⌘F)")

            Button {
                ui.resetEditorAutoFillState()
                ui.editorDraft = FlourEditorDraft(creatingNew: true)
            } label: {
                Label("Add Flour", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .tint(.flourAmber)
            .controlSize(.regular)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func filterBar(ui: FlourUIState) -> some View {
        @Bindable var bindableUI = ui

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Search brand, flour, T65, Tipo 00, W-value, uses…", text: $bindableUI.searchText)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !ui.searchText.isEmpty {
                        Button {
                            ui.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                                .font(.caption)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.flourBorder.opacity(0.7), lineWidth: 1))

                Picker("Brand / Mill", selection: $bindableUI.selectedBrand) {
                    ForEach(availableBrands, id: \.self) { brand in
                        Text(brand).tag(brand)
                    }
                }
                .labelsHidden()
                .frame(width: 175)
                .help("Filter by Brand / Mill")

                Picker("Country", selection: $bindableUI.selectedCountry) {
                    ForEach(availableCountries, id: \.self) { country in
                        Text(country).tag(country)
                    }
                }
                .labelsHidden()
                .frame(width: 135)
                .help("Filter by Country")

                Picker("Sort", selection: $bindableUI.sortOption) {
                    ForEach(FlourSortOption.allCases) { option in
                        Text(option.rawValue).tag(option)
                    }
                }
                .labelsHidden()
                .frame(width: 165)
                .help("Sort flours")
            }

            // Grain filter chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    grainFilterChip(title: "All Grains", grain: nil)
                    ForEach([
                        FlourGrainType.wheat,
                        .wholeWheat,
                        .rye,
                        .spelt,
                        .heritageWheat,
                        .multigrain,
                        .emmer,
                        .einkorn,
                        .durum
                    ]) { grain in
                        if viewModel.flourDatabase.contains(where: { $0.grainType == grain }) || ui.selectedGrain == grain {
                            grainFilterChip(title: grain.rawValue, grain: grain)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color.flourSurface.opacity(0.5))
    }

    private func grainFilterChip(title: String, grain: FlourGrainType?) -> some View {
        let isSelected = ui.selectedGrain == grain
        return Button(title) {
            ui.selectedGrain = grain
        }
        .buttonStyle(.plain)
        .font(.caption2.weight(isSelected ? .semibold : .regular))
        .padding(.horizontal, 9)
        .padding(.vertical, 3.5)
        .background(
            isSelected ? Color.flourTeal.opacity(0.18) : Color.secondary.opacity(0.10),
            in: Capsule()
        )
        .foregroundStyle(isSelected ? Color.flourTeal : .secondary)
    }

    // MARK: - Left Master List

    private var flourListPane: some View {
        Group {
            if filteredFlours.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundStyle(.tertiary)
                    Text("No Matching Flours")
                        .font(.subheadline.weight(.semibold))
                    Text("Try clearing your search or filters, or use AI Web Search to look up and import it automatically.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 240)
                    let trimmedQuery = ui.searchText.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedQuery.isEmpty {
                        Button {
                            ui.webSearchQuery = trimmedQuery
                            ui.webSearchError = nil
                            ui.isWebSearchSheetPresented = true
                        } label: {
                            Label("AI Web Search \"\(trimmedQuery)\"", systemImage: "sparkle.magnifyingglass")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.flourTeal)
                        .controlSize(.small)
                    }
                    Button("Clear Filters") {
                        ui.searchText = ""
                        ui.selectedBrand = "All Brands / Mills"
                        ui.selectedCountry = "All Countries"
                        ui.selectedGrain = nil
                    }
                    .controlSize(.small)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredFlours) { flour in
                            flourListRow(flour)
                        }
                    }
                    .padding(10)
                }
            }
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func flourListRow(_ flour: FlourProfile) -> some View {
        let isSelected = selectedFlour?.id == flour.id
        let isInRecipe = viewModel.isFlourUsedInRecipe(flour.id)

        return Button {
            viewModel.selectedFlourIDInBrowser = flour.id
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(flour.brand)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isSelected ? Color.flourAmber : .secondary)
                        .lineLimit(1)

                    Spacer()

                    if isInRecipe {
                        Label("In Recipe", systemImage: "checkmark.circle.fill")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(Color.flourTeal)
                    }

                    if !flour.country.isEmpty {
                        Text(flour.country)
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(flour.name)
                        .font(.callout.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    if !flour.classification.isEmpty {
                        Text(flour.classification)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.secondary.opacity(0.12), in: Capsule())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if !flour.compactSpecSummary.isEmpty {
                    Text(flour.compactSpecSummary)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.flourAmber.opacity(0.13) : Color.flourSurface,
                in: RoundedRectangle(cornerRadius: 8)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.flourAmber.opacity(0.6) : Color.flourBorder.opacity(0.45), lineWidth: isSelected ? 1.2 : 0.8)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Right Detail Inspector

    private var flourDetailPane: some View {
        Group {
            if let flour = selectedFlour {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        detailHeader(flour)
                        recipeActionBar(flour)
                        technicalSpecsGrid(flour)

                        if !flour.recommendedUses.isEmpty {
                            detailTextSection(
                                title: "RECOMMENDED USES",
                                icon: "fork.knife",
                                text: flour.recommendedUses
                            )
                        }

                        if !flour.notes.isEmpty {
                            detailTextSection(
                                title: "TECHNICAL & BAKER NOTES (USED BY AI)",
                                icon: "sparkles",
                                text: flour.notes
                            )
                        }

                        if let rawSourceURL = flour.sourceURL, !rawSourceURL.isEmpty {
                            sourceURLDetailSection(rawURL: rawSourceURL, resolvedURL: flour.resolvedSourceURL)
                        }
                    }
                    .padding(18)
                }
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "leaf")
                        .font(.system(size: 36))
                        .foregroundStyle(.tertiary)
                    Text("Select a Flour")
                        .font(.headline)
                    Text("Choose a flour on the left to inspect its technical properties, edit specs, or add it to your recipe.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 280)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .underPageBackgroundColor))
    }

    private func detailHeader(_ flour: FlourProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(flour.brand.uppercased())
                        .font(.caption.weight(.bold))
                        .tracking(0.6)
                        .foregroundStyle(Color.flourAmber)
                    Text(flour.name)
                        .font(.title2.weight(.bold))
                }

                Spacer()

                HStack(spacing: 6) {
                    Button {
                        ui.resetEditorAutoFillState()
                        ui.editorDraft = FlourEditorDraft(editing: flour)
                    } label: {
                        Label("Edit", systemImage: "pencil")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        if let newID = viewModel.duplicateFlour(id: flour.id) {
                            viewModel.selectedFlourIDInBrowser = newID
                            ui.showToast("Duplicated \(flour.displayName)")
                        }
                    } label: {
                        Image(systemName: "plus.square.on.square")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Duplicate flour as an editable copy")

                    Button(role: .destructive) {
                        ui.flourPendingDelete = flour
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Delete this flour from the database")
                }
            }

            HStack(spacing: 6) {
                if !flour.country.isEmpty {
                    badgePill(flour.country, icon: "globe", tint: .secondary)
                }
                if !flour.classification.isEmpty {
                    badgePill(flour.classification, icon: "tag", tint: .flourAmber)
                }
                badgePill(flour.grainType.rawValue, icon: "leaf", tint: .flourTeal)
                if flour.millingMethod != .unspecified {
                    badgePill(flour.millingMethod.rawValue, icon: "gearshape", tint: .secondary)
                }
                if flour.isOrganic {
                    badgePill("Organic", icon: "checkmark.seal", tint: .green)
                }
                if !flour.isBuiltIn {
                    badgePill("Custom", icon: "person", tint: .purple)
                }
            }
        }
    }

    private func recipeActionBar(_ flour: FlourProfile) -> some View {
        let alreadyInRecipe = viewModel.isFlourUsedInRecipe(flour.id)

        return HStack(spacing: 10) {
            Button {
                viewModel.setSingleRecipeFlour(flour)
                ui.showToast("Set recipe flour to 100% \(flour.displayName)")
            } label: {
                Label("Use as 100% Recipe Flour", systemImage: "checkmark.circle")
            }
            .buttonStyle(.borderedProminent)
            .tint(.flourTeal)
            .controlSize(.regular)

            Button {
                viewModel.addFlourToRecipe(flour)
                ui.showToast("Added \(flour.displayName) to recipe blend")
            } label: {
                Label(alreadyInRecipe ? "Already in Blend" : "Add to Recipe Blend", systemImage: alreadyInRecipe ? "checkmark" : "plus.circle")
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
            .disabled(alreadyInRecipe)

            Spacer()

            Text(flour.strengthTier)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .background(Color.flourSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.flourTeal.opacity(0.30), lineWidth: 1))
    }

    private func technicalSpecsGrid(_ flour: FlourProfile) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("TECHNICAL FLOUR PROPERTIES")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)

            LazyVGrid(columns: [
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10),
                GridItem(.flexible(), spacing: 10)
            ], spacing: 10) {
                specTile(
                    label: "Protein",
                    value: flour.proteinPercent.map { String(format: "%.1f%%", $0) } ?? "—",
                    subtitle: "Gluten-forming potential",
                    accent: .flourAmber
                )
                specTile(
                    label: "Strength (W)",
                    value: flour.wValue.map { "W \($0)" } ?? "—",
                    subtitle: flour.wValue != nil ? flour.strengthTier : "Chopin Alveograph",
                    accent: .flourTeal
                )
                specTile(
                    label: "P/L Ratio",
                    value: flour.plRatio.map { String(format: "%.2f", $0) } ?? "—",
                    subtitle: flour.plInterpretation ?? "Tenacity / Extensibility",
                    accent: .secondary
                )
                specTile(
                    label: "Ash Content",
                    value: flour.ashPercent.map { String(format: "%.2f%%", $0) } ?? "—",
                    subtitle: flour.ashPercent.map { String(format: "%.0f mg / 100g", $0 * 1000) } ?? "Mineral extraction",
                    accent: .flourWheat
                )
                specTile(
                    label: "Water Absorption",
                    value: flour.waterAbsorptionPercent.map { String(format: "%.0f%%", $0) } ?? "—",
                    subtitle: "Typical hydration capacity",
                    accent: .blue
                )
                specTile(
                    label: "Falling Number",
                    value: flour.fallingNumberSeconds.map { "\($0) s" } ?? "—",
                    subtitle: fallingNumberHint(flour.fallingNumberSeconds),
                    accent: .secondary
                )
            }

            if let extraction = flour.extractionRatePercent {
                HStack(spacing: 6) {
                    Image(systemName: "dial.medium")
                        .font(.caption)
                        .foregroundStyle(Color.flourAmber)
                    Text(String(format: "Extraction Rate: %.0f%% of whole grain kernel", extraction))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 2)
            }
        }
    }

    private func fallingNumberHint(_ fn: Int?) -> String {
        guard let fn else { return "Hagberg enzyme index" }
        if fn < 200 { return "High amylase activity" }
        if fn <= 300 { return "Balanced amylase activity" }
        return "Low amylase (slower browning)"
    }

    private func specTile(label: String, value: String, subtitle: String, accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label.uppercased())
                .font(.system(size: 9.5, weight: .bold))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.weight(.bold).monospacedDigit())
                .foregroundStyle(value == "—" ? Color.secondary.opacity(0.5) : accent)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.flourSurface, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.flourBorder.opacity(0.5), lineWidth: 1))
    }

    private func detailTextSection(title: String, icon: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
                .background(Color.flourSurface, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.flourBorder.opacity(0.5), lineWidth: 1))
        }
    }

    private func sourceURLDetailSection(rawURL: String, resolvedURL: URL?) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("DATA SOURCE URL", systemImage: "link")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.secondary)
            HStack(spacing: 10) {
                Image(systemName: "globe")
                    .font(.callout)
                    .foregroundStyle(Color.flourTeal)

                if let url = resolvedURL {
                    Link(destination: url) {
                        HStack(spacing: 4) {
                            Text(rawURL)
                                .font(.callout)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Image(systemName: "arrow.up.right.square")
                                .font(.caption)
                        }
                    }
                    .foregroundStyle(Color.flourTeal)
                } else {
                    Text(rawURL)
                        .font(.callout)
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(rawURL, forType: .string)
                    ui.showToast("Copied source URL")
                } label: {
                    Image(systemName: "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Copy source URL to clipboard")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.flourSurface, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.flourBorder.opacity(0.5), lineWidth: 1))
        }
    }

    private func badgePill(_ text: String, icon: String, tint: Color) -> some View {
        Label(text, systemImage: icon)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(tint.opacity(0.12), in: Capsule())
            .foregroundStyle(tint)
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            if let error = viewModel.flourStoreError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if let toast = ui.feedbackMessage {
                Label(toast, systemImage: "checkmark.circle.fill")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Color.flourTeal)
            } else {
                Text("Showing \(filteredFlours.count) of \(viewModel.flourDatabase.count) flours · Stored in Application Support/BakerCalc/flour-database.json")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Done") {
                dismiss()
            }
            .buttonStyle(.borderedProminent)
            .tint(.flourAmber)
            .keyboardShortcut(.defaultAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

// MARK: - Add / Edit Flour Sheet

struct FlourEditorSheet: View {
    @Bindable var draft: FlourEditorDraft
    @Bindable var ui: FlourUIState
    @Bindable var auditViewModel: RecipeAuditViewModel
    let onSave: (FlourProfile) -> Void

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: draft.isEditing ? "pencil.circle.fill" : "plus.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.flourAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(draft.isEditing ? "Edit Flour Properties" : "Add New Flour to Database")
                        .font(.headline)
                    Text("Type a brand & flour name and click Auto-Fill from Web, or enter specs manually.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if ui.isAutoFillingEditor {
                    Button("Cancel", role: .cancel) {
                        ui.cancelEditorAutoFill()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                } else {
                    Button {
                        ui.autoFillEditorDraft(
                            draft,
                            routingMode: auditViewModel.routingMode,
                            onMissingAPIKey: {
                                auditViewModel.isSettingsSheetPresented = true
                            }
                        )
                    } label: {
                        Label("Auto-Fill from Web", systemImage: "sparkle.magnifyingglass")
                    }
                    .buttonStyle(.bordered)
                    .tint(.flourTeal)
                    .controlSize(.small)
                    .disabled(draft.autoFillSearchQuery.isEmpty)
                    .help("Use Gemini AI + Google Search to look up and populate this flour's technical properties")
                }
            }
            .padding(18)

            if ui.isAutoFillingEditor || ui.editorAutoFillStatus != nil || ui.editorAutoFillError != nil {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    if ui.isAutoFillingEditor {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(ui.editorAutoFillStatus ?? "Searching the web…")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color.flourTeal)
                        }
                    } else if let error = ui.editorAutoFillError {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.red)
                    } else if let status = ui.editorAutoFillStatus {
                        Label(status, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Color.flourTeal)
                    }

                    if !ui.editorAutoFillCitations.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(ui.editorAutoFillCitations) { cite in
                                    if let url = URL(string: cite.url) {
                                        Link(destination: url) {
                                            Label(cite.title, systemImage: "globe")
                                                .font(.caption2)
                                                .padding(.horizontal, 7)
                                                .padding(.vertical, 2.5)
                                                .background(Color.flourSurface, in: Capsule())
                                                .overlay(Capsule().stroke(Color.flourBorder.opacity(0.6), lineWidth: 0.7))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 9)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.flourTeal.opacity(0.07))
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Identity
                    VStack(alignment: .leading, spacing: 10) {
                        Text("BRAND & CLASSIFICATION")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            labeledField("Brand / Mill *", placeholder: "e.g. Molino Caputo", text: $draft.brand)
                            labeledField("Flour Name *", placeholder: "e.g. Pizzeria (Blue)", text: $draft.name)
                        }

                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Country")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                TextField("e.g. Italy, France, United States", text: $draft.country)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.callout)
                            }
                            labeledField("Type / Classification", placeholder: "e.g. T65, Tipo 00, Type 550", text: $draft.classification)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 5) {
                                ForEach(["Italy", "France", "Germany", "United Kingdom", "Netherlands", "Belgium", "Switzerland", "Austria", "Sweden", "Denmark", "Spain", "United States", "Canada", "Japan"], id: \.self) { c in
                                    Button(c) { draft.country = c }
                                        .buttonStyle(.plain)
                                        .font(.caption2)
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(draft.country == c ? Color.flourAmber.opacity(0.20) : Color.secondary.opacity(0.10), in: Capsule())
                                        .foregroundStyle(draft.country == c ? Color.flourAmber : .secondary)
                                }
                            }
                        }

                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Grain Type")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Picker("Grain Type", selection: $draft.grainType) {
                                    ForEach(FlourGrainType.allCases) { g in
                                        Text(g.rawValue).tag(g)
                                    }
                                }
                                .labelsHidden()
                            }

                            VStack(alignment: .leading, spacing: 4) {
                                Text("Milling Method")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Picker("Milling Method", selection: $draft.millingMethod) {
                                    ForEach(FlourMillingMethod.allCases) { m in
                                        Text(m.rawValue).tag(m)
                                    }
                                }
                                .labelsHidden()
                            }

                            Toggle("Organic", isOn: $draft.isOrganic)
                                .toggleStyle(.checkbox)
                                .padding(.top, 14)
                        }
                    }

                    Divider()

                    // Technical specs
                    VStack(alignment: .leading, spacing: 10) {
                        Text("TECHNICAL BAKING PROPERTIES")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ], spacing: 10) {
                            labeledNumericField("Protein (%)", placeholder: "e.g. 12.5", text: $draft.proteinText)
                            labeledNumericField("Strength Index (W)", placeholder: "e.g. 280", text: $draft.wValueText)
                            labeledNumericField("P/L Ratio", placeholder: "e.g. 0.55", text: $draft.plRatioText)
                            labeledNumericField("Ash Content (%)", placeholder: "e.g. 0.65", text: $draft.ashText)
                            labeledNumericField("Water Absorption (%)", placeholder: "e.g. 66", text: $draft.absorptionText)
                            labeledNumericField("Falling Number (s)", placeholder: "e.g. 250", text: $draft.fallingNumberText)
                            labeledNumericField("Extraction Rate (%)", placeholder: "e.g. 80", text: $draft.extractionText)
                        }
                    }

                    Divider()

                    // Guidance & Notes
                    VStack(alignment: .leading, spacing: 10) {
                        Text("BAKING GUIDANCE & NOTES")
                            .font(.caption2.weight(.bold))
                            .foregroundStyle(.secondary)

                        labeledField("Recommended Uses", placeholder: "e.g. Country sourdough, baguettes, 24–48h cold retard", text: $draft.recommendedUses)

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Source URL (Optional — mill spec sheet or product webpage)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 6) {
                                TextField("https://www.example-mill.com/flour-spec", text: $draft.sourceURLText)
                                    .textFieldStyle(.roundedBorder)
                                    .font(.callout)
                                if let openURL = draft.resolvedSourceURL {
                                    Link(destination: openURL) {
                                        Label("Open", systemImage: "arrow.up.right.square")
                                            .font(.caption)
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Technical / Baker Notes (injected into AI Recipe Check & Baker Chat)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            TextEditor(text: $draft.notes)
                                .font(.callout)
                                .frame(height: 82)
                                .scrollContentBackground(.hidden)
                                .padding(6)
                                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.flourBorder.opacity(0.7), lineWidth: 1))
                        }
                    }

                    if let validationError = draft.validationError {
                        Text(validationError)
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(18)
            }

            Divider()

            HStack {
                Button("Cancel") {
                    ui.cancelEditorAutoFill()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button(draft.isEditing ? "Save Changes" : "Add Flour") {
                    if let flour = draft.buildValidatedFlour() {
                        ui.cancelEditorAutoFill()
                        onSave(flour)
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.flourAmber)
                .keyboardShortcut(.defaultAction)
                .disabled(!draft.canSave || ui.isAutoFillingEditor)
            }
            .padding(16)
        }
        .frame(width: 600, height: 635)
        .onDisappear {
            ui.cancelEditorAutoFill()
        }
        .sheet(isPresented: $auditViewModel.isSettingsSheetPresented) {
            AISettingsView(auditViewModel: auditViewModel)
        }
    }

    private func labeledField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.callout)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func labeledNumericField(_ label: String, placeholder: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.callout.monospacedDigit())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
