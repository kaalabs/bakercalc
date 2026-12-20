import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Saved Recipe Store & Serialization Tests")
struct SavedRecipeStoreTests {

    private func makeTempStoreURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-tests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("saved-recipes.json", isDirectory: false)
    }

    @Test("Loading from a nonexistent file returns an empty list")
    func loadMissingFileReturnsEmpty() throws {
        let url = makeTempStoreURL()
        let store = SavedRecipeStore(fileURL: url)
        let loaded = try store.loadRecipes()
        #expect(loaded.isEmpty)
    }

    @Test("Round-trip save and load preserves formula, notes, loaf count, and recipe metadata")
    func roundTripSaveAndLoad() throws {
        let url = makeTempStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = SavedRecipeStore(fileURL: url)
        let input = RecipeInput(
            inputBasis: .netMix,
            flourGrams: 850,
            waterGrams: 615,
            yeastPercent: 0.15,
            yeastType: .activeDry,
            levainGrams: 220,
            levainHydration: 65,
            saltPercent: 2.1
        )
        let fullContext = BakingContext(
            flourDescription: "80% high-extraction T85 / 20% spelt",
            waterTemperatureC: "30°C",
            levainState: "Ripe stiff levain (2.5x)",
            ambientTempC: "22°C",
            coldRetardTempC: "4°C",
            proofingVessel: "Oval cane banneton",
            bakingSetup: "Dutch oven 250°C",
            targetCrumb: "Custardy and open",
            targetCrust: "Dark caramelized blistered",
            flavorProfile: "Nutty mild tang",
            scheduleConstraints: "4.5h bulk, 15h cold retard",
            specificQuestions: "Should I lower water?"
        )

        let saved = RecipePreset.makeSaved(
            name: "Weekend T85 Spelt Batard",
            notes: "Autolyse 60 min, 4 coil folds every 35 min.",
            input: input,
            loafCount: 2,
            metadataDefaults: fullContext
        )

        let afterSave = try store.upsert(saved)
        #expect(afterSave.count == 1)

        let reloaded = try store.loadRecipes()
        #expect(reloaded.count == 1)
        let item = try #require(reloaded.first)

        #expect(item.id == saved.id)
        #expect(item.name == "Weekend T85 Spelt Batard")
        #expect(item.isBuiltIn == false)
        #expect(item.notes == "Autolyse 60 min, 4 coil folds every 35 min.")
        #expect(item.loafCount == 2)
        #expect(item.input == input)
        #expect(item.savedAt != nil)

        // Recipe-specific metadata preserved; home kitchen environment & transient question excluded
        #expect(item.metadataDefaults.flourDescription == "80% high-extraction T85 / 20% spelt")
        #expect(item.metadataDefaults.waterTemperatureC == "30°C")
        #expect(item.metadataDefaults.levainState == "Ripe stiff levain (2.5x)")
        #expect(item.metadataDefaults.targetCrumb == "Custardy and open")
        #expect(item.metadataDefaults.targetCrust == "Dark caramelized blistered")
        #expect(item.metadataDefaults.flavorProfile == "Nutty mild tang")
        #expect(item.metadataDefaults.scheduleConstraints == "4.5h bulk, 15h cold retard")
        #expect(item.metadataDefaults.ambientTempC.isEmpty)
        #expect(item.metadataDefaults.coldRetardTempC.isEmpty)
        #expect(item.metadataDefaults.proofingVessel.isEmpty)
        #expect(item.metadataDefaults.bakingSetup.isEmpty)
        #expect(item.metadataDefaults.specificQuestions.isEmpty)
    }

    @Test("Upsert inserts new recipes at top, updates existing in-place, and delete removes by ID")
    func upsertAndDeleteLifecycle() throws {
        let url = makeTempStoreURL()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let store = SavedRecipeStore(fileURL: url)
        let first = RecipePreset.makeSaved(
            id: "recipe-1",
            name: "First Loaf",
            notes: "",
            input: RecipeInput(flourGrams: 1000, waterPercent: 72, levainPercent: 20, saltPercent: 2)
        )
        let second = RecipePreset.makeSaved(
            id: "recipe-2",
            name: "Second Loaf",
            notes: "",
            input: RecipeInput(flourGrams: 500, waterPercent: 80, yeastPercent: 0.4, saltPercent: 2)
        )

        try store.upsert(first)
        let afterSecond = try store.upsert(second)
        #expect(afterSecond.map(\.id) == ["recipe-2", "recipe-1"])

        // Update first in-place -> keeps its position while updating fields
        let updatedFirst = RecipePreset.makeSaved(
            id: "recipe-1",
            name: "First Loaf (Revised)",
            notes: "Bumped hydration to 76%",
            input: RecipeInput(flourGrams: 1000, waterPercent: 76, levainPercent: 20, saltPercent: 2)
        )
        let afterUpdate = try store.upsert(updatedFirst)
        #expect(afterUpdate.map(\.id) == ["recipe-2", "recipe-1"])
        #expect(afterUpdate[1].name == "First Loaf (Revised)")
        #expect(afterUpdate[1].input.waterPercent == 76)

        // Delete second -> only updated first remains
        let afterDelete = try store.delete(id: "recipe-2")
        #expect(afterDelete.map(\.id) == ["recipe-1"])

        let reloaded = try store.loadRecipes()
        #expect(reloaded.map(\.id) == ["recipe-1"])
    }

    @Test("replaceRecipeMetadata clears stale recipe fields while preserving kitchen environment")
    func replaceRecipeMetadataPreservesKitchenEnvironment() {
        var ctx = BakingContext(
            flourDescription: "90% bread flour / 10% whole wheat",
            waterTemperatureC: "34°C",
            levainState: "Used at peak",
            ambientTempC: "21°C",
            coldRetardTempC: "4°C",
            proofingVessel: "Cane banneton",
            bakingSetup: "Dutch oven 250°C",
            targetCrumb: "Open and airy",
            targetCrust: "Crisp and blistered",
            flavorProfile: "Balanced lactic tang",
            scheduleConstraints: "14h cold retard",
            specificQuestions: "Old question"
        )

        // Switch to a straight-dough baguette recipe with empty levainState and waterTemperatureC
        let baguetteMeta = BakingContext(
            flourDescription: "100% French T65",
            targetCrumb: "Irregular and creamy",
            targetCrust: "Thin and shattering"
        )

        ctx.replaceRecipeMetadata(from: baguetteMeta)

        // Recipe fields replaced cleanly (stale levainState/waterTemp/flavor/schedule/question cleared)
        #expect(ctx.flourDescription == "100% French T65")
        #expect(ctx.waterTemperatureC.isEmpty)
        #expect(ctx.levainState.isEmpty)
        #expect(ctx.targetCrumb == "Irregular and creamy")
        #expect(ctx.targetCrust == "Thin and shattering")
        #expect(ctx.flavorProfile.isEmpty)
        #expect(ctx.scheduleConstraints.isEmpty)
        #expect(ctx.specificQuestions.isEmpty)

        // Kitchen environment preserved untouched
        #expect(ctx.ambientTempC == "21°C")
        #expect(ctx.coldRetardTempC == "4°C")
        #expect(ctx.proofingVessel == "Cane banneton")
        #expect(ctx.bakingSetup == "Dutch oven 250°C")
    }

    @Test("Auto-generated subtitles accurately summarize different bakery formula styles")
    func subtitleGeneration() {
        let sourdough = RecipeInput(
            flourGrams: 1000,
            waterPercent: 75,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )
        #expect(RecipePreset.generateSubtitle(for: sourdough) == "75% hydration · 20% levain · 2% salt")

        let stiff = RecipeInput(
            flourGrams: 1000,
            waterPercent: 68,
            levainPercent: 25,
            levainHydration: 60,
            saltPercent: 2.0
        )
        #expect(RecipePreset.generateSubtitle(for: stiff) == "68% hydration · 25% stiff levain (60% hydr) · 2% salt")

        let baguette = RecipeInput(
            flourGrams: 1000,
            waterPercent: 68,
            yeastPercent: 0.5,
            yeastType: .instantDry,
            saltPercent: 2.0
        )
        #expect(RecipePreset.generateSubtitle(for: baguette) == "68% hydration · 0.5% instant yeast · 2% salt")

        let targetBatch = RecipeInput(
            waterPercent: 75,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0,
            targetDoughWeight: 1800
        )
        #expect(RecipePreset.generateSubtitle(for: targetBatch) == "1800 g target dough · 75% hydration · 20% levain")

        let empty = RecipeInput()
        #expect(RecipePreset.generateSubtitle(for: empty) == "Custom bread formula")
    }
}
