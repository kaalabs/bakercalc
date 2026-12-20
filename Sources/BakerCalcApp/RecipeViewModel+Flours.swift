import Foundation
import BakerCalcCore

extension RecipeViewModel {

    // MARK: - Flour Database CRUD

    /// Resolves a flour by ID from the live database, if still present.
    public func flour(withID id: String) -> FlourProfile? {
        flourDatabase.first { $0.id == id }
    }

    /// Refreshes any `RecipeFlourComponent` snapshots against live database entries (falling back to snapshot if deleted).
    public func resolvedFlourComponents(_ components: [RecipeFlourComponent]) -> [RecipeFlourComponent] {
        components.map { item in
            if let live = flour(withID: item.flourID) {
                var updated = item
                updated.snapshot = live
                return updated
            }
            return item
        }
    }

    /// Inserts a new flour or updates an existing flour in the database, persisting to disk
    /// and immediately syncing any matching flour currently used in the active recipe.
    @discardableResult
    public func saveFlour(_ flour: FlourProfile) -> Bool {
        let clean = flour.normalized()
        guard !clean.brand.isEmpty, !clean.name.isEmpty else {
            flourStoreError = "Brand and flour name are required."
            return false
        }

        do {
            flourDatabase = try flourStore.upsert(clean)
            flourStoreError = nil
            syncActiveRecipeFloursWithDatabase()
            return true
        } catch {
            flourStoreError = "Couldn't save flour: \(error.localizedDescription)"
            return false
        }
    }

    /// Creates a custom editable duplicate of an existing flour and returns the new flour's ID.
    @discardableResult
    public func duplicateFlour(id: String) -> String? {
        guard let existing = flour(withID: id) else { return nil }
        var copy = existing
        copy.id = UUID().uuidString
        copy.name = "\(existing.name) (Copy)"
        copy.isBuiltIn = false
        copy.updatedAt = Date()
        return saveFlour(copy) ? copy.id : nil
    }

    /// Deletes a flour from the database (both built-in and custom flours can be deleted).
    /// Recipes referencing this flour keep their embedded snapshot so saved formulas never break.
    @discardableResult
    public func deleteFlour(id: String) -> Bool {
        do {
            flourDatabase = try flourStore.delete(id: id)
            flourStoreError = nil
            if selectedFlourIDInBrowser == id {
                selectedFlourIDInBrowser = flourDatabase.first?.id
            }
            return true
        } catch {
            flourStoreError = "Couldn't delete flour: \(error.localizedDescription)"
            return false
        }
    }

    /// Restores missing built-in European flours (or resets all built-ins when `overwriteModified` is true).
    @discardableResult
    public func restoreBuiltInFlours(overwriteModified: Bool = false) -> Bool {
        do {
            flourDatabase = try flourStore.restoreBuiltInFlours(overwriteModifiedBuiltIns: overwriteModified)
            flourStoreError = nil
            syncActiveRecipeFloursWithDatabase()
            return true
        } catch {
            flourStoreError = "Couldn't restore European flour catalog: \(error.localizedDescription)"
            return false
        }
    }

    /// Scans the flour database for semantic duplicates (e.g. reversed word order or duplicate imports).
    public func scanForDuplicateFlours() -> [(keep: FlourProfile, duplicate: FlourProfile)] {
        FlourWebSearchPromptBuilder.findDuplicateFlours(in: flourDatabase)
    }

    /// Removes the specified duplicate flour entries, remapping any active recipe blend reference
    /// to the kept flour so active formulas stay intact.
    @discardableResult
    public func removeDuplicateFlours(_ pairs: [(keep: FlourProfile, duplicate: FlourProfile)]) -> Int {
        guard !pairs.isEmpty else { return 0 }
        let dupIDs = Set(pairs.map(\.duplicate.id))
        let remap = Dictionary(uniqueKeysWithValues: pairs.map { ($0.duplicate.id, $0.keep) })

        let cleaned = flourDatabase.filter { !dupIDs.contains($0.id) }
        do {
            try flourStore.saveFlours(cleaned)
            flourDatabase = cleaned
            flourStoreError = nil

            // Remap any active recipe flour pointing to a removed duplicate
            if !bakingContext.flourBlend.isEmpty {
                var updated = bakingContext
                updated.flourBlend = updated.flourBlend.map { item in
                    if let replacement = remap[item.flourID] {
                        return RecipeFlourComponent(id: item.id, flourID: replacement.id, percentage: item.percentage, snapshot: replacement)
                    }
                    return item
                }
                bakingContext = updated
            }
            if let sel = selectedFlourIDInBrowser, let replacement = remap[sel] {
                selectedFlourIDInBrowser = replacement.id
            }
            return pairs.count
        } catch {
            flourStoreError = "Couldn't clean up duplicate flours: \(error.localizedDescription)"
            return 0
        }
    }

    /// Syncs the active recipe's selected flour snapshots with the latest properties from `flourDatabase`.
    public func syncActiveRecipeFloursWithDatabase() {
        guard !bakingContext.flourBlend.isEmpty else { return }
        let synced = resolvedFlourComponents(bakingContext.flourBlend)
        if synced != bakingContext.flourBlend {
            var updated = bakingContext
            updated.flourBlend = synced
            bakingContext = updated
        }
    }

    // MARK: - Active Recipe Flour Blend Management

    /// True if the flour is currently part of the active recipe's flour blend.
    public func isFlourUsedInRecipe(_ flourID: String) -> Bool {
        bakingContext.flourBlend.contains { $0.flourID == flourID }
    }

