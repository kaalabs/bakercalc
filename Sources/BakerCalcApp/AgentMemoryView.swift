import AppKit
import Observation
import SwiftUI
import BakerCalcCore

private extension Color {
    static let memAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let memTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let memCard = Color(nsColor: .controlBackgroundColor)
    static let memBorder = Color(nsColor: .separatorColor)
}

/// Observable UI state for `AgentMemoryBrowserContent` (avoids SwiftUIMacros `@State` for CommandLineTools builds).
@MainActor
@Observable
public final class AgentMemoryUIState {
    public var searchQuery: String = ""
    public var selectedCategory: AgentMemoryCategory? = nil
    public var showSuperseded: Bool = false
    public var editingMemory: AgentMemoryItem? = nil
    public var isCreatingNew: Bool = false
    public var copiedExport: Bool = false

    public var draftTitle: String = ""
    public var draftContent: String = ""
    public var draftCategory: AgentMemoryCategory = .bakerPreference
    public var draftTagsText: String = ""
    public var draftImportance: Int = 3
    public var draftPinned: Bool = false

    public init() {}

    public func beginCreatingNew() {
        editingMemory = nil
        draftTitle = ""
        draftContent = ""
        draftCategory = .bakerPreference
        draftTagsText = ""
        draftImportance = 3
        draftPinned = false
        isCreatingNew = true
    }

    public func beginEditing(_ item: AgentMemoryItem) {
        isCreatingNew = false
        editingMemory = item
        draftTitle = item.title
        draftContent = item.content
        draftCategory = item.category
        draftTagsText = item.tags.joined(separator: ", ")
        draftImportance = item.importance
        draftPinned = item.isPinned
    }

    public func cancelEditing() {
        isCreatingNew = false
        editingMemory = nil
    }
}

/// Reusable persistent memory browser & editor used both in `AISettingsView` (Persistent Memory section)
/// and in the standalone `AgentMemoryView` modal sheet (⇧⌘M).
struct AgentMemoryBrowserContent: View {
    @Bindable var auditVM: RecipeAuditViewModel

    private var ui: AgentMemoryUIState { auditVM.memoryUI }

    private var filteredMemories: [AgentMemoryItem] {
        let base = auditVM.memories.filter { ui.showSuperseded || !$0.isSuperseded }
        let byCat = ui.selectedCategory.map { cat in base.filter { $0.category == cat } } ?? base
        let q = ui.searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let matched: [AgentMemoryItem]
        if q.isEmpty {
            matched = byCat
        } else {
            matched = byCat.filter { m in
                m.title.lowercased().contains(q)
                || m.content.lowercased().contains(q)
                || m.tags.contains(where: { $0.lowercased().contains(q) })
            }
        }
        return matched.sorted {
            if $0.isSuperseded != $1.isSuperseded { return !$0.isSuperseded }
            if $0.isPinned != $1.isPinned { return $0.isPinned }
            if $0.importance != $1.importance { return $0.importance > $1.importance }
            return $0.updatedAt > $1.updatedAt
        }
    }

