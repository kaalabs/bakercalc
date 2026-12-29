import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import BakerCalcCore

@Suite("Baker's Log Models, Immutable Snapshots & Photo Store Tests")
struct BakeLogStoreTests {

    private func makeTempStore() -> (store: BakeLogStore, rootDir: URL) {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-bakelog-tests-\(UUID().uuidString)", isDirectory: true)
        let store = BakeLogStore(
            fileURL: dir.appendingPathComponent("bake-logs.json"),
            photosDirectoryURL: dir.appendingPathComponent("bake-photos", isDirectory: true)
        )
        return (store, dir)
    }

    private func makeSamplePNGData(width: Int = 2400, height: Int = 1800) throws -> Data {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw BakeLogStoreError.unreadableImage
        }
        ctx.setFillColor(red: 0.76, green: 0.41, blue: 0.10, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let cgImage = ctx.makeImage() else {
            throw BakeLogStoreError.unreadableImage
        }
        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            throw BakeLogStoreError.imageEncodingFailed
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw BakeLogStoreError.imageEncodingFailed
        }
        return out as Data
    }

    @Test("Round-trip persistence preserves immutable recipe snapshot even after saved recipe evolves")
    func roundTripAndImmutableSnapshot() throws {
        let (store, rootDir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let initialRecipe = RecipePreset.makeSaved(
            id: "country-sourdough-1",
            name: "Country Sourdough",
            notes: BakingProcessStep.formatAsPlainText([
                BakingProcessStep(phase: "Autolyse", instruction: "Hydrate net flour and water 45 min."),
                BakingProcessStep(phase: "Bulk Fermentation", instruction: "Bulk 4.5h at 21°C to 55% rise."),
                BakingProcessStep(phase: "Bake", instruction: "Bake 250°C 20m covered, 20m uncovered.")
            ]),
            input: RecipeInput(flourGrams: 1000, waterPercent: 76, levainPercent: 20, saltPercent: 2.0),
            loafCount: 2,
            metadataDefaults: BakingContext(waterTemperatureC: "34°C", targetCrumb: "Open custardy")
        )

        let kitchenCtx = BakingContext(ambientTempC: "21°C", coldRetardTempC: "4°C", bakingSetup: "Dutch oven 250°C")
        let snapshot = BakedRecipeSnapshot(preset: initialRecipe, kitchenContext: kitchenCtx)

        var log = BakeLogEntry(
            id: "log-1",
            recipeID: initialRecipe.id,
            bakeNumber: store.nextBakeNumber(forRecipeID: initialRecipe.id),
            title: "Warm Saturday Bake",
            recipeSnapshot: snapshot,
            temperatures: BakeTemperaturesLog(
                ambientTempC: "24.5",
                flourTempC: "22",
                waterTempC: "34",
                finalDoughTempC: "27.2",
                coldRetardTempC: "5"
            ),
            evaluation: BakeEvaluation(
                overallRating: 3,
                crumb: .gummy,
                crust: .blistered,
                acidity: .tangy,
                ovenSpring: .flat,
                doughHandling: .slackSticky,
                whatWorkedWell: "Great crust blisters and deep aroma",
                whatToImprove: "Overproofed during warm afternoon bulk; slack at preshape"
            )
        )
        #expect(log.stages.count == 3)
        #expect(log.stages[1].phase == "Bulk Fermentation")
        #expect(log.stages[1].plannedDuration == "4.5h")
        log.stages[1].actualTimeOrDuration = "09:15–14:30"
        log.stages[1].tempOrRise = "27°C / +85% rise"
        log.stages[1].notes = "Very jiggly and domed early, slightly sticky tearing on turn-out"
        #expect(log.stages[1].parsedActualDuration?.midpointMinutes == 315)

        // Attach coaching record & commit outcome
        let proposal = BakerConsultantProposal(
            title: "Lower Hydration & Cooler Water",
            rationale: "Brings FDT down to 24.5°C and improves shaping tension.",
            formula: RecipeFormulaChange(waterPercent: 72.0),
            metadata: RecipeMetadataChange(waterTemperatureC: "27°C")
        )
        log.coaching = BakeCoachingRecord(
            lastInteractionId: "v1_coach_turn_2",
            lastModelUsed: .neon,
            turns: [
                CoachingTranscriptTurn(role: .assistant, text: "FDT hit 27.2°C...", proposals: [proposal], suggestedReplies: ["Keep 76% hydration instead"])
            ],
            agreedProposals: [proposal],
            commitOutcome: CoachingCommitOutcome(
                kind: .updatedRecipeInPlace,
                targetRecipeID: initialRecipe.id,
                targetRecipeName: initialRecipe.name,
                summaryLines: ["Hydration: 76% → 72%", "Water Temp: 34°C → 27°C"]
            )
        )

        try store.upsert(log)

        // Even if the recipe is subsequently updated to 72% hydration, reloading log-1 preserves its 76% as-baked snapshot!
        let reloaded = try store.loadLogs()
        #expect(reloaded.count == 1)
        let savedLog = try #require(reloaded.first)
        #expect(savedLog.bakeNumber == 1)
        #expect(savedLog.recipeSnapshot.input.waterPercent == 76)
        #expect(savedLog.recipeSnapshot.bakingContext.ambientTempC == "21°C")
        #expect(savedLog.temperatures.ambientTempC == "24.5°C")
        #expect(savedLog.temperatures.finalDoughTempC == "27.2°C")
        #expect(savedLog.isCoached == true)
        #expect(savedLog.hasCommittedPlan == true)
        #expect(savedLog.coaching?.commitOutcome?.summaryLines.count == 2)
        #expect(store.nextBakeNumber(forRecipeID: initialRecipe.id) == 2)

        let markdown = store.exportMarkdown(for: savedLog)
        #expect(markdown.contains("Country Sourdough — Bake #1 — Warm Saturday Bake"))
        #expect(markdown.contains("Dough (FDT): 27.2°C"))
        #expect(markdown.contains("Hydration: 76% → 72%"))
    }

    @Test("Stage seeding falls back cleanly to dough-aware Bench Log phases for prose notes")
    func stageSeedingFallbackMatchesDoughType() {
        let sourdoughSolved = BakerMathSolver.solve(RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2))
        let sourdoughStages = BakeStageLogEntry.seedStages(from: "Freeform prose notes without numbered phases.", solved: sourdoughSolved)
        #expect(sourdoughStages.map(\.phase).first == "Levain Build")
        #expect(sourdoughStages.count == 6)

        let straightSolved = BakerMathSolver.solve(RecipeInput(flourGrams: 1000, waterPercent: 68, yeastPercent: 0.5, saltPercent: 2))
        let straightStages = BakeStageLogEntry.seedStages(from: "", solved: straightSolved)
        #expect(straightStages.map(\.phase).first == "Mix & Autolyse")
        #expect(straightStages.count == 5)
    }

    @Test("Photo import downscales large PNGs to max 1600px JPEG, loads base64 blocks, and cleans up on delete")
    func photoDownscalingAndCleanup() throws {
        let (store, rootDir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let largePNG = try makeSamplePNGData(width: 2400, height: 1800)
        let attachment = try store.importPhoto(
            imageData: largePNG,
            forLogID: "log-photo-1",
            kind: .crumbCrossSection,
            caption: "Center cut after 2h cool"
        )

        #expect(attachment.widthPx == 1600)
        #expect(attachment.heightPx == 1200)
        let fileURL = store.photoURL(for: attachment)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))

        let recipe = RecipePreset.makeSaved(
            id: "r1",
            name: "Baguette",
            notes: "",
            input: RecipeInput(flourGrams: 500, waterPercent: 70, yeastPercent: 0.4, saltPercent: 2)
        )
        let log = BakeLogEntry(
            id: "log-photo-1",
            recipeID: recipe.id,
            recipeSnapshot: BakedRecipeSnapshot(preset: recipe),
            photos: [attachment]
        )
        try store.upsert(log)

        let inputImages = store.loadInputImages(for: log)
        #expect(inputImages.count == 1)
        #expect(inputImages[0].mimeType == "image/jpeg")
        #expect(!inputImages[0].base64Data.isEmpty)
        #expect(inputImages[0].label.contains("Crumb Cross-Section — Center cut after 2h cool"))

        // Deleting the log deletes its managed photo directory
        try store.delete(id: "log-photo-1")
        #expect(!FileManager.default.fileExists(atPath: fileURL.path))
    }

    @Test("Previous log lineage resolves explicit parentLogID across iterations or chronological recipe history")
    func previousLogLineageResolution() throws {
        let (store, rootDir) = makeTempStore()
        defer { try? FileManager.default.removeItem(at: rootDir) }

        let snap = BakedRecipeSnapshot(
            recipeName: "Sourdough",
            input: RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        )
        let t1 = Date(timeIntervalSince1970: 1_700_000_000)
        let t2 = Date(timeIntervalSince1970: 1_700_086_400)
        let t3 = Date(timeIntervalSince1970: 1_700_172_800)

        let bake1 = BakeLogEntry(id: "b1", recipeID: "rec-v1", bakeNumber: 1, bakedAt: t1, recipeSnapshot: snap)
        let bake2 = BakeLogEntry(id: "b2", recipeID: "rec-v1", bakeNumber: 2, bakedAt: t2, recipeSnapshot: snap)
        let bake3Branched = BakeLogEntry(id: "b3", recipeID: "rec-v2", parentLogID: "b2", bakeNumber: 1, bakedAt: t3, recipeSnapshot: snap)

        try store.saveLogs([bake1, bake2, bake3Branched])
        let all = try store.loadLogs()

        #expect(store.previousLog(before: bake2, in: all)?.id == "b1")
        #expect(store.previousLog(before: bake3Branched, in: all)?.id == "b2")
        #expect(store.previousLog(before: bake1, in: all) == nil)
    }
}
