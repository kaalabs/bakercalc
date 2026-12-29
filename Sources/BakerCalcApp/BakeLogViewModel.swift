import AppKit
import Foundation
import Observation
import UniformTypeIdentifiers
import BakerCalcCore

@MainActor
@Observable
public final class BakeLogViewModel {
    public static let allRecipesFilterID = "__ALL_RECIPES__"

    public let store: BakeLogStore
    public private(set) var logs: [BakeLogEntry] = []
    public var storeError: String?

    // Sheet & navigation state
    public var isSheetPresented: Bool = false
    public var selectedRecipeFilterID: String = BakeLogViewModel.allRecipesFilterID
    public var selectedLogID: String?
    public var pendingDeleteLog: BakeLogEntry?
    public var previewPhoto: BakePhotoAttachment?
    public var isAsBakedFormulaExpanded: Bool = false
    public var isPhotoDropTargeted: Bool = false

    // Inline prompt when starting a bake log from an unsaved calculator formula
    public var showUnsavedRecipePrompt: Bool = false
    public var unsavedRecipeNameDraft: String = ""

    // Transient UI feedback
    public var copiedConfirmationLogID: String?

    private var saveDebounceTask: Task<Void, Never>?
    private var dirtyLogIDs: Set<String> = []
    private var thumbnailCache: [String: NSImage] = [:]

    public init(store: BakeLogStore = .default) {
        self.store = store
        refreshLogs()
    }

    public func refreshLogs() {
        do {
            logs = try store.loadLogs()
            storeError = nil
        } catch {
            logs = []
            storeError = "Couldn't load Baker's Logs: \(error.localizedDescription)"
        }
    }

    // MARK: - Queries

    public func logs(forRecipeID recipeID: String) -> [BakeLogEntry] {
        logs.filter { $0.recipeID == recipeID }
    }

    public func latestLog(forRecipeID recipeID: String) -> BakeLogEntry? {
        logs(forRecipeID: recipeID).first
    }

    public var filteredLogs: [BakeLogEntry] {
        if selectedRecipeFilterID == Self.allRecipesFilterID {
            return logs
        }
        return logs(forRecipeID: selectedRecipeFilterID)
    }

    public var selectedLog: BakeLogEntry? {
        if let id = selectedLogID, let match = logs.first(where: { $0.id == id }) {
            return match
        }
        return filteredLogs.first
    }

    public func previousLog(for log: BakeLogEntry) -> BakeLogEntry? {
        store.previousLog(before: log, in: logs)
    }

    // MARK: - Sheet Presentation & Log Creation

    public func openBrowser(forRecipeID recipeID: String? = nil, selectingLogID logID: String? = nil) {
        flushPendingSaves()
        showUnsavedRecipePrompt = false
        if let recipeID, !recipeID.isEmpty {
            let matching = logs(forRecipeID: recipeID)
            selectedRecipeFilterID = matching.isEmpty ? Self.allRecipesFilterID : recipeID
        } else {
            selectedRecipeFilterID = Self.allRecipesFilterID
        }

        if let logID, logs.contains(where: { $0.id == logID }) {
            selectedLogID = logID
        } else if let recipeID, let latest = latestLog(forRecipeID: recipeID) {
            selectedLogID = latest.id
        } else {
            selectedLogID = filteredLogs.first?.id
        }
        isSheetPresented = true
    }

    /// Starts a new bake log tied to the active workspace recipe, or prompts to save an unsaved formula first.
    public func startNewLogFromWorkspace(recipeVM: RecipeViewModel) {
        flushPendingSaves()
        if let activeSaved = recipeVM.activeSavedRecipe {
            showUnsavedRecipePrompt = false
            // Snapshot the live calculator state so any pre-bake tweaks currently on screen are captured
            let liveSnapshot = BakedRecipeSnapshot(
                recipeName: recipeVM.recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    ? activeSaved.name
                    : recipeVM.recipeName,
                input: recipeVM.currentInput,
                loafCount: recipeVM.loafCount,
                bakerNotes: recipeVM.bakerNotes,
                bakingContext: recipeVM.bakingContext
            )
            _ = createAndSelectLog(recipeID: activeSaved.id, snapshot: liveSnapshot)
            isSheetPresented = true
        } else {
            let trimmed = recipeVM.recipeName.trimmingCharacters(in: .whitespacesAndNewlines)
            unsavedRecipeNameDraft = (trimmed.isEmpty || trimmed == "Untitled Bread Formula") ? "" : trimmed
            showUnsavedRecipePrompt = true
            isSheetPresented = true
        }
    }