    /// Replaces the recipe's flour selection with 100% of the chosen flour.
    public func setSingleRecipeFlour(_ flour: FlourProfile) {
        var updated = bakingContext
        updated.flourBlend = [RecipeFlourComponent(flour: flour, percentage: 100)]
        bakingContext = updated
    }

    /// Adds a flour to the active recipe's flour blend, smartly balancing percentages toward 100%.
    public func addFlourToRecipe(_ flour: FlourProfile, percentage: Double? = nil) {
        var blend = bakingContext.flourBlend

        // Avoid duplicate entry of the exact same flour
        if blend.contains(where: { $0.flourID == flour.id }) {
            return
        }

        if let explicitPct = percentage, explicitPct > 0 {
            blend.append(RecipeFlourComponent(flour: flour, percentage: explicitPct))
        } else if blend.isEmpty {
            blend.append(RecipeFlourComponent(flour: flour, percentage: 100))
        } else {
            let currentSum = blend.reduce(0.0) { $0 + $1.percentage }
            if currentSum < 99.95 {
                let remainder = max(5.0, (100.0 - currentSum).rounded())
                blend.append(RecipeFlourComponent(flour: flour, percentage: remainder))
            } else {
                // Carve 20% (or half of the largest flour if smaller) from the largest component so total stays 100%
                if let maxIdx = blend.indices.max(by: { blend[$0].percentage < blend[$1].percentage }) {
                    let maxPct = blend[maxIdx].percentage
                    let share = maxPct > 25 ? 20.0 : max(5.0, (maxPct / 2.0).rounded())
                    blend[maxIdx].percentage = max(1.0, maxPct - share)
                    blend.append(RecipeFlourComponent(flour: flour, percentage: share))
                } else {
                    blend.append(RecipeFlourComponent(flour: flour, percentage: 20))
                }
            }
        }

        var updated = bakingContext
        updated.flourBlend = blend
        bakingContext = updated
    }

    /// Updates a flour component's percentage share in the recipe blend.
    public func updateRecipeFlourPercentage(componentID: String, percentage: Double) {
        let clamped = max(0, min(100, percentage))
        var blend = bakingContext.flourBlend
        guard let idx = blend.firstIndex(where: { $0.id == componentID }) else { return }
        blend[idx].percentage = clamped
        var updated = bakingContext
        updated.flourBlend = blend
        bakingContext = updated
    }

    /// Removes a flour component from the active recipe's flour blend.
    public func removeRecipeFlour(componentID: String) {
        var blend = bakingContext.flourBlend
        blend.removeAll { $0.id == componentID }
        // If exactly one flour remains, automatically snap it back to 100% for convenience
        if blend.count == 1 {
            blend[0].percentage = 100
        }
        var updated = bakingContext
        updated.flourBlend = blend
        bakingContext = updated
    }

    /// Scales all selected flour percentages proportionally so they sum cleanly to 100%.
    public func normalizeFlourBlendTo100() {
        var blend = bakingContext.flourBlend
        guard !blend.isEmpty else { return }
        let sum = blend.reduce(0.0) { $0 + $1.percentage }
        guard sum > 0.0001 else {
            let equal = (100.0 / Double(blend.count)).rounded()
            for i in blend.indices {
                blend[i].percentage = equal
            }
            if let last = blend.indices.last {
                let prior = blend.dropLast().reduce(0.0) { $0 + $1.percentage }
                blend[last].percentage = max(0, 100.0 - prior)
            }
            var updated = bakingContext
            updated.flourBlend = blend
            bakingContext = updated
            return
        }

        var running = 0.0
        for i in blend.indices {
            if i == blend.index(before: blend.endIndex) {
                blend[i].percentage = max(0, ((100.0 - running) * 10).rounded() / 10)
            } else {
                let scaled = ((blend[i].percentage / sum) * 100.0 * 10).rounded() / 10
                blend[i].percentage = scaled
                running += scaled
            }
        }

        var updated = bakingContext
        updated.flourBlend = blend
        bakingContext = updated
    }

    /// Applies a quick two-flour split (e.g. 85% / 15%) when exactly two flours are selected.
    public func applyTwoFlourSplit(primaryPercent: Double) {
        var blend = bakingContext.flourBlend
        guard blend.count == 2 else { return }
        let p1 = max(1, min(99, primaryPercent))
        blend[0].percentage = p1
        blend[1].percentage = 100.0 - p1
        var updated = bakingContext
        updated.flourBlend = blend
        bakingContext = updated
    }

    /// Clears all selected database flours from the active recipe.
    public func clearRecipeFlours() {
        var updated = bakingContext
        updated.flourBlend = []
        bakingContext = updated
    }

    /// Opens the Flour Database browser sheet, optionally pre-selecting a specific flour.
    public func openFlourDatabase(selecting flourID: String? = nil) {
        if let flourID {
            selectedFlourIDInBrowser = flourID
        } else if selectedFlourIDInBrowser == nil {
            selectedFlourIDInBrowser = bakingContext.flourBlend.first?.flourID ?? flourDatabase.first?.id
        }
        isFlourDatabaseSheetPresented = true
    }

    /// Opens the Flour Database and launches the AI-Assisted Flour Web Search sheet, optionally pre-filled with a query.
    public func openFlourWebSearch(prefillQuery: String? = nil) {
        if let prefillQuery {
            let trimmed = prefillQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                flourUI.webSearchQuery = trimmed
            }
        }
        flourUI.webSearchError = nil
        if isFlourDatabaseSheetPresented {
            flourUI.isWebSearchSheetPresented = true
        } else {
            openFlourDatabase()
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(160))
                self?.flourUI.isWebSearchSheetPresented = true
            }
        }
    }
}
