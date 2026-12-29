import SwiftUI
import BakerCalcCore

private extension Color {
    static let sheetAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let sheetTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let sheetCardSurface = Color(nsColor: .controlBackgroundColor)
    static let sheetBorder = Color(nsColor: .separatorColor)
}

/// Sheet for saving the current formula as a persisted recipe in the Recipes picker.
struct SaveRecipeSheet: View {
    @Bindable var viewModel: RecipeViewModel
    var onDidSaveRecipe: ((RecipePreset) -> Void)? = nil
    var onDidCancel: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isNameFocused: Bool

    private var trimmedName: String {
        viewModel.saveSheetDraftName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var duplicateRecipe: RecipePreset? {
        viewModel.existingSavedRecipe(named: trimmedName)
    }

    private var previewSubtitle: String {
        let custom = viewModel.saveSheetDraftSubtitle.trimmingCharacters(in: .whitespacesAndNewlines)
        return custom.isEmpty ? viewModel.generatedSubtitleForCurrentRecipe : custom
    }

    private var filteredSavedRecipes: [RecipePreset] {
        guard let styleFilter = viewModel.manageStyleFilter else {
            return viewModel.savedRecipes
        }
        return viewModel.savedRecipes.filter { $0.input.breadStyle == styleFilter }
    }

    private var presentStylesInSaved: [BreadStyleID] {
        let styles = Set(viewModel.savedRecipes.map { $0.input.breadStyle })
        return BreadStyleID.allCases.filter { styles.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: "book.pages.fill")
                    .font(.title2)
                    .foregroundStyle(Color.sheetAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Save Recipe")
                        .font(.headline)
                    Text("Saved recipes appear in the Recipes picker alongside example recipes.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Divider()

            // Name & optional subtitle inputs
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("RECIPE NAME")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g. Weekend Country Sourdough", text: $viewModel.saveSheetDraftName)
                        .textFieldStyle(.roundedBorder)
                        .focused($isNameFocused)
                        .onSubmit {
                            if !trimmedName.isEmpty && duplicateRecipe == nil {
                                saveAsNew()
                            }
                        }
                }

                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("PICKER SUBTITLE (OPTIONAL)")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("Auto-generated if left blank")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    TextField(viewModel.generatedSubtitleForCurrentRecipe, text: $viewModel.saveSheetDraftSubtitle)
                        .textFieldStyle(.roundedBorder)
                        .font(.callout)
                }
            }

            // Live picker preview
            VStack(alignment: .leading, spacing: 6) {
                Text("RECIPE PICKER PREVIEW")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(trimmedName.isEmpty ? "Untitled \(viewModel.activeTemplate.displayName)" : trimmedName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(trimmedName.isEmpty ? .secondary : .primary)
                        Label(viewModel.activeTemplate.shortName, systemImage: viewModel.activeTemplate.systemImage)
                            .font(.system(size: 9.5, weight: .semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(Color.sheetAmber.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.sheetAmber)
                    }
                    Text(previewSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    let extras = savedExtrasSummary
                    if !extras.isEmpty {
                        Text(extras)
                            .font(.caption2)
                            .foregroundStyle(Color.sheetTeal)
                            .padding(.top, 2)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.sheetCardSurface, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.sheetBorder.opacity(0.6), lineWidth: 1))
            }

            // Duplicate name notice
            if let existing = duplicateRecipe {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(Color.sheetAmber)
                        .font(.callout)
                        .padding(.top, 1)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("A saved recipe named \"\(existing.name)\" already exists.")
                            .font(.caption.weight(.semibold))
                        Text("Replace the existing recipe, save a separate copy, or choose another name.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.sheetAmber.opacity(0.10), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(Color.sheetAmber.opacity(0.35), lineWidth: 1))
            }

            if let error = viewModel.recipeStoreError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            // Footer Actions
            HStack {
                Button("Cancel") {
                    onDidCancel?()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                if let existing = duplicateRecipe {
                    Button("Save as Separate Copy") {
                        saveAsNew()
                    }
                    .disabled(trimmedName.isEmpty)

                    Button("Replace Existing") {
                        if viewModel.saveCurrentRecipe(
                            name: trimmedName,
                            customSubtitle: viewModel.saveSheetDraftSubtitle,
                            overwriteID: existing.id
                        ) {
                            if let saved = viewModel.activeSavedRecipe {
                                onDidSaveRecipe?(saved)
                            }
                            dismiss()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.sheetAmber)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty)
                } else {
                    Button("Save Recipe") {
                        saveAsNew()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.sheetAmber)
                    .keyboardShortcut(.defaultAction)
                    .disabled(trimmedName.isEmpty)
                }
            }
        }
        .padding(20)
        .frame(width: 450)
        .onAppear {
            isNameFocused = true
        }
    }

    private var savedExtrasSummary: String {
        var parts: [String] = []
        if let count = viewModel.loafCount {
            parts.append(count == 1 ? "1 loaf" : "\(count) loaves")
        }
        if !viewModel.bakerNotes.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            parts.append("Includes baker's notes")
        }
        let meta = viewModel.bakingContext.recipeMetadataOnly
        let metaCount = meta.formulaMetadataFilledCount + meta.goalsFilledCount
        if metaCount > 0 {
            parts.append("\(metaCount) recipe metadata field\(metaCount == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
    }

    private func saveAsNew() {
        if viewModel.saveCurrentRecipe(
            name: trimmedName,
            customSubtitle: viewModel.saveSheetDraftSubtitle,
            overwriteID: nil
        ) {
            if let saved = viewModel.activeSavedRecipe {
                onDidSaveRecipe?(saved)
            }
            dismiss()
        }
    }
}

/// Sheet for inspecting, loading, renaming, duplicating, and deleting saved user recipes.
struct ManageSavedRecipesSheet: View {
    @Bindable var viewModel: RecipeViewModel
    var bakeLogVM: BakeLogViewModel? = nil
    @Environment(\.dismiss) private var dismiss

    private var filteredSavedRecipes: [RecipePreset] {
        guard let styleFilter = viewModel.manageStyleFilter else {
            return viewModel.savedRecipes
        }
        return viewModel.savedRecipes.filter { $0.input.breadStyle == styleFilter }
    }

    private var presentStylesInSaved: [BreadStyleID] {
        let styles = Set(viewModel.savedRecipes.map { $0.input.breadStyle })
        return BreadStyleID.allCases.filter { styles.contains($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Header
            HStack {
                HStack(spacing: 10) {
                    Image(systemName: "books.vertical.fill")
                        .font(.title2)
                        .foregroundStyle(Color.sheetAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Saved Recipes")
                            .font(.headline)
                        Text("Load, rename, duplicate, or remove your saved bread formulas.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    dismiss()
                    viewModel.presentSaveAsNewSheet()
                } label: {
                    Label("Save Current…", systemImage: "plus")
                }
                .controlSize(.small)
            }

            Divider()

            if viewModel.savedRecipes.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "book.closed")
                        .font(.system(size: 32))
                        .foregroundStyle(.tertiary)
                    Text("No Saved Recipes Yet")
                        .font(.subheadline.weight(.semibold))
                    Text("Save your current formula to access it anytime from the Recipes picker.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Save Current Recipe…") {
                        dismiss()
                        viewModel.presentSaveAsNewSheet()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.sheetAmber)
                    .padding(.top, 4)
                }
                .frame(maxWidth: .infinity, minHeight: 200)
            } else {
                if presentStylesInSaved.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            styleFilterPill(title: "All (\(viewModel.savedRecipes.count))", style: nil)
                            ForEach(presentStylesInSaved) { style in
                                let count = viewModel.savedRecipes.filter { $0.input.breadStyle == style }.count
                                styleFilterPill(title: "\(style.shortName) (\(count))", style: style)
                            }
                        }
                    }
                }

                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(filteredSavedRecipes) { recipe in
                            recipeRow(recipe)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(minHeight: 220, maxHeight: 380)
            }

            if let error = viewModel.recipeStoreError {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
            }

            Divider()

            HStack {
                Text("\(viewModel.savedRecipes.count) saved recipe\(viewModel.savedRecipes.count == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Done") {
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 540)
        .alert(
            "Delete Saved Recipe?",
            isPresented: Binding(
                get: { viewModel.manageRecipePendingDelete != nil },
                set: { if !$0 { viewModel.manageRecipePendingDelete = nil } }
            ),
            presenting: viewModel.manageRecipePendingDelete
        ) { recipe in
            Button("Delete", role: .destructive) {
                viewModel.deleteSavedRecipe(id: recipe.id)
                viewModel.manageRecipePendingDelete = nil
            }
            Button("Cancel", role: .cancel) {
                viewModel.manageRecipePendingDelete = nil
            }
        } message: { recipe in
            Text("“\(recipe.name)” will be permanently removed from your saved recipes.")
        }
        .onDisappear {
            viewModel.manageEditingRecipeID = nil
            viewModel.manageRecipePendingDelete = nil
        }
    }

    @ViewBuilder
    private func recipeRow(_ recipe: RecipePreset) -> some View {
        let isEditing = viewModel.manageEditingRecipeID == recipe.id
        let isActive = viewModel.activeRecipeID == recipe.id

        VStack(alignment: .leading, spacing: 8) {
            if isEditing {
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Recipe name", text: $viewModel.manageEditNameDraft)
                        .textFieldStyle(.roundedBorder)
                    TextField(RecipePreset.generateSubtitle(for: recipe.input), text: $viewModel.manageEditSubtitleDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    HStack {
                        Spacer()
                        Button("Cancel") {
                            viewModel.manageEditingRecipeID = nil
                        }
                        .controlSize(.small)
                        Button("Save Changes") {
                            if viewModel.renameSavedRecipe(
                                id: recipe.id,
                                newName: viewModel.manageEditNameDraft,
                                newSubtitle: viewModel.manageEditSubtitleDraft
                            ) {
                                viewModel.manageEditingRecipeID = nil
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.sheetAmber)
                        .controlSize(.small)
                        .disabled(viewModel.manageEditNameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            } else {
                HStack(alignment: .top, spacing: 10) {
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 6) {
                            Text(recipe.name)
                                .font(.subheadline.weight(.semibold))
                            let styleTmpl = BreadStyleRegistry.template(for: recipe.input.breadStyle)
                            Label(styleTmpl.shortName, systemImage: styleTmpl.systemImage)
                                .font(.system(size: 9.5, weight: .semibold))
                                .padding(.horizontal, 5.5)
                                .padding(.vertical, 1)
                                .background(Color.sheetAmber.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.sheetAmber)
                            if isActive {
                                Text("Active")
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(Color.sheetTeal.opacity(0.15), in: Capsule())
                                    .foregroundStyle(Color.sheetTeal)
                            }
                        }

                        Text(recipe.subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack(spacing: 8) {
                            if let count = recipe.loafCount {
                                Text(count == 1 ? "1 loaf" : "\(count) loaves")
                            }
                            if let logCount = bakeLogVM?.logs(forRecipeID: recipe.id).count, logCount > 0 {
                                Text("\(logCount) bake log\(logCount == 1 ? "" : "s")")
                                    .foregroundStyle(Color.sheetAmber)
                            }
                            if let savedAt = recipe.savedAt {
                                Text("Saved \(savedAt.formatted(date: .abbreviated, time: .shortened))")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    }

                    Spacer()

                    HStack(spacing: 6) {
                        if let bakeLogVM {
                            Button("Logs") {
                                dismiss()
                                bakeLogVM.openBrowser(forRecipeID: recipe.id)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help("View Baker's Logs for \(recipe.name)")
                        }

                        Button("Load") {
                            viewModel.applyPreset(recipe)
                            dismiss()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button {
                            viewModel.manageEditingRecipeID = recipe.id
                            viewModel.manageEditNameDraft = recipe.name
                            viewModel.manageEditSubtitleDraft = recipe.subtitle
                        } label: {
                            Image(systemName: "pencil")
                        }
                        .buttonStyle(.borderless)
                        .help("Rename recipe")

                        Button {
                            viewModel.duplicateSavedRecipe(id: recipe.id)
                        } label: {
                            Image(systemName: "plus.square.on.square")
                        }
                        .buttonStyle(.borderless)
                        .help("Duplicate recipe")

                        Button(role: .destructive) {
                            viewModel.manageRecipePendingDelete = recipe
                        } label: {
                            Image(systemName: "trash")
                        }
                        .buttonStyle(.borderless)
                        .help("Delete recipe")
                    }
                }
            }
        }
        .padding(12)
        .background(Color.sheetCardSurface, in: RoundedRectangle(cornerRadius: 9))
        .overlay(
            RoundedRectangle(cornerRadius: 9)
                .stroke(isActive ? Color.sheetTeal.opacity(0.45) : Color.sheetBorder.opacity(0.6), lineWidth: 1)
        )
    }

    private func styleFilterPill(title: String, style: BreadStyleID?) -> some View {
        let isSelected = (viewModel.manageStyleFilter == style)
        return Button(title) {
            viewModel.manageStyleFilter = style
        }
        .buttonStyle(.plain)
        .font(.caption2.weight(isSelected ? .semibold : .regular))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(isSelected ? Color.sheetAmber.opacity(0.18) : Color.secondary.opacity(0.10), in: Capsule())
        .foregroundStyle(isSelected ? Color.sheetAmber : .secondary)
    }
}