    /// Saves the unsaved workspace formula as a new `RecipePreset` and immediately creates Bake #1 for it.
    @discardableResult
    public func saveUnsavedFormulaAndCreateLog(recipeVM: RecipeViewModel) -> BakeLogEntry? {
        let trimmed = unsavedRecipeNameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = trimmed.isEmpty ? "My Bread Formula" : trimmed
        guard recipeVM.saveCurrentRecipe(name: finalName) else {
            storeError = recipeVM.recipeStoreError ?? "Could not save recipe."
            return nil
        }
        guard let saved = recipeVM.activeSavedRecipe else { return nil }
        showUnsavedRecipePrompt = false
        let snapshot = BakedRecipeSnapshot(
            recipeName: saved.name,
            subtitle: saved.subtitle,
            input: saved.input,
            loafCount: saved.loafCount,
            bakerNotes: saved.notes,
            bakingContext: recipeVM.bakingContext
        )
        return createAndSelectLog(recipeID: saved.id, snapshot: snapshot)
    }

    /// Creates a new bake log directly from a saved `RecipePreset`.
    @discardableResult
    public func createNewLog(for preset: RecipePreset, kitchenContext: BakingContext) -> BakeLogEntry? {
        flushPendingSaves()
        showUnsavedRecipePrompt = false
        let snapshot = BakedRecipeSnapshot(preset: preset, kitchenContext: kitchenContext)
        let created = createAndSelectLog(recipeID: preset.id, snapshot: snapshot)
        isSheetPresented = true
        return created
    }

    private func createAndSelectLog(recipeID: String, snapshot: BakedRecipeSnapshot) -> BakeLogEntry? {
        let nextNum = store.nextBakeNumber(forRecipeID: recipeID, in: logs)
        // Automatically link lineage either to the preceding bake of this recipe OR to a parent bake log
        // whose coaching session branched this recipe iteration!
        let resolvedParentID: String? = {
            if let priorSameRecipe = latestLog(forRecipeID: recipeID) {
                return priorSameRecipe.id
            }
            return logs.first(where: {
                $0.coaching?.commitOutcome?.kind == .savedNewIteration
                    && $0.coaching?.commitOutcome?.targetRecipeID == recipeID
            })?.id
        }()

        let entry = BakeLogEntry(
            recipeID: recipeID,
            parentLogID: resolvedParentID,
            bakeNumber: nextNum,
            bakedAt: Date(),
            recipeSnapshot: snapshot
        )

        do {
            logs = try store.upsert(entry)
            selectedRecipeFilterID = recipeID
            selectedLogID = entry.id
            storeError = nil
            return entry
        } catch {
            storeError = "Couldn't create bake log: \(error.localizedDescription)"
            return nil
        }
    }

    // MARK: - Live Editing & Debounced Persistence

    public func updateLog(id: String, immediateSave: Bool = false, _ mutate: (inout BakeLogEntry) -> Void) {
        guard let idx = logs.firstIndex(where: { $0.id == id }) else { return }
        var copy = logs[idx]
        mutate(&copy)
        copy.updatedAt = Date()
        logs[idx] = copy
        dirtyLogIDs.insert(id)

        if immediateSave {
            flushPendingSaves()
        } else {
            scheduleDebouncedSave()
        }
    }

