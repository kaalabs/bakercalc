import Foundation
import BakerCalcCore

/// `@MainActor` gateway connecting `AgentToolDispatcher` directly to the live `RecipeViewModel`,
/// `FlourDatabaseStore`, `SavedRecipeStore`, `AgentMemoryStore`, and `AgentActionUndoJournal`.
@MainActor
public final class LiveAgentWorkspaceGateway: AgentWorkspaceGateway {
    private let recipeVM: RecipeViewModel
    private let memoryStore: AgentMemoryStore
    private let bakeLogStore: BakeLogStore
    private let undoJournal: AgentActionUndoJournal
    private let onMemoriesChanged: @MainActor ([AgentMemoryItem]) -> Void

    public init(
        recipeVM: RecipeViewModel,
        memoryStore: AgentMemoryStore,
        bakeLogStore: BakeLogStore = .default,
        undoJournal: AgentActionUndoJournal,
        onMemoriesChanged: @escaping @MainActor ([AgentMemoryItem]) -> Void
    ) {
        self.recipeVM = recipeVM
        self.memoryStore = memoryStore
        self.bakeLogStore = bakeLogStore
        self.undoJournal = undoJournal
        self.onMemoriesChanged = onMemoriesChanged
    }

    // MARK: - Flour Database

    public func allFlours() async -> [FlourProfile] {
        recipeVM.flourDatabase
    }

    public func createFlour(_ flour: FlourProfile, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile> {
        let prevFlours = recipeVM.flourDatabase
        let prevBlend = recipeVM.bakingContext.flourBlend
        var clean = flour.normalized()
        clean.updatedAt = Date()
        guard recipeVM.saveFlour(clean) else {
            throw agentError(recipeVM.flourStoreError ?? "Failed to save flour.")
        }
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Added flour \(clean.fullLabel)") { [weak recipeVM] in
            try recipeVM?.restoreFloursSnapshot(prevFlours, activeBlend: prevBlend)
        }
        return AgentMutationOutcome(value: clean, summary: "Added flour \(clean.fullLabel)", undoToken: token)
    }

    public func updateFlour(id: String, patch: AgentFlourPatch, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile> {
        guard let existing = recipeVM.flour(withID: id) else {
            throw agentError("Flour not found: \(id)")
        }
        let prevFlours = recipeVM.flourDatabase
        let prevBlend = recipeVM.bakingContext.flourBlend
        let updated = AgentPatchApplier.apply(patch, to: existing)
        guard recipeVM.saveFlour(updated) else {
            throw agentError(recipeVM.flourStoreError ?? "Failed to update flour.")
        }
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Updated flour \(updated.fullLabel)") { [weak recipeVM] in
            try recipeVM?.restoreFloursSnapshot(prevFlours, activeBlend: prevBlend)
        }
        return AgentMutationOutcome(value: updated, summary: "Updated flour \(updated.fullLabel)", undoToken: token)
    }

    public func duplicateFlour(id: String, newName: String?, turnGroupID: String) async throws -> AgentMutationOutcome<FlourProfile> {
        guard let existing = recipeVM.flour(withID: id) else {
            throw agentError("Flour not found: \(id)")
        }
        let prevFlours = recipeVM.flourDatabase
        let prevBlend = recipeVM.bakingContext.flourBlend
        var copy = existing
        copy.id = UUID().uuidString
        copy.name = (newName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? newName! : "\(existing.name) (Copy)"
        copy.isBuiltIn = false
        copy.updatedAt = Date()
        guard recipeVM.saveFlour(copy) else {
            throw agentError(recipeVM.flourStoreError ?? "Failed to duplicate flour.")
        }
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Duplicated flour \(copy.fullLabel)") { [weak recipeVM] in
            try recipeVM?.restoreFloursSnapshot(prevFlours, activeBlend: prevBlend)
        }
        return AgentMutationOutcome(value: copy, summary: "Duplicated flour as \(copy.fullLabel)", undoToken: token)
    }

