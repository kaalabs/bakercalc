import AppKit
import SwiftUI
import BakerCalcCore

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        activateMainWindow()
        Task { @MainActor [weak self] in
            // SwiftUI's WindowGroup may finish creating its NSWindow slightly after launch.
            try? await Task.sleep(for: .milliseconds(50))
            self?.activateMainWindow()
        }
    }

    @MainActor
    private func activateMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: { $0.canBecomeKey && $0.isVisible })
            ?? NSApp.windows.first(where: { $0.canBecomeKey }) {
            if !window.isKeyWindow {
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}

@main
struct BakerCalcApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let viewModel = RecipeViewModel()
    private let auditViewModel = RecipeAuditViewModel()
    private let bakeLogViewModel = BakeLogViewModel()
    private let updateViewModel = AppUpdateViewModel(
        startBackgroundLoop: !CommandLine.arguments.contains("--render-sample-pdf")
    )

    init() {
        // Optional headless smoke-test mode for verifying PDF print rendering:
        // BakerCalc --render-sample-pdf /path/to/output.pdf
        let args = CommandLine.arguments
        if let flagIndex = args.firstIndex(of: "--render-sample-pdf"),
           args.indices.contains(flagIndex + 1) {
            let outputPath = args[flagIndex + 1]
            let app = NSApplication.shared
            app.setActivationPolicy(.prohibited)
            let vm = RecipeViewModel()
            if let styleFlagIdx = args.firstIndex(of: "--style"),
               args.indices.contains(styleFlagIdx + 1),
               let styleID = BreadStyleID.parse(args[styleFlagIdx + 1]),
               let firstStarter = BreadStyleRegistry.template(for: styleID).starterPresets.first {
                vm.applyStarterPreset(firstStarter, preserveUndo: false)
            } else if args.contains("--sourdough") {
                vm.applyPreset(Self.makeSamplePDFRecipe(kind: .sourdough))
            } else if args.contains("--baguette") {
                vm.applyPreset(Self.makeSamplePDFRecipe(kind: .baguette))
            } else {
                vm.applyPreset(Self.makeSamplePDFRecipe(kind: .hybrid))
            }
            if args.contains("--verbose-notes") {
                vm.bakingContext.ambientTempC = "21°C"
                vm.bakingContext.coldRetardTempC = "4°C"
                vm.bakingContext.proofingVessel = "Cane banneton"
                vm.bakingContext.bakingSetup = "Dutch oven 250°C (20m on / 20m off @ 220°C)"
                vm.bakerNotes = BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Levain Build", instruction: "Refresh 100% hydration levain 1:2:2 at 25°C for 4.5–5h until tripled, domed, and aromatic with fine micro-bubbles throughout."),
                    BakingProcessStep(phase: "Autolyse", instruction: "Combine 900.0 g net flour and 600.0 g net water (34°C), holding back 20.0 g bassinage water, and rest covered for 45–60 min until fully hydrated."),
                    BakingProcessStep(phase: "Mix & Bassinage", instruction: "Spread 200.0 g ripe levain over the dough with 2.00 g instant yeast, mix 3 min, then dissolve 20.0 g salt in the remaining 20.0 g water and knead to medium gluten development (target FDT 25–26°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C ambient in a straight-sided tub to 55–60% volume rise (~3.5–4h). Perform 1 strong stretch-and-fold at 30 min followed by 3 gentle coil folds at 30-min intervals."),
                    BakingProcessStep(phase: "Divide & Preshape", instruction: "Turn dough onto an unfloured bench, divide gently into 2 × 871 g pieces, preshape into taut rounds without tearing the skin, and rest uncovered 25–30 min."),
                    BakingProcessStep(phase: "Final Shape & Cold Retard", instruction: "Shape into tight batards with good surface tension, dust lightly with rice flour, place seam-side up in cane bannetons, and cold retard 14–16h at 4°C."),
                    BakingProcessStep(phase: "Score & Bake", instruction: "Preheat Dutch oven at 250°C for 45 min. Score cold dough at a 30° angle (1 cm deep), bake 20 min covered with 2 ice cubes for steam, then 20–22 min uncovered at 220°C until deep mahogany crust.")
                ])
            } else if args.contains("--long-prose") {
                vm.bakingContext.ambientTempC = "21°C"
                vm.bakingContext.coldRetardTempC = "4°C"
                vm.bakingContext.proofingVessel = "Cane banneton"
                vm.bakingContext.bakingSetup = "Dutch oven 250°C (20m on / 20m off @ 220°C)"
                vm.bakerNotes = """
                Build your levain 5 hours before mixing at 25°C so it reaches peak dome with sweet dairy aroma and balanced lactic acidity. Autolyse the net bread flour and whole wheat with 34°C net water for 45 to 60 minutes, holding back 20 g of water to dissolve the salt cleanly after incorporating the levain and instant yeast.

                Target a final dough temperature of 25°C to keep bulk fermentation predictable in a 21°C kitchen. Perform four sets of gentle coil folds spaced 30 minutes apart during the first two hours, then leave undisturbed until the dough has risen 55% in volume with domed edges and visible fermentation bubbles along the container walls.

                Divide carefully into two equal 871 g portions, preshape loosely into rounds, and let relax uncovered for 25 minutes before shaping into tight batards. Proof overnight for 14 to 16 hours in a 4°C refrigerator. Bake straight from the fridge in a preheated 250°C Dutch oven for 20 minutes covered, followed by 20 to 22 minutes uncovered at 220°C until deeply caramelized and crisp, then cool at least 2 hours on a wire rack before slicing.
                """
            } else if args.contains("--phased-notes") {
                vm.bakingContext.ambientTempC = "21°C"
                vm.bakingContext.coldRetardTempC = "4°C"
                vm.bakingContext.proofingVessel = "Cane banneton"
                vm.bakingContext.bakingSetup = "Dutch oven 250°C (20m on / 20m off @ 220°C)"
                vm.bakerNotes = BakingProcessStep.formatAsPlainText([
                    BakingProcessStep(phase: "Autolyse", instruction: "Combine net flour and net water (30°C) for 45 min until fully hydrated."),
                    BakingProcessStep(phase: "Mix", instruction: "Incorporate ripe 100% levain and salt; mix to medium gluten development (target FDT 25°C)."),
                    BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C to 55% rise (~4.5h) with 3 coil folds spaced 30 min apart."),
                    BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide into 2 equal portions, preshape lightly, and rest 25 min uncovered."),
                    BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Shape taut batards into cane bannetons; cold retard 14–16h at 4°C."),
                    BakingProcessStep(phase: "Bake", instruction: "Bake in preheated 250°C Dutch oven 20 min covered, then 20 min uncovered at 220°C.")
                ])
            }
            if args.contains("--bench-log") {
                vm.printLayout = .recipeAndBenchLog
            }
            let pdfData = RecipePrinter.renderPDFData(viewModel: vm)
            do {
                try pdfData.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
                print("Rendered sample recipe PDF (\(pdfData.count) bytes) to \(outputPath)")
                exit(0)
            } catch {
                fputs("Failed to write sample PDF: \(error)\n", stderr)
                exit(1)
            }
        }
    }

    var body: some Scene {
        WindowGroup("BakerCalc") {
            ContentView(
                viewModel: viewModel,
                auditViewModel: auditViewModel,
                bakeLogViewModel: bakeLogViewModel,
                updateViewModel: updateViewModel,
                onPrint: { RecipePrinter.printRecipe(viewModel: viewModel) },
                onExportPDF: { RecipePrinter.exportPDF(viewModel: viewModel) }
            )
            .environment(updateViewModel)
        }
        .windowStyle(.titleBar)
        .defaultSize(width: 1440, height: 820)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About BakerCalc") {
                    AboutWindowController.shared.show(
                        recipeViewModel: viewModel,
                        bakeLogViewModel: bakeLogViewModel,
                        updateViewModel: updateViewModel
                    )
                }
            }
            AppUpdateCommands(
                updateViewModel: updateViewModel,
                onOpenUpdateSettings: {
                    auditViewModel.activeSettingsSection = .updates
                    auditViewModel.isSettingsSheetPresented = true
                }
            )
            CommandGroup(replacing: .newItem) {
                Button("New Formula from Template…") {
                    viewModel.isQuickTemplatePickerPresented = true
                }
                .keyboardShortcut("n", modifiers: .command)

                Button("Clear Current Variables") {
                    viewModel.clearAll()
                }
                .keyboardShortcut("n", modifiers: [.command, .option])
            }

            CommandGroup(replacing: .saveItem) {
                Button(viewModel.activeSavedRecipe != nil ? "Save Recipe" : "Save Recipe…") {
                    viewModel.triggerSaveRecipe()
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Save Recipe as New…") {
                    viewModel.presentSaveAsNewSheet()
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            }

            CommandGroup(replacing: .printItem) {
                Button("Print Recipe…") {
                    RecipePrinter.printRecipe(viewModel: viewModel)
                }
                .keyboardShortcut("p", modifiers: .command)
                .disabled(!viewModel.solved.isPrintable)

                Button("Export Recipe as PDF…") {
                    RecipePrinter.exportPDF(viewModel: viewModel)
                }
                .keyboardShortcut("e", modifiers: [.command, .shift])
                .disabled(!viewModel.solved.isPrintable)
            }

            CommandMenu("AI Assistant") {
                Button("Show AI Recipe Check") {
                    auditViewModel.openInspector(tab: .audit)
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])

                Button("Run AI Recipe Check Now") {
                    auditViewModel.openInspector(tab: .audit)
                    auditViewModel.runAudit(for: viewModel, bakeLogs: bakeLogViewModel.logs)
                }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(viewModel.solved.status != .solved || auditViewModel.isRunningAudit)

                Button("Run Fresh Unanchored Recipe Check") {
                    auditViewModel.openInspector(tab: .audit)
                    auditViewModel.runFreshBaselineAudit(for: viewModel, bakeLogs: bakeLogViewModel.logs)
                }
                .disabled(viewModel.solved.status != .solved || auditViewModel.isRunningAudit)

                Divider()

                Button("Ask AI Baker Consultant") {
                    auditViewModel.openInspector(tab: .chat)
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])

                Button("Show AI Bake Coach") {
                    auditViewModel.openInspector(tab: .coach)
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])

                Button("New Baker Chat") {
                    auditViewModel.openInspector(tab: .chat)
                    auditViewModel.clearChat()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])

                Button("New Chat With Context Options…") {
                    auditViewModel.openInspector(tab: .chat)
                    auditViewModel.openNewChatOptions()
                }

                Button("New Clean-Slate Chat (Discard All Context)") {
                    auditViewModel.openInspector(tab: .chat)
                    auditViewModel.startNewChat(
                        discardAuditContext: true,
                        discardActiveRecipe: true,
                        discardMemoryForSession: true
                    )
                }

                Button("Manage Persistent AI Memory…") {
                    auditViewModel.openInspector(tab: .chat)
                    auditViewModel.openMemoryManager()
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])

                Divider()

                Button("Gemini API Settings…") {
                    auditViewModel.isSettingsSheetPresented = true
                }
            }

            CommandMenu("Recipes") {
                Button("New from Bread-Style Template…") {
                    viewModel.isQuickTemplatePickerPresented = true
                }

                Divider()

                if !viewModel.savedRecipes.isEmpty {
                    Section("Saved Recipes") {
                        ForEach(viewModel.savedRecipes) { recipe in
                            Button(viewModel.activeRecipeID == recipe.id ? "✓ \(recipe.name)" : recipe.name) {
                                viewModel.applyPreset(recipe)
                            }
                        }
                    }
                } else {
                    Text("No saved recipes yet")
                }

                Divider()

                Button(viewModel.activeSavedRecipe != nil ? "Update Saved Recipe" : "Save Current Recipe…") {
                    viewModel.triggerSaveRecipe()
                }

                if viewModel.activeSavedRecipe != nil {
                    Button("Save as New Recipe…") {
                        viewModel.presentSaveAsNewSheet()
                    }
                }

                if !viewModel.savedRecipes.isEmpty {
                    Button("Manage Saved Recipes…") {
                        viewModel.isManageRecipesSheetPresented = true
                    }
                }

                Divider()

                Button("Clear All Variables") {
                    viewModel.clearAll()
                }
            }

            CommandMenu("Flour Database") {
                Button("Browse & Manage Flours…") {
                    viewModel.openFlourDatabase()
                }
                .keyboardShortcut("f", modifiers: [.command, .shift])

                Button("AI Web Search for Flours…") {
                    viewModel.openFlourWebSearch()
                }
                .keyboardShortcut("f", modifiers: [.command, .option])

                Divider()

                Button("Clear Recipe Flour Selection") {
                    viewModel.clearRecipeFlours()
                }
                .disabled(viewModel.bakingContext.flourBlend.isEmpty)
            }

            CommandMenu("Baker's Log") {
                Button("Open Baker's Log…") {
                    bakeLogViewModel.openBrowser(forRecipeID: viewModel.activeRecipeID)
                }
                .keyboardShortcut("l", modifiers: [.command, .shift])

                Button("Log New Bake for Current Recipe…") {
                    bakeLogViewModel.startNewLogFromWorkspace(recipeVM: viewModel)
                }
                .keyboardShortcut("l", modifiers: [.command, .option])

                Divider()

                Button("Coach Latest Bake with AI") {
                    if let activeID = viewModel.activeRecipeID,
                       let latest = bakeLogViewModel.latestLog(forRecipeID: activeID) {
                        auditViewModel.startOrResumeBakeCoaching(
                            for: latest,
                            recipeVM: viewModel,
                            bakeLogVM: bakeLogViewModel
                        )
                    } else if let anyLatest = bakeLogViewModel.logs.first {
                        auditViewModel.startOrResumeBakeCoaching(
                            for: anyLatest,
                            recipeVM: viewModel,
                            bakeLogVM: bakeLogViewModel
                        )
                    } else {
                        auditViewModel.openInspector(tab: .coach)
                    }
                }
                .keyboardShortcut("l", modifiers: [.command, .control])
                .disabled(bakeLogViewModel.logs.isEmpty)
            }
        }

        Settings {
            AISettingsView(auditViewModel: auditViewModel, updateViewModel: updateViewModel)
                .environment(updateViewModel)
        }
    }

    private enum SamplePDFRecipeKind {
        case sourdough, hybrid, baguette
    }

    private static func makeSamplePDFRecipe(kind: SamplePDFRecipeKind) -> RecipePreset {
        switch kind {
        case .sourdough:
            return RecipePreset.makeSaved(
                id: "sample-sourdough",
                name: "Country Sourdough",
                notes: "Autolyse net flour & net water 45 min. Mix in ripe 100% levain and salt. Bulk ferment 4h at 25°C with 3 coil folds. Cold retard 14–16h at 4°C.",
                input: RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 75, yeastType: .instantDry, levainPercent: 20, levainHydration: 100, saltPercent: 2.0),
                loafCount: 2
            )
        case .baguette:
            return RecipePreset.makeSaved(
                id: "sample-baguette",
                name: "Straight French Baguette",
                notes: "Classic straight-dough baguette. Bulk 2h with one fold, divide into 350g pieces, bake with heavy steam at 250°C.",
                input: RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 68, yeastPercent: 0.5, yeastType: .instantDry, levainHydration: 100, saltPercent: 2.0),
                loafCount: 5
            )
        case .hybrid:
            return RecipePreset.makeSaved(
                id: "sample-hybrid",
                name: "Hybrid Country Loaf",
                notes: "Combines wild levain complexity with a touch of instant yeast for predictable scheduling. Bulk 2.5–3h at 24°C.",
                input: RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 72, yeastPercent: 0.2, yeastType: .instantDry, levainPercent: 20, levainHydration: 100, saltPercent: 2.0),
                loafCount: 2
            )
        }
    }
}

private struct AppUpdateCommands: Commands {
    @Bindable var updateViewModel: AppUpdateViewModel
    let onOpenUpdateSettings: () -> Void

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button(updateViewModel.uiState.menuItemTitle) {
                updateViewModel.triggerMenuAction()
            }
            .disabled(isBusyInstalling)

            if updateViewModel.uiState.canTriggerInstall {
                Button(updateViewModel.targetStatus.canSelfUpdate ? "Install Update and Relaunch" : "Download Update…") {
                    updateViewModel.startInstall()
                }
                .keyboardShortcut("u", modifiers: [.command, .shift])
            }

            Button("Software Update Settings…") {
                onOpenUpdateSettings()
            }

            Divider()
        }
    }

    private var isBusyInstalling: Bool {
        switch updateViewModel.uiState {
        case .preparing, .installing:
            return true
        default:
            return false
        }
    }
}