    private func scheduleDebouncedSave() {
        saveDebounceTask?.cancel()
        saveDebounceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self?.flushPendingSaves()
        }
    }

    public func flushPendingSaves() {
        saveDebounceTask?.cancel()
        saveDebounceTask = nil
        guard !dirtyLogIDs.isEmpty else { return }
        dirtyLogIDs.removeAll()
        do {
            try store.saveLogs(logs)
            logs = (try? store.loadLogs()) ?? logs
            storeError = nil
        } catch {
            storeError = "Couldn't save Baker's Log changes: \(error.localizedDescription)"
        }
    }

    // MARK: - Timeline Stages Management

    public func addStage(to logID: String) {
        updateLog(id: logID, immediateSave: true) { log in
            log.stages.append(BakeStageLogEntry(phase: "Additional Phase"))
        }
    }

    public func removeStage(stageID: String, from logID: String) {
        updateLog(id: logID, immediateSave: true) { log in
            guard log.stages.count > 1 else { return }
            log.stages.removeAll { $0.id == stageID }
        }
    }

    // MARK: - Photo Attachments

    public func nsImage(for attachment: BakePhotoAttachment) -> NSImage? {
        if let cached = thumbnailCache[attachment.id] {
            return cached
        }
        guard let data = store.loadPhotoData(for: attachment),
              let image = NSImage(data: data) else {
            return nil
        }
        thumbnailCache[attachment.id] = image
        return image
    }

    public func presentPhotoPicker(for logID: String, defaultKind: BakePhotoKind = .crumbCrossSection) {
        guard let log = logs.first(where: { $0.id == logID }) else { return }
        let remaining = BakePhotoAttachment.maxPhotosPerLog - log.photos.count
        guard remaining > 0 else {
            storeError = BakeLogStoreError.photoLimitReached(BakePhotoAttachment.maxPhotosPerLog).localizedDescription
            return
        }

        let panel = NSOpenPanel()
        panel.title = "Attach Loaf or Crumb Photos"
        panel.prompt = "Attach"
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = remaining > 1
        panel.canChooseDirectories = false

        if panel.runModal() == .OK {
            importPhotos(from: Array(panel.urls.prefix(remaining)), defaultKind: defaultKind, for: logID)
        }
    }

    public func importPhotos(
        from urls: [URL],
        defaultKind: BakePhotoKind = .crumbCrossSection,
        for logID: String
    ) {
        guard !urls.isEmpty, let idx = logs.firstIndex(where: { $0.id == logID }) else { return }
        let existingCount = logs[idx].photos.count
        let remaining = BakePhotoAttachment.maxPhotosPerLog - existingCount
        guard remaining > 0 else {
            storeError = BakeLogStoreError.photoLimitReached(BakePhotoAttachment.maxPhotosPerLog).localizedDescription
            return
        }

        var added: [BakePhotoAttachment] = []
        for (offset, url) in urls.prefix(remaining).enumerated() {
            // Auto-assign intuitive photo kind across multi-photo drops (Crumb -> Crust/Ear -> Whole Loaf -> Dough)
            let autoKind: BakePhotoKind = {
                if offset == 0 && existingCount == 0 { return defaultKind }
                let all = BakePhotoKind.allCases
                let used = Set((logs[idx].photos + added).map(\.kind))
                return all.first(where: { !used.contains($0) }) ?? defaultKind
            }()

            let didAccess = url.startAccessingSecurityScopedResource()
            defer {
                if didAccess { url.stopAccessingSecurityScopedResource() }
            }

            do {
                let attachment = try store.importPhoto(from: url, forLogID: logID, kind: autoKind)
                added.append(attachment)
            } catch {
                storeError = error.localizedDescription
            }
        }

        guard !added.isEmpty else { return }
        updateLog(id: logID, immediateSave: true) { log in
            log.photos.append(contentsOf: added)
        }
    }

    public func removePhoto(_ photo: BakePhotoAttachment, from logID: String) {
        thumbnailCache.removeValue(forKey: photo.id)
        if previewPhoto?.id == photo.id {
            previewPhoto = nil
        }
        store.deletePhotoFile(photo)
        updateLog(id: logID, immediateSave: true) { log in
            log.photos.removeAll { $0.id == photo.id }
        }
    }

    // MARK: - Coaching Persistence & Deletion

    public func saveCoachingRecord(_ record: BakeCoachingRecord, forLogID logID: String) {
        updateLog(id: logID, immediateSave: true) { log in
            log.coaching = record
        }
    }

    public func deleteLog(id: String) {
        flushPendingSaves()
        if let log = logs.first(where: { $0.id == id }) {
            for p in log.photos {
                thumbnailCache.removeValue(forKey: p.id)
            }
        }
        do {
            logs = try store.delete(id: id)
            if selectedLogID == id {
                selectedLogID = filteredLogs.first?.id
            }
            storeError = nil
        } catch {
            storeError = "Couldn't delete bake log: \(error.localizedDescription)"
        }
    }

    public func copyMarkdown(for log: BakeLogEntry) {
        flushPendingSaves()
        let md = store.exportMarkdown(for: log.normalized())
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(md, forType: .string)
        copiedConfirmationLogID = log.id
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2))
            if self?.copiedConfirmationLogID == log.id {
                self?.copiedConfirmationLogID = nil
            }
        }
    }
}