    public func deleteFlour(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let existing = recipeVM.flour(withID: id) else {
            throw agentError("Flour not found: \(id)")
        }
        let prevFlours = recipeVM.flourDatabase
        let prevBlend = recipeVM.bakingContext.flourBlend
        guard recipeVM.deleteFlour(id: id) else {
            throw agentError(recipeVM.flourStoreError ?? "Failed to delete flour.")
        }
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Deleted flour \(existing.fullLabel)") { [weak recipeVM] in
            try recipeVM?.restoreFloursSnapshot(prevFlours, activeBlend: prevBlend)
        }
        return AgentMutationOutcome(value: existing.fullLabel, summary: "Deleted flour \(existing.fullLabel)", undoToken: token)
    }

    public func mergeDuplicateFlours(keepID: String, removeID: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let keep = recipeVM.flour(withID: keepID),
              let remove = recipeVM.flour(withID: removeID) else {
            throw agentError("Could not find both keep_id and remove_id in Flour Database.")
        }
        let prevFlours = recipeVM.flourDatabase
        let prevBlend = recipeVM.bakingContext.flourBlend
        let prevRecipes = recipeVM.savedRecipes
        let prevActiveID = recipeVM.activeRecipeID

        _ = recipeVM.removeDuplicateFlours([(keep: keep, duplicate: remove)])

        // Also remap any saved recipes referencing `removeID`
        var remappedRecipes = recipeVM.savedRecipes
        var recipesChanged = false
        for i in remappedRecipes.indices {
            let r = remappedRecipes[i]
            if r.metadataDefaults.flourBlend.contains(where: { $0.flourID == removeID }) {
                recipesChanged = true
                var meta = r.metadataDefaults
                meta.flourBlend = meta.flourBlend.map { item in
                    item.flourID == removeID ? RecipeFlourComponent(id: item.id, flourID: keep.id, percentage: item.percentage, snapshot: keep) : item
                }
                remappedRecipes[i] = RecipePreset(id: r.id, name: r.name, subtitle: r.subtitle, notes: r.notes, input: r.input, loafCount: r.loafCount, metadataDefaults: meta, isBuiltIn: false, savedAt: r.savedAt)
            }
        }
        if recipesChanged {
            try recipeVM.persistAndReplaceSavedRecipes(remappedRecipes)
        }

        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Merged \(remove.fullLabel) → \(keep.fullLabel)") { [weak recipeVM] in
            try recipeVM?.restoreFloursSnapshot(prevFlours, activeBlend: prevBlend)
            try recipeVM?.persistAndReplaceSavedRecipes(prevRecipes, activeID: prevActiveID, preserveActiveID: false)
        }
        return AgentMutationOutcome(value: keep.fullLabel, summary: "Merged \(remove.fullLabel) into \(keep.fullLabel)", undoToken: token)
    }

    public func restoreBuiltInFlours(overwriteModified: Bool, turnGroupID: String) async throws -> AgentMutationOutcome<Int> {
        let prevFlours = recipeVM.flourDatabase
        let prevBlend = recipeVM.bakingContext.flourBlend
        let beforeCount = prevFlours.count
        guard recipeVM.restoreBuiltInFlours(overwriteModified: overwriteModified) else {
            throw agentError(recipeVM.flourStoreError ?? "Failed to restore built-in flours.")
        }
        let added = max(0, recipeVM.flourDatabase.count - beforeCount)
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Restored built-in catalog flours") { [weak recipeVM] in
            try recipeVM?.restoreFloursSnapshot(prevFlours, activeBlend: prevBlend)
        }
        return AgentMutationOutcome(value: recipeVM.flourDatabase.count, summary: "Restored built-in flours (+\(added) entries)", undoToken: token)
    }

    // MARK: - Recipes Database & Active Workspace

    public func allRecipes() async -> [RecipePreset] {
        recipeVM.savedRecipes
    }

    public func createRecipe(patch: AgentRecipePatch, loadIntoWorkspace: Bool, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        let prevRecipes = recipeVM.savedRecipes
        let prevActiveID = recipeVM.activeRecipeID
        let prevName = recipeVM.recipeName
        let prevSnapshot = recipeVM.takeSnapshot()

        let created = AgentPatchApplier.makeNewRecipe(from: patch, flours: recipeVM.flourDatabase)
        _ = try recipeVM.upsertSavedRecipeFromAgent(created)
        if loadIntoWorkspace {
            recipeVM.applyPreset(created)
        }

        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Created recipe \"\(created.name)\"") { [weak recipeVM] in
            try recipeVM?.persistAndReplaceSavedRecipes(prevRecipes, activeID: prevActiveID, preserveActiveID: false)
            if loadIntoWorkspace {
                recipeVM?.restoreActiveRecipeIdentity(name: prevName, activeID: prevActiveID, snapshot: prevSnapshot)
            }
        }
        return AgentMutationOutcome(value: created, summary: "Created recipe \"\(created.name)\"", undoToken: token)
    }

    public func updateRecipe(id: String, patch: AgentRecipePatch, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        guard let existing = recipeVM.savedRecipes.first(where: { $0.id == id }) else {
            throw agentError("Saved recipe not found: \(id)")
        }
        let prevRecipes = recipeVM.savedRecipes
        let prevActiveID = recipeVM.activeRecipeID
        let prevName = recipeVM.recipeName
        let prevSnapshot = recipeVM.takeSnapshot()
        let wasActive = (recipeVM.activeRecipeID == id)

        let updated = AgentPatchApplier.apply(patch, to: existing, flours: recipeVM.flourDatabase)
        _ = try recipeVM.upsertSavedRecipeFromAgent(updated)

        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Updated recipe \"\(updated.name)\"") { [weak recipeVM] in
            try recipeVM?.persistAndReplaceSavedRecipes(prevRecipes, activeID: prevActiveID, preserveActiveID: false)
            if wasActive {
                recipeVM?.restoreActiveRecipeIdentity(name: prevName, activeID: prevActiveID, snapshot: prevSnapshot)
            }
        }
        return AgentMutationOutcome(value: updated, summary: "Updated recipe \"\(updated.name)\"", undoToken: token)
    }

    public func duplicateRecipe(id: String, newName: String?, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        guard let existing = recipeVM.savedRecipes.first(where: { $0.id == id }) else {
            throw agentError("Saved recipe not found: \(id)")
        }
        let prevRecipes = recipeVM.savedRecipes
        let prevActiveID = recipeVM.activeRecipeID
        let copyName = (newName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) ? newName! : "\(existing.name) Copy"
        let copy = RecipePreset(
            id: UUID().uuidString,
            name: copyName,
            subtitle: existing.subtitle,
            notes: existing.notes,
            input: existing.input,
            loafCount: existing.loafCount,
            metadataDefaults: existing.metadataDefaults,
            isBuiltIn: false,
            savedAt: Date()
        )
        _ = try recipeVM.upsertSavedRecipeFromAgent(copy)

        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Duplicated recipe \"\(copy.name)\"") { [weak recipeVM] in
            try recipeVM?.persistAndReplaceSavedRecipes(prevRecipes, activeID: prevActiveID, preserveActiveID: false)
        }
        return AgentMutationOutcome(value: copy, summary: "Duplicated recipe as \"\(copy.name)\"", undoToken: token)
    }

    public func deleteRecipe(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        guard let existing = recipeVM.savedRecipes.first(where: { $0.id == id }) else {
            throw agentError("Saved recipe not found: \(id)")
        }
        let prevRecipes = recipeVM.savedRecipes
        let prevActiveID = recipeVM.activeRecipeID
        guard recipeVM.deleteSavedRecipe(id: id) else {
            throw agentError(recipeVM.recipeStoreError ?? "Failed to delete saved recipe.")
        }
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Deleted recipe \"\(existing.name)\"") { [weak recipeVM] in
            try recipeVM?.persistAndReplaceSavedRecipes(prevRecipes, activeID: prevActiveID, preserveActiveID: false)
        }
        return AgentMutationOutcome(value: existing.name, summary: "Deleted recipe \"\(existing.name)\"", undoToken: token)
    }

    public func activeWorkspace() async -> ActiveWorkspaceState {
        ActiveWorkspaceState(
            activeRecipeID: recipeVM.activeRecipeID,
            recipeName: recipeVM.recipeName,
            bakerNotes: recipeVM.bakerNotes,
            loafCount: recipeVM.loafCount,
            input: recipeVM.currentInput,
            solved: recipeVM.solved,
            bakingContext: recipeVM.bakingContext,
            kitchenProfile: RecipeViewModel.loadSavedKitchenProfile()
        )
    }

    public func loadRecipeIntoWorkspace(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<RecipePreset> {
        guard let recipe = recipeVM.savedRecipes.first(where: { $0.id == id }) else {
            throw agentError("Saved recipe not found: \(id)")
        }
        let prevName = recipeVM.recipeName
        let prevActiveID = recipeVM.activeRecipeID
        let prevSnapshot = recipeVM.takeSnapshot()

        recipeVM.applyPreset(recipe)
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Loaded \"\(recipe.name)\"") { [weak recipeVM] in
            recipeVM?.restoreActiveRecipeIdentity(name: prevName, activeID: prevActiveID, snapshot: prevSnapshot)
        }
        return AgentMutationOutcome(value: recipe, summary: "Loaded \"\(recipe.name)\" into calculator", undoToken: token)
    }

    public func updateActiveWorkspace(patch: AgentRecipePatch, turnGroupID: String) async throws -> AgentMutationOutcome<ActiveWorkspaceState> {
        let prevName = recipeVM.recipeName
        let prevActiveID = recipeVM.activeRecipeID
        let prevSnapshot = recipeVM.takeSnapshot()

        recipeVM.applyAgentWorkspacePatch(patch)
        let updatedState = await activeWorkspace()

        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Edited active formula \"\(updatedState.recipeName)\"") { [weak recipeVM] in
            recipeVM?.restoreActiveRecipeIdentity(name: prevName, activeID: prevActiveID, snapshot: prevSnapshot)
        }
        return AgentMutationOutcome(value: updatedState, summary: "Updated active formula \"\(updatedState.recipeName)\"", undoToken: token)
    }

    public func updateKitchenProfile(
        ambientTempC: String?,
        coldRetardTempC: String?,
        proofingVessel: String?,
        bakingSetup: String?,
        turnGroupID: String
    ) async throws -> AgentMutationOutcome<KitchenEnvironmentProfile> {
        let prevProfile = RecipeViewModel.loadKitchenDefaultsProfile()
        let prevContext = recipeVM.bakingContext

        let updated = recipeVM.updateKitchenProfileFromAgent(
            ambientTempC: ambientTempC,
            coldRetardTempC: coldRetardTempC,
            proofingVessel: proofingVessel,
            bakingSetup: bakingSetup
        )

        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Updated kitchen defaults") { [weak recipeVM] in
            recipeVM?.restoreKitchenProfileSnapshot(prevProfile, context: prevContext)
        }
        return AgentMutationOutcome(value: updated, summary: "Updated saved kitchen defaults", undoToken: token)
    }

    // MARK: - Baker's Logs

    public func allBakeLogs() async -> [BakeLogEntry] {
        (try? bakeLogStore.loadLogs()) ?? []
    }

    // MARK: - Persistent Memory

    public func allMemories() async -> [AgentMemoryItem] {
        (try? memoryStore.loadMemories()) ?? []
    }

    public func saveMemory(_ item: AgentMemoryItem, turnGroupID: String) async throws -> AgentMutationOutcome<AgentMemoryItem> {
        let prevMemories = (try? memoryStore.loadMemories()) ?? []
        let clean = item.normalized()
        let updatedList = try memoryStore.upsert(clean)
        onMemoriesChanged(updatedList)

        let store = memoryStore
        let notify = onMemoriesChanged
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Saved memory \"\(clean.title)\"") {
            try store.saveMemories(prevMemories)
            notify(prevMemories)
        }
        return AgentMutationOutcome(value: clean, summary: "Saved memory: \(clean.title)", undoToken: token)
    }

    public func updateMemory(
        id: String,
        title: String?,
        content: String?,
        category: AgentMemoryCategory?,
        tags: [String]?,
        linkedRecipeIDs: [String]?,
        linkedFlourIDs: [String]?,
        importance: Int?,
        confidence: Double?,
        isPinned: Bool?,
        supersedeOldID: String?,
        turnGroupID: String
    ) async throws -> AgentMutationOutcome<AgentMemoryItem> {
        let prevMemories = (try? memoryStore.loadMemories()) ?? []
        guard var existing = prevMemories.first(where: { $0.id == id }) else {
            throw agentError("Memory not found: \(id)")
        }
        if let title, !title.isEmpty { existing.title = title }
        if let content, !content.isEmpty { existing.content = content }
        if let category { existing.category = category }
        if let tags { existing.tags = tags }
        if let linkedRecipeIDs { existing.linkedRecipeIDs = linkedRecipeIDs }
        if let linkedFlourIDs { existing.linkedFlourIDs = linkedFlourIDs }
        if let importance { existing.importance = importance }
        if let confidence { existing.confidence = confidence }
        if let isPinned { existing.isPinned = isPinned }
        existing.updatedAt = Date()

        var updatedList = try memoryStore.upsert(existing)
        if let oldID = supersedeOldID, !oldID.isEmpty, oldID != existing.id {
            updatedList = try memoryStore.supersede(oldID: oldID, withNewID: existing.id)
        }
        onMemoriesChanged(updatedList)

        let store = memoryStore
        let notify = onMemoriesChanged
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Updated memory \"\(existing.title)\"") {
            try store.saveMemories(prevMemories)
            notify(prevMemories)
        }
        return AgentMutationOutcome(value: existing, summary: "Updated memory: \(existing.title)", undoToken: token)
    }

    public func deleteMemory(id: String, turnGroupID: String) async throws -> AgentMutationOutcome<String> {
        let prevMemories = (try? memoryStore.loadMemories()) ?? []
        guard let existing = prevMemories.first(where: { $0.id == id }) else {
            throw agentError("Memory not found: \(id)")
        }
        let updatedList = try memoryStore.delete(id: id)
        onMemoriesChanged(updatedList)

        let store = memoryStore
        let notify = onMemoriesChanged
        let token = undoJournal.record(turnGroupID: turnGroupID, label: "Deleted memory \"\(existing.title)\"") {
            try store.saveMemories(prevMemories)
            notify(prevMemories)
        }
        return AgentMutationOutcome(value: existing.title, summary: "Deleted memory: \(existing.title)", undoToken: token)
    }

    public func recordMemoryAccess(ids: [String]) async {
        memoryStore.recordAccess(ids: ids)
    }

    private func agentError(_ message: String) -> NSError {
        NSError(domain: "BakerCalcAgent", code: 400, userInfo: [NSLocalizedDescriptionKey: message])
    }
}