    var body: some View {
        @Bindable var uiBindable = auditVM.memoryUI
        VStack(spacing: 0) {
            filterBar(ui: uiBindable)
            Divider()

            if uiBindable.isCreatingNew || uiBindable.editingMemory != nil {
                editorForm(ui: uiBindable)
            } else if filteredMemories.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(filteredMemories) { item in
                            memoryRow(item)
                        }
                    }
                    .padding(14)
                }
                .background(Color(nsColor: .windowBackgroundColor))
            }
        }
        .onAppear {
            auditVM.refreshMemories()
            if let preselected = auditVM.selectedMemoryIDForSheet,
               let match = auditVM.memories.first(where: { $0.id == preselected }) {
                auditVM.memoryUI.beginEditing(match)
                auditVM.selectedMemoryIDForSheet = nil
            }
        }
    }

    private func filterBar(ui: AgentMemoryUIState) -> some View {
        @Bindable var ui = ui
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Search memories, tags, flours, oven notes…", text: $ui.searchQuery)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !ui.searchQuery.isEmpty {
                        Button {
                            ui.searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.memBorder.opacity(0.8), lineWidth: 1))

                Toggle("Show superseded", isOn: $ui.showSuperseded)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    categoryChip(label: "All", isSelected: ui.selectedCategory == nil) {
                        ui.selectedCategory = nil
                    }
                    ForEach(AgentMemoryCategory.allCases) { cat in
                        categoryChip(label: cat.displayName, isSelected: ui.selectedCategory == cat) {
                            ui.selectedCategory = (ui.selectedCategory == cat) ? nil : cat
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.memCard.opacity(0.6))
    }

    private func categoryChip(label: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label)
                .font(.caption2.weight(isSelected ? .semibold : .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(
                    isSelected ? Color.memAmber.opacity(0.18) : Color(nsColor: .textBackgroundColor),
                    in: Capsule()
                )
                .foregroundStyle(isSelected ? Color.memAmber : .secondary)
                .overlay(Capsule().stroke(isSelected ? Color.memAmber.opacity(0.55) : Color.memBorder.opacity(0.6), lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    private func memoryRow(_ item: AgentMemoryItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 7) {
                Label(item.category.displayName, systemImage: item.category.systemImage)
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2)
                    .background(Color.memTeal.opacity(0.13), in: Capsule())
                    .foregroundStyle(Color.memTeal)

                Text(item.source.displayLabel)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.secondary)

                if item.isSuperseded {
                    Text("Superseded")
                        .font(.system(size: 9.5, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1.5)
                        .background(Color.secondary.opacity(0.15), in: Capsule())
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Text("Priority \(item.importance)/5")
                    .font(.system(size: 10).monospacedDigit())
                    .foregroundStyle(.tertiary)

                Button {
                    auditVM.toggleMemoryPin(id: item.id)
                } label: {
                    Image(systemName: item.isPinned ? "pin.fill" : "pin")
                        .font(.caption)
                        .foregroundStyle(item.isPinned ? Color.memAmber : .secondary)
                }
                .buttonStyle(.plain)
                .help(item.isPinned ? "Unpin from core session brief" : "Pin to always include in chat context")

                Button {
                    ui.beginEditing(item)
                } label: {
                    Image(systemName: "pencil")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Edit memory")

                Button {
                    auditVM.deleteMemoryFromUI(id: item.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.red.opacity(0.8))
                }
                .buttonStyle(.plain)
                .help("Delete memory")
            }

            Text(item.title)
                .font(.subheadline.weight(.semibold))
                .opacity(item.isSuperseded ? 0.6 : 1.0)

            Text(item.content)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)

            if !item.tags.isEmpty {
                HStack(spacing: 5) {
                    ForEach(item.tags.prefix(8), id: \.self) { tag in
                        Text("#\(tag)")
                            .font(.system(size: 10))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.memCard, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(item.isPinned ? Color.memAmber.opacity(0.45) : Color.memBorder.opacity(0.6), lineWidth: 1)
        )
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "brain")
                .font(.system(size: 32))
                .foregroundStyle(Color.memAmber.opacity(0.7))
            Text(auditVM.memories.isEmpty ? "No Persistent Memories Yet" : "No Matching Memories")
                .font(.headline)
            Text(auditVM.memories.isEmpty
                 ? "Share bake feedback, oven quirks, or flour preferences in Baker Chat—the AI Consultant will automatically remember them across sessions, or you can add notes manually here."
                 : "Try clearing your search or category filter.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func editorForm(ui: AgentMemoryUIState) -> some View {
        @Bindable var ui = ui
        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(ui.isCreatingNew ? "New Persistent Memory" : "Edit Memory")
                    .font(.headline)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Title")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("e.g., Home oven runs 15°C hot", text: $ui.draftTitle)
                        .textFieldStyle(.roundedBorder)
                }

                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Category")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Picker("Category", selection: $ui.draftCategory) {
                            ForEach(AgentMemoryCategory.allCases) { cat in
                                Text(cat.displayName).tag(cat)
                            }
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Importance (\(ui.draftImportance)/5)")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Stepper("", value: $ui.draftImportance, in: 1...5)
                            .labelsHidden()
                    }

                    Spacer()

                    Toggle("Pin in core context", isOn: $ui.draftPinned)
                        .toggleStyle(.checkbox)
                        .padding(.top, 14)
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Details")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextEditor(text: $ui.draftContent)
                        .font(.callout)
                        .frame(minHeight: 110)
                        .padding(6)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                        .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.memBorder, lineWidth: 1))
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Tags (comma-separated)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    TextField("oven, temperature, sourdough", text: $ui.draftTagsText)
                        .textFieldStyle(.roundedBorder)
                }

                HStack {
                    Button("Cancel") {
                        ui.cancelEditing()
                    }
                    Spacer()
                    Button("Save Memory") {
                        let tags = ui.draftTagsText
                            .split(separator: ",")
                            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                            .filter { !$0.isEmpty }
                        let existing = ui.editingMemory
                        let item = AgentMemoryItem(
                            id: existing?.id ?? UUID().uuidString,
                            category: ui.draftCategory,
                            title: ui.draftTitle,
                            content: ui.draftContent,
                            tags: tags,
                            linkedRecipeIDs: existing?.linkedRecipeIDs ?? [],
                            linkedFlourIDs: existing?.linkedFlourIDs ?? [],
                            importance: ui.draftImportance,
                            confidence: existing?.confidence ?? 1.0,
                            isPinned: ui.draftPinned,
                            source: existing?.source ?? .userCreated,
                            createdAt: existing?.createdAt ?? Date(),
                            updatedAt: Date(),
                            lastAccessedAt: existing?.lastAccessedAt,
                            accessCount: existing?.accessCount ?? 0,
                            supersededByID: existing?.supersededByID
                        )
                        auditVM.saveMemoryFromUI(item)
                        ui.cancelEditing()
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.memAmber)
                    .disabled(ui.draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || ui.draftContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(.top, 4)
            }
            .padding(16)
        }
    }
}

/// Dedicated macOS sheet to inspect, search, pin, add, edit, export, or delete
/// the AI Baker Consultant's persistent memories.
struct AgentMemoryView: View {
    @Bindable var auditVM: RecipeAuditViewModel

    private var ui: AgentMemoryUIState { auditVM.memoryUI }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "brain")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.memAmber)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text("Persistent AI Memory")
                            .font(.title3.weight(.semibold))
                        Text("\(auditVM.activeMemoryCount) active")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(Color.memTeal.opacity(0.14), in: Capsule())
                            .foregroundStyle(Color.memTeal)
                    }
                    Text("Preferences, kitchen quirks, bake feedback, flour observations, and agent notes persisted across sessions.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    let md = auditVM.exportMemoriesMarkdown()
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(md, forType: .string)
                    ui.copiedExport = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.8))
                        ui.copiedExport = false
                    }
                } label: {
                    Label(ui.copiedExport ? "Copied" : "Export MD", systemImage: ui.copiedExport ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(auditVM.memories.isEmpty)

                Button {
                    ui.beginCreatingNew()
                } label: {
                    Label("Add Memory", systemImage: "plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(.memAmber)
                .controlSize(.small)

                Button("Done") {
                    ui.cancelEditing()
                    auditVM.isMemorySheetPresented = false
                }
                .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)

            Divider()

            AgentMemoryBrowserContent(auditVM: auditVM)
        }
        .frame(width: 680, height: 540)
    }
}
