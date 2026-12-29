import Foundation
import Testing
@testable import BakerCalcCore

@Suite("AI Recipe Audit Anti-Ping-Pong & Convergence Tests")
struct RecipeAuditConvergenceTests {

    // MARK: - Helpers

    private func makeReport(
        viability: ViabilityRating = .viableWithTweaks,
        summary: String = "Formula is viable with minor tweaks.",
        mathChecksOut: Bool = true,
        benchmarks: [BenchmarkComparison] = [
            BenchmarkComparison(
                metric: "True Hydration",
                submittedValue: "72.0%",
                benchmarkRange: "70% – 78%",
                referenceSource: "Tartine / Hamelman",
                status: .onTarget,
                note: "Balanced for 12.5% protein flour."
            )
        ],
        recommendations: [AuditRecommendation],
        revisedSteps: [BakingProcessStep]? = nil
    ) -> RecipeAuditReport {
        RecipeAuditReport(
            verdict: AuditVerdict(
                summary: summary,
                viability: viability,
                mathChecksOut: mathChecksOut,
                mathVerificationNote: "Total Flour 1000.0 g, Total Water 720.0 g (72.0%).",
                biggestRisk: "Monitor bulk by 55% volume rise rather than rigid clock hours."
            ),
            benchmarks: benchmarks,
            recommendations: recommendations,
            missingVariables: [],
            revisedBakingSteps: revisedSteps
        )
    }

    // MARK: - 1. Direct 2-Cycle Formula Ping-Pong Suppression

    @Test("2-Cycle Hydration Ping-Pong (75% -> 72% -> 75%) Is Suppressed and Promoted to Optimal")
    func twoCycleHydrationPingPongSuppressed() {
        let context = BakingContext(
            flourDescription: "100% bread flour (12.5% protein)",
            ambientTempC: "21°C",
            coldRetardTempC: "4°C",
            targetCrumb: "Open & airy",
            targetCrust: "Thin & crispy"
        )

        // Check #1 at 75% hydration recommends lowering to 72%
        let run1Input = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2.0)
        let run1Solved = BakerMathSolver.solve(run1Input)
        let run1Notes = "1. Autolyse: Mix flour and water 45 min.\n2. Bulk Fermentation: Ferment 4.5h to 55% rise with 3 coil folds.\n3. Shape & Cold Retard: Retard 14h at 4°C.\n4. Bake: Bake 20m at 250°C covered, 20m at 220°C uncovered."
        let run1Vector = AuditDecisionVector(input: run1Input, solved: run1Solved, bakerNotes: run1Notes, context: context)

        var trajectory = AuditTrajectory(scopeKey: "saved:country-1", recipeName: "Country Sourdough")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: run1Input, context: context),
            submittedVector: run1Vector,
            viability: .viableWithTweaks,
            verdictSummary: "Lower hydration slightly for better dough tension.",
            recommendedPatches: [FormulaPatch(waterPercent: 72.0)],
            recommendedStepVector: run1Vector,
            recommendedTitles: ["Lower hydration to 72%"]
        ))

        // Baker applies 72% hydration + revised notes
        let run2Input = FormulaPatch(waterPercent: 72.0).applying(to: run1Input)
        let run2Solved = BakerMathSolver.solve(run2Input)
        let run2Vector = AuditDecisionVector(input: run2Input, solved: run2Solved, bakerNotes: run1Notes, context: context)
        trajectory.recordAppliedAction(AppliedAuditAction(
            sourceRunIndex: 1,
            summary: "Hydration 72% + Revised Notes",
            formulaPatch: FormulaPatch(waterPercent: 72.0),
            appliedRevisedNotes: true,
            parameterDeltas: AppliedAuditAction.computeDeltas(from: run1Vector, to: run2Vector)
        ))

        // Check #2 raw LLM tries to ping-pong hydration right back up to 75% under identical constraints!
        let oscillatingReport = makeReport(
            viability: .viableWithTweaks,
            recommendations: [
                AuditRecommendation(
                    priority: .high,
                    category: "Hydration & Crumb",
                    title: "Raise hydration back to 75% for a more open crumb",
                    whyItMatters: "Higher water opens alveoli.",
                    actionableAlternative: "Increase Total Water from 720.0 g to 750.0 g (75.0%).",
                    formulaPatch: FormulaPatch(waterPercent: 75.0)
                )
            ],
            revisedSteps: [
                BakingProcessStep(phase: "Autolyse", instruction: "Mix net flour and 650 g water for 45 min."),
                BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 4.5h to 55% rise with 3 coil folds.")
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: oscillatingReport,
            input: run2Input,
            solved: run2Solved,
            bakerNotes: run1Notes,
            context: context,
            trajectory: trajectory
        )

        #expect(outcome.didIntervene == true)
        #expect(outcome.promotedToOptimal == true)
        #expect(outcome.suppressedRecommendationTitles == ["Raise hydration back to 75% for a more open crumb"])
        #expect(outcome.suppressedCosmeticNotesRewrite == true)
        #expect(outcome.report.verdict.viability == .optimal)
        #expect(outcome.report.recommendations.isEmpty)
        #expect(outcome.report.revisedBakingSteps == nil)
    }

    // MARK: - 2. Multi-Step 3-Cycle Detection (S0 -> S1 -> S2 -> S0)

    @Test("Multi-Step 3-Cycle Returning Within Cycle Tolerance of Checkpoint #1 Is Blocked")
    func threeStepCycleReturningToInitialStateBlocked() {
        let context = BakingContext(ambientTempC: "21°C", coldRetardTempC: "4°C")

        let s0Input = RecipeInput(flourGrams: 1000, waterPercent: 76, levainPercent: 20, saltPercent: 2.0)
        let s0Vector = AuditDecisionVector(input: s0Input, solved: BakerMathSolver.solve(s0Input), context: context)

        let s1Input = RecipeInput(flourGrams: 1000, waterPercent: 71, levainPercent: 20, saltPercent: 2.0)
        let s1Vector = AuditDecisionVector(input: s1Input, solved: BakerMathSolver.solve(s1Input), context: context)

        let s2Input = RecipeInput(flourGrams: 1000, waterPercent: 71, levainPercent: 14, saltPercent: 2.0)
        let s2Solved = BakerMathSolver.solve(s2Input)

        var trajectory = AuditTrajectory(scopeKey: "saved:cycle-3")
        let exo = AuditExogenousContext(input: s0Input, context: context)
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: exo,
            submittedVector: s0Vector,
            viability: .viableWithTweaks,
            verdictSummary: "Check 1"
        ))
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 2,
            modelUsed: .neon,
            exogenousContext: exo,
            submittedVector: s1Vector,
            viability: .viableWithTweaks,
            verdictSummary: "Check 2"
        ))

        // Suppose no explicit button was clicked, or user arrived at s2, and Check #3 proposes jumping back to (76%, 20%) == s0!
        let cyclingReport = makeReport(
            recommendations: [
                AuditRecommendation(
                    priority: .high,
                    category: "Formula Balance",
                    title: "Return to 76% hydration and 20% levain",
                    whyItMatters: "Restores original fermentation speed.",
                    actionableAlternative: "Use 760 g water and 200 g levain.",
                    formulaPatch: FormulaPatch(waterPercent: 76.0, levainPercent: 20.0)
                )
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: cyclingReport,
            input: s2Input,
            solved: s2Solved,
            bakerNotes: "",
            context: context,
            trajectory: trajectory
        )

        #expect(outcome.report.recommendations.isEmpty)
        #expect(outcome.report.verdict.viability == .optimal)
    }

    // MARK: - 3. Process-Phase Ping-Pong (Autolyse <-> Fermentolyse & Bulk Rise % Flip)

    @Test("Process-Only Recommendations Flipping Autolyse or Bulk Rise % Back Are Suppressed")
    func processPhasePingPongSuppressed() {
        let context = BakingContext(ambientTempC: "22°C", coldRetardTempC: "4°C")
        let input = RecipeInput(flourGrams: 1000, waterPercent: 74, levainPercent: 20, saltPercent: 2.0)
        let solved = BakerMathSolver.solve(input)

        let run1Notes = """
        1. Mix: Fermentolyse flour, water, and levain together (skip autolyse).
        2. Bulk Fermentation: Ferment 5h at 22°C to 75% volume rise with 3 coil folds.
        3. Shape & Cold Retard: Retard 14h at 4°C.
        4. Bake: Bake 20m covered at 250°C, 20m uncovered at 235°C.
        """
        let run1Vec = AuditDecisionVector(input: input, solved: solved, bakerNotes: run1Notes, context: context)
        #expect(run1Vec.autolyseMinutes == 0)
        #expect(run1Vec.bulkRisePercent == 75)
        #expect(run1Vec.bakeUncoveredTempC == 235)

        // Check #1 advised switching to a 45m autolyse, cutting bulk at 55% rise, and dropping uncovered bake to 220°C
        let adoptedNotes = """
        1. Autolyse: Hydrate net flour and net water for 45 min before adding levain.
        2. Mix: Mix in ripe levain and salt to 25°C FDT.
        3. Bulk Fermentation: Ferment 4h at 22°C to 55% volume rise with 3 coil folds.
        4. Shape & Cold Retard: Retard 14h at 4°C.
        5. Bake: Bake 20m covered at 250°C, then 20m uncovered at 220°C.
        """
        let run2Vec = AuditDecisionVector(input: input, solved: solved, bakerNotes: adoptedNotes, context: context)
        #expect(run2Vec.autolyseMinutes == 45)
        #expect(run2Vec.bulkRisePercent == 55)
        #expect(run2Vec.bakeUncoveredTempC == 220)

        var trajectory = AuditTrajectory(scopeKey: "saved:process-1")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: input, context: context),
            submittedVector: run1Vec,
            viability: .viableWithTweaks,
            verdictSummary: "Add true autolyse and cut bulk earlier.",
            recommendedStepVector: run2Vec
        ))
        trajectory.recordAppliedAction(AppliedAuditAction(
            sourceRunIndex: 1,
            summary: "Adopted Revised Baker's Notes",
            appliedRevisedNotes: true,
            parameterDeltas: AppliedAuditAction.computeDeltas(from: run1Vec, to: run2Vec)
        ))

        // Check #2 tries to flip all three process choices right back!
        let reversingProcessReport = makeReport(
            recommendations: [
                AuditRecommendation(
                    priority: .medium,
                    category: "Mixing Efficiency",
                    title: "Switch from autolyse to fermentolyse",
                    whyItMatters: "Saves 45 minutes on bake day.",
                    actionableAlternative: "Skip autolyse and combine levain directly into a fermentolyse mix.",
                    formulaPatch: nil
                ),
                AuditRecommendation(
                    priority: .high,
                    category: "Fermentation Kinetics",
                    title: "Extend bulk fermentation rise target",
                    whyItMatters: "Ensures fuller open crumb.",
                    actionableAlternative: "Push bulk fermentation at 22°C to 75% volume rise before shaping.",
                    formulaPatch: nil
                ),
                AuditRecommendation(
                    priority: .low,
                    category: "Baking Mechanics",
                    title: "Bake hotter uncovered for darker blistered crust",
                    whyItMatters: "Accelerates Maillard browning.",
                    actionableAlternative: "Bake 20 min covered at 250°C, then finish uncovered at 235°C.",
                    formulaPatch: nil
                )
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: reversingProcessReport,
            input: input,
            solved: solved,
            bakerNotes: adoptedNotes,
            context: context,
            trajectory: trajectory
        )

        #expect(outcome.suppressedRecommendationTitles.count == 3)
        #expect(outcome.report.recommendations.isEmpty)
        #expect(outcome.report.verdict.viability == .optimal)
    }

    // MARK: - 4. Sub-Deadband Micro-Nudges & Unsafe Overshoot 50% Damping

    @Test("Sub-Deadband Micro-Nudges (<2% Hydration, <0.15% Salt, <3% Levain) Are Stripped on Re-Audit")
    func subDeadbandMicroNudgesStripped() {
        let context = BakingContext(ambientTempC: "21°C", coldRetardTempC: "4°C")
        let input = RecipeInput(flourGrams: 1000, waterPercent: 74.0, levainPercent: 20.0, saltPercent: 2.0)
        let solved = BakerMathSolver.solve(input)
        let vec = AuditDecisionVector(input: input, solved: solved, context: context)

        var trajectory = AuditTrajectory(scopeKey: "saved:deadband-1")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: input, context: context),
            submittedVector: vec,
            viability: .viableWithTweaks,
            verdictSummary: "Good formula."
        ))

        let nitpickReport = makeReport(
            recommendations: [
                AuditRecommendation(
                    priority: .low,
                    category: "Fine Tuning",
                    title: "Micro-nudge hydration, levain, and salt",
                    whyItMatters: "Tiny stylistic preference.",
                    actionableAlternative: "Adjust hydration to 75.0%, levain to 18.5%, and salt to 2.08%.",
                    formulaPatch: FormulaPatch(waterPercent: 75.0, levainPercent: 18.5, saltPercent: 2.08)
                )
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: nitpickReport,
            input: input,
            solved: solved,
            bakerNotes: "1. Autolyse: 45 min.\n2. Bulk: 4h to 55% rise.",
            context: context,
            trajectory: trajectory
        )

        #expect(outcome.report.recommendations.isEmpty)
        #expect(outcome.report.verdict.viability == .optimal)
    }

    @Test("Overshoot Outside Style Safe Envelope Applies 50% Midpoint Damping Instead of Bouncing All the Way Back")
    func overshootIntoUnsafeZoneIsDampedByHalf() {
        let context = BakingContext(ambientTempC: "21°C")
        // Suppose Run #1 started at 76% and somehow dropped to 56% (below Sourdough Bread's 62% lower bound -> solver warning!)
        let startInput = RecipeInput(flourGrams: 1000, waterPercent: 76.0, levainPercent: 20.0, saltPercent: 2.0)
        let startVec = AuditDecisionVector(input: startInput, solved: BakerMathSolver.solve(startInput), context: context)

        let overshotInput = RecipeInput(flourGrams: 1000, waterPercent: 56.0, levainPercent: 20.0, saltPercent: 2.0)
        let overshotSolved = BakerMathSolver.solve(overshotInput)
        #expect(!overshotSolved.warnings.isEmpty) // Triggers low-hydration warning for sourdough_bread
        let overshotVec = AuditDecisionVector(input: overshotInput, solved: overshotSolved, context: context)

        var trajectory = AuditTrajectory(scopeKey: "saved:overshoot-1")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: startInput, context: context),
            submittedVector: startVec,
            viability: .needsAdjustment,
            verdictSummary: "Lower hydration."
        ))
        trajectory.recordAppliedAction(AppliedAuditAction(
            sourceRunIndex: 1,
            summary: "Hydration 56%",
            formulaPatch: FormulaPatch(waterPercent: 56.0),
            parameterDeltas: AppliedAuditAction.computeDeltas(from: startVec, to: overshotVec)
        ))

        // LLM tries to bounce all the way back to 76% (+20%)
        let bounceReport = makeReport(
            viability: .needsAdjustment,
            recommendations: [
                AuditRecommendation(
                    priority: .high,
                    category: "Hydration",
                    title: "Restore hydration into workable country loaf range",
                    whyItMatters: "56% hydration is too stiff for open country sourdough.",
                    actionableAlternative: "Raise water back up.",
                    formulaPatch: FormulaPatch(waterPercent: 76.0)
                )
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: bounceReport,
            input: overshotInput,
            solved: overshotSolved,
            bakerNotes: "",
            context: context,
            trajectory: trajectory
        )

        #expect(outcome.dampedParameters == [.waterPercent])
        #expect(outcome.report.recommendations.count == 1)
        // 50% damped midpoint between 56% and 76% = 66.0% (comfortably inside 62–86% safe envelope, no full bounce!)
        #expect(outcome.report.recommendations.first?.formulaPatch?.waterPercent == 66.0)
    }

    // MARK: - 5. Legitimate Reversal When Exogenous Kitchen Temp or Flour Changes

    @Test("Exogenous Ambient Temp Drop (25°C -> 18°C) Unlocks Levain % Reversal While Keeping Unrelated Hydration Locked")
    func exogenousTemperatureShiftUnlocksKineticsOnly() {
        let summerContext = BakingContext(
            flourDescription: "Strong bread flour 12.8%",
            ambientTempC: "25°C",
            coldRetardTempC: "4°C"
        )
        let run1Input = RecipeInput(flourGrams: 1000, waterPercent: 76.0, levainPercent: 22.0, saltPercent: 2.0)
        let run1Vec = AuditDecisionVector(input: run1Input, solved: BakerMathSolver.solve(run1Input), context: summerContext)

        // Summer audit lowered BOTH hydration (76 -> 72%) and levain (22 -> 14%)
        let run2Input = RecipeInput(flourGrams: 1000, waterPercent: 72.0, levainPercent: 14.0, saltPercent: 2.0)
        let run2SolvedSummer = BakerMathSolver.solve(run2Input)
        let run2VecSummer = AuditDecisionVector(input: run2Input, solved: run2SolvedSummer, context: summerContext)

        var trajectory = AuditTrajectory(scopeKey: "saved:seasonal-1")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: run1Input, context: summerContext),
            submittedVector: run1Vec,
            viability: .viableWithTweaks,
            verdictSummary: "Summer kitchen adjustments."
        ))
        trajectory.recordAppliedAction(AppliedAuditAction(
            sourceRunIndex: 1,
            summary: "Hydration 72% · Levain 14%",
            formulaPatch: FormulaPatch(waterPercent: 72.0, levainPercent: 14.0),
            parameterDeltas: AppliedAuditAction.computeDeltas(from: run1Vec, to: run2VecSummer)
        ))

        // Baker's kitchen cools to 18°C in winter! Flour & crumb goals stay identical.
        var winterContext = summerContext
        winterContext.ambientTempC = "18°C"

        let winterReport = makeReport(
            recommendations: [
                AuditRecommendation(
                    priority: .high,
                    category: "Fermentation Kinetics",
                    title: "Increase levain to 22% for 18°C cool kitchen",
                    whyItMatters: "14% levain stalls at 18°C.",
                    actionableAlternative: "Increase levain back to 220 g (22.0%).",
                    formulaPatch: FormulaPatch(levainPercent: 22.0)
                ),
                AuditRecommendation(
                    priority: .medium,
                    category: "Hydration",
                    title: "Bounce hydration back to 76%",
                    whyItMatters: "Unjustified reversal on unchanged flour.",
                    actionableAlternative: "Increase water to 760 g (76%).",
                    formulaPatch: FormulaPatch(waterPercent: 76.0)
                )
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: winterReport,
            input: run2Input,
            solved: run2SolvedSummer,
            bakerNotes: "",
            context: winterContext,
            trajectory: trajectory
        )

        // Levain reversal is ALLOWED (unlocked by 25°C -> 18°C kinetic shift); Hydration reversal is BLOCKED!
        #expect(outcome.report.recommendations.count == 1)
        #expect(outcome.report.recommendations.first?.formulaPatch?.levainPercent == 22.0)
        #expect(outcome.suppressedRecommendationTitles == ["Bounce hydration back to 76%"])
    }

    // MARK: - 6. Implicit Manual Adoption & Partial-Apply Notes Sync

    @Test("Manual User Edit Adopting Prior AI Advice Still Locks Against Ping-Pong Reversal")
    func implicitManualAdoptionProtectsParameter() {
        let context = BakingContext(ambientTempC: "21°C")
        let cp1Input = RecipeInput(flourGrams: 1000, waterPercent: 78.0, levainPercent: 20.0, saltPercent: 2.0)
        let cp1Vec = AuditDecisionVector(input: cp1Input, solved: BakerMathSolver.solve(cp1Input), context: context)

        var trajectory = AuditTrajectory(scopeKey: "session:manual-1")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: cp1Input, context: context),
            submittedVector: cp1Vec,
            viability: .viableWithTweaks,
            verdictSummary: "Lower hydration to 73%.",
            recommendedPatches: [FormulaPatch(waterPercent: 73.0)]
            // Notice: appliedActions is EMPTY because the baker typed "73" manually instead of clicking Apply!
        ))

        let manualInput = RecipeInput(flourGrams: 1000, waterPercent: 73.0, levainPercent: 20.0, saltPercent: 2.0)
        let manualSolved = BakerMathSolver.solve(manualInput)

        let reversalReport = makeReport(
            recommendations: [
                AuditRecommendation(
                    priority: .high,
                    category: "Hydration",
                    title: "Push hydration back to 77%",
                    whyItMatters: "More open alveoli.",
                    actionableAlternative: "Use 770 g water.",
                    formulaPatch: FormulaPatch(waterPercent: 77.0)
                )
            ]
        )

        let outcome = AuditConvergenceFilter.apply(
            report: reversalReport,
            input: manualInput,
            solved: manualSolved,
            bakerNotes: "",
            context: context,
            trajectory: trajectory
        )

        #expect(outcome.report.recommendations.isEmpty)
        #expect(outcome.report.verdict.viability == .optimal)
    }

    @Test("Partial Apply (Formula Patch Without Notes Sync) Emits Prompt Notice & Keeps Forward-Synced Baking Steps")
    func partialApplyFormulaWithoutNotesPreservesUpdatedSteps() {
        let context = BakingContext(ambientTempC: "21°C")
        let run1Input = RecipeInput(flourGrams: 1000, waterPercent: 75.0, levainPercent: 20.0, saltPercent: 2.0)
        let run1Solved = BakerMathSolver.solve(run1Input)
        let staleNotes = "1. Autolyse: Combine 900.0 g flour and 650.0 g water for 45 min.\n2. Bulk Fermentation: Ferment 4h to 55% rise."
        let run1Vec = AuditDecisionVector(input: run1Input, solved: run1Solved, bakerNotes: staleNotes, context: context)

        var trajectory = AuditTrajectory(scopeKey: "saved:partial-1")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .neon,
            exogenousContext: AuditExogenousContext(input: run1Input, context: context),
            submittedVector: run1Vec,
            viability: .viableWithTweaks,
            verdictSummary: "Lower hydration to 72%.",
            recommendedPatches: [FormulaPatch(waterPercent: 72.0)],
            recommendedStepVector: run1Vec
        ))

        let run2Input = FormulaPatch(waterPercent: 72.0).applying(to: run1Input)
        let run2Solved = BakerMathSolver.solve(run2Input)
        let run2Vec = AuditDecisionVector(input: run2Input, solved: run2Solved, bakerNotes: staleNotes, context: context)

        // Baker applied ONLY the formula patch (appliedRevisedNotes: false)!
        trajectory.recordAppliedAction(AppliedAuditAction(
            sourceRunIndex: 1,
            summary: "Hydration 72%",
            formulaPatch: FormulaPatch(waterPercent: 72.0),
            appliedRevisedNotes: false,
            parameterDeltas: AppliedAuditAction.computeDeltas(from: run1Vec, to: run2Vec)
        ))

        #expect(trajectory.hasFormulaPatchWithoutNotesSync == true)

        let prompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: "Country Loaf",
            bakerNotes: staleNotes,
            loafCount: 2,
            input: run2Input,
            solved: run2Solved,
            context: context,
            auditTrajectory: trajectory
        )
        #expect(prompt.contains("Partial-Apply Notes Sync Notice"))

        let syncedSteps = [
            BakingProcessStep(phase: "Autolyse", instruction: "Combine 900.0 g flour and 620.0 g water for 45 min."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment 4h to 55% rise.")
        ]
        let reportWithSyncedNotes = makeReport(
            viability: .optimal,
            recommendations: [],
            revisedSteps: syncedSteps
        )

        let outcome = AuditConvergenceFilter.apply(
            report: reportWithSyncedNotes,
            input: run2Input,
            solved: run2Solved,
            bakerNotes: staleNotes,
            context: context,
            trajectory: trajectory
        )

        // Preserves `revisedBakingSteps` so the baker can update stale 650g notes to 620g!
        #expect(outcome.report.revisedBakingSteps == syncedSteps)
        #expect(outcome.suppressedCosmeticNotesRewrite == false)
    }

    // MARK: - 7. Trajectory Store Persistence, Migration, Memory & Bake Log Anchors

    @Test("AuditTrajectoryStore Keeps Unsaved Sessions Ephemeral, Migrates on Save, Persists Across Reloads & Bounds Checkpoints")
    func trajectoryStorePersistenceAndMigration() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-traj-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("recipe-audit-trajectories.json")

        let store = AuditTrajectoryStore(fileURL: fileURL)
        let input = RecipeInput(flourGrams: 1000, waterPercent: 75, levainPercent: 20, saltPercent: 2)
        let vec = AuditDecisionVector(input: input, solved: BakerMathSolver.solve(input))
        let exo = AuditExogenousContext(input: input, context: BakingContext())

        // 1. Unsaved session stays in-memory only
        let sessionKey = AuditTrajectoryStore.makeScopeKey(savedRecipeID: nil, workingSessionID: "scratch-abc")
        var scratchTraj = AuditTrajectory(scopeKey: sessionKey, recipeName: "Untitled Sourdough")
        for idx in 1...8 {
            scratchTraj.appendCheckpoint(AuditCheckpoint(
                runIndex: idx,
                modelUsed: .neon,
                exogenousContext: exo,
                submittedVector: vec,
                viability: .viableWithTweaks,
                verdictSummary: "Run \(idx)"
            ))
        }
        #expect(scratchTraj.checkpoints.count == AuditTrajectory.maxCheckpoints) // Bounded to 6!
        #expect(scratchTraj.checkpoints.first?.runIndex == 3)
        #expect(scratchTraj.checkpoints.last?.runIndex == 8)

        store.save(scratchTraj)
        #expect(store.trajectory(for: sessionKey)?.checkpoints.count == 6)
        #expect(FileManager.default.fileExists(atPath: fileURL.path) == false) // Ephemeral session NOT written to disk!

        // 2. Saving recipe migrates trajectory to `saved:<id>` and writes to disk
        store.migrateSession(from: sessionKey, toSavedRecipeID: "recipe-42", recipeName: "Weekend Boule")
        #expect(store.trajectory(for: sessionKey) == nil)
        #expect(FileManager.default.fileExists(atPath: fileURL.path) == true)

        // 3. Fresh store instance reloads saved trajectory intact
        let reloadedStore = AuditTrajectoryStore(fileURL: fileURL)
        let reloaded = try #require(reloadedStore.trajectory(for: "saved:recipe-42"))
        #expect(reloaded.recipeName == "Weekend Boule")
        #expect(reloaded.checkpoints.count == 6)
        #expect(reloaded.nextRunIndex == 9)

        // 4. Reset baseline removes persisted trajectory cleanly
        reloadedStore.reset(scopeKey: "saved:recipe-42")
        let afterResetStore = AuditTrajectoryStore(fileURL: fileURL)
        #expect(afterResetStore.trajectory(for: "saved:recipe-42") == nil)
    }

    @Test("Prompt Builder Injects 0-4 Dense Conclusions Schema, Style Deadbands, Persistent Memory, and Latest Bake Log Anchor")
    func promptBuilderInjectsMemoryAndBakeLogAnchors() throws {
        let schema = RecipeAuditReport.jsonSchema
        let props = try #require(schema["properties"] as? [String: Any])
        let recSchema = try #require(props["recommendations"] as? [String: Any])
        let recDesc = try #require(recSchema["description"] as? String)
        #expect(recDesc.contains("0-4"))

        let sys = RecipeAuditPromptBuilder.buildSystemInstruction(for: .sourdoughPizza)
        #expect(sys.contains("Satisficing Deadbands & Pareto Neutrality"))
        #expect(sys.contains("0–4"))
        #expect(sys.contains("Healthy Style Envelope"))

        let tempMemURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("audit-mem-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempMemURL) }
        let memStore = AgentMemoryStore(fileURL: tempMemURL)
        let memories = [
            AgentMemoryItem(
                category: .flourObservation,
                title: "Caputo Cuizzeria Handles 70% Hydration Cleanly",
                content: "Tested 70% hydration over 36h cold retard with zero tearing.",
                linkedRecipeIDs: ["pizza-1"],
                importance: 5,
                isPinned: true,
                source: .bakeOutcome
            )
        ]

        let input = RecipeInput(flourGrams: 1000, waterPercent: 70, levainPercent: 18, saltPercent: 2.5, breadStyle: .sourdoughPizza)
        let solved = BakerMathSolver.solve(input)
        var logEval = BakeEvaluation()
        logEval.overallRating = 5
        logEval.whatWorkedWell = "Honeycomb cornicione and crisp leopard-spotted base"
        let bakeLog = BakeLogEntry(
            recipeID: "pizza-1",
            bakeNumber: 3,
            recipeSnapshot: BakedRecipeSnapshot(recipeName: "Sourdough Pizza", input: input),
            evaluation: logEval,
            coaching: BakeCoachingRecord(
                commitOutcome: CoachingCommitOutcome(
                    kind: .updatedRecipeInPlace,
                    targetRecipeID: "pizza-1",
                    targetRecipeName: "Sourdough Pizza",
                    summaryLines: ["Locked hydration at 70% with 18% stiff levain"]
                )
            )
        )

        let memBrief = RecipeAuditPromptBuilder.buildCompactAuditMemoryBrief(
            store: memStore,
            memories: memories,
            activeRecipeID: "pizza-1",
            activeFlourIDs: [],
            breadStyle: .sourdoughPizza
        )
        let bakeSummary = RecipeAuditPromptBuilder.buildLatestBakeAnchorSummary(for: bakeLog)

        let userPrompt = RecipeAuditPromptBuilder.buildUserPrompt(
            recipeName: "Sourdough Pizza",
            bakerNotes: "1. Mix: Target 24°C.\n2. Cold Retard: 36h at 4°C.",
            loafCount: 6,
            input: input,
            solved: solved,
            context: BakingContext(ambientTempC: "21°C", coldRetardTempC: "4°C"),
            memoryBrief: memBrief,
            latestBakeSummary: bakeSummary
        )

        #expect(userPrompt.contains("Caputo Cuizzeria Handles 70% Hydration Cleanly"))
        #expect(userPrompt.contains("Empirical Bench Anchor From Latest Baker's Log"))
        #expect(userPrompt.contains("Locked hydration at 70% with 18% stiff levain"))
    }

    // MARK: - 8. End-to-End Best-Fit Workflow: Sticky Carbon + Decision 2 Marginal Nitpick Short-Circuit

    @Test("Best-Fit Re-Audit Retains Sticky Carbon After 80% -> 76% Drop and Short-Circuits Ping-Pong + Nitpicks to Optimal")
    func endToEndStickyModelAndDecision2NitpickShortCircuit() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockConvergenceURLProtocol.self]
        let session = URLSession(configuration: config)

        let interactionsURL = URL(string: "https://mock.convergence.googleapis.com/v1/interactions/audit")!
        let decisionsURL = URL(string: "https://mock.convergence.googleapis.com/v1beta/decisions/audit")!
        let client = GeminiInteractionsClient(baseURL: interactionsURL, decisionsBaseURL: decisionsURL, session: session)

        final class Box<T>: @unchecked Sendable {
            private let lock = NSLock()
            private var items: [T] = []
            func append(_ v: T) { lock.lock(); items.append(v); lock.unlock() }
            func all() -> [T] { lock.lock(); defer { lock.unlock() }; return items }
        }
        let capturedInteractionModels = Box<String>()
        let capturedInputs = Box<String>()
        let capturedDecisionQuestions = Box<[String]>()

        let context = BakingContext(ambientTempC: "21°C", coldRetardTempC: "4°C")
        let notes = "1. Autolyse: 45 min.\n2. Bulk Fermentation: 4.5h to 55% rise.\n3. Shape & Cold Retard: 14h at 4°C.\n4. Bake: 250°C covered 20m, 220°C uncovered 20m."

        // Prior Check #1 ran at 80% hydration (complex -> Carbon!), and baker applied Carbon's 76% hydration patch + notes
        let run1Input = RecipeInput(flourGrams: 1000, waterPercent: 80.0, levainPercent: 20.0, saltPercent: 2.0)
        let run1Vec = AuditDecisionVector(input: run1Input, solved: BakerMathSolver.solve(run1Input), bakerNotes: notes, context: context)

        let run2Input = RecipeInput(flourGrams: 1000, waterPercent: 76.0, levainPercent: 20.0, saltPercent: 2.0)
        let run2Solved = BakerMathSolver.solve(run2Input)
        // Note: At 76% hydration with 1 flour & no specificQuestions, `isComplexRecipe` is now `false`!
        #expect(ModelRoutingPlan.isComplexRecipe(input: run2Input, solved: run2Solved, context: context) == false)

        let run2Vec = AuditDecisionVector(input: run2Input, solved: run2Solved, bakerNotes: notes, context: context)
        var trajectory = AuditTrajectory(scopeKey: "saved:sticky-carbon-1", recipeName: "Country Boule")
        trajectory.appendCheckpoint(AuditCheckpoint(
            runIndex: 1,
            modelUsed: .carbon,
            exogenousContext: AuditExogenousContext(input: run1Input, context: context),
            submittedVector: run1Vec,
            viability: .viableWithTweaks,
            verdictSummary: "Lower hydration from 80% to 76%.",
            recommendedPatches: [FormulaPatch(waterPercent: 76.0)],
            recommendedStepVector: run1Vec
        ))
        trajectory.recordAppliedAction(AppliedAuditAction(
            sourceRunIndex: 1,
            summary: "Hydration 76% + Revised Notes",
            formulaPatch: FormulaPatch(waterPercent: 76.0),
            appliedRevisedNotes: true,
            parameterDeltas: AppliedAuditAction.computeDeltas(from: run1Vec, to: run2Vec)
        ))

        // Stage 1 returns BOTH a numeric hydration ping-pong (76 -> 80%) AND a subjective prose nitpick!
        let stage1JSON = """
        {
          "verdict": {
            "summary": "Formula is balanced, with optional tweaks to hydration and dusting flour.",
            "viability": "viable_with_tweaks",
            "math_checks_out": true,
            "math_verification_note": "1000g flour, 760g water (76%).",
            "biggest_risk": "Judge bulk by 55% rise dome."
          },
          "benchmarks": [
            {
              "metric": "True Hydration",
              "submitted_value": "76.0%",
              "benchmark_range": "72% – 78%",
              "reference_source": "Tartine",
              "status": "on_target",
              "note": "On target."
            }
          ],
          "recommendations": [
            {
              "priority": "high",
              "category": "Hydration",
              "title": "Push hydration back up to 80%",
              "why_it_matters": "Wilder alveoli.",
              "actionable_alternative": "Increase water to 800 g (80%).",
              "formula_patch": { "water_percent": 80.0 }
            },
            {
              "priority": "low",
              "category": "Dusting",
              "title": "Swap rice flour dusting mix from 50/50 to 60/40",
              "why_it_matters": "Minor cosmetic crust preference.",
              "actionable_alternative": "Dust bannetons with 60% rice flour and 40% wheat flour.",
              "formula_patch": null
            }
          ],
          "missing_variables": [],
          "revised_baking_steps": [
            { "phase": "Autolyse", "instruction": "Autolyse 45 min." },
            { "phase": "Bulk Fermentation", "instruction": "Bulk 4.5h to 55% rise." }
          ]
        }
        """
        let escapedStage1 = stage1JSON
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\"", with: "\\\"")

        MockConvergenceURLProtocol.setHandler(for: interactionsURL) { request in
            if let body = Self.decodeBody(request) {
                if let m = body["model"] as? String { capturedInteractionModels.append(m) }
                if let inp = body["input"] as? String { capturedInputs.append(inp) }
            }
            let sse = """
            event: interaction.created
            data: {"interaction":{"id":"v1_sticky_carbon_2","status":"in_progress"},"event_type":"interaction.created"}

            event: step.delta
            data: {"index":0,"delta":{"text":"\(escapedStage1)","type":"text"},"event_type":"step.delta"}

            event: interaction.completed
            data: {"interaction":{"id":"v1_sticky_carbon_2","status":"completed","fallback_check":true,"steps":[{"type":"model_output","content":[{"type":"text","text":"\(escapedStage1)"}]}],"usage":{"total_input_tokens":800,"total_output_tokens":200,"total_thought_tokens":150,"total_tokens":1150}},"event_type":"interaction.completed"}

            event: done
            data: [DONE]

            """
            let resp = HTTPURLResponse(url: interactionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "text/event-stream"])!
            return (resp, Data(sse.utf8))
        }

        MockConvergenceURLProtocol.setHandler(for: decisionsURL) { request in
            if let body = Self.decodeBody(request),
               let qDict = body["questions"] as? [String: Any] {
                capturedDecisionQuestions.append(Array(qDict.keys).sorted())
            }
            let decisionJSON = """
            {
              "answers": {
                "contains_cyclic_reversal": { "type": "noul", "noul": 0.18, "confidence": 0.85 },
                "only_marginal_nitpicks": { "type": "noul", "noul": 0.88, "confidence": 0.86 }
              },
              "usage": { "total_input_tokens": 190, "total_output_tokens": 0, "total_tokens": 190 }
            }
            """
            let resp = HTTPURLResponse(url: decisionsURL, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "application/json"])!
            return (resp, Data(decisionJSON.utf8))
        }

        let result = try await client.auditRecipeWithBestFit(
            recipeName: "Country Boule",
            bakerNotes: notes,
            loafCount: 2,
            input: run2Input,
            solved: run2Solved,
            context: context,
            routingMode: .bestFit,
            apiKey: "test-key",
            auditTrajectory: trajectory
        )

        // 1. Model stickiness preserved Carbon instead of downgrading to Neon! And ZERO Stage 3 LLM patch calls were made!
        #expect(capturedInteractionModels.all() == ["gemini-4-carbon"])
        #expect(capturedInputs.all().first?.contains("Iterative Audit Lineage & Anti-Ping-Pong Guardrails (Check #2)") == true)

        // 2. Numeric hydration ping-pong was stripped BEFORE Stage 2, and Stage 2 evaluated `only_marginal_nitpicks` on the surviving prose nitpick!
        #expect(capturedDecisionQuestions.all().first?.contains("only_marginal_nitpicks") == true)
        #expect(capturedDecisionQuestions.all().first?.contains("contains_cyclic_reversal") == true)

        // 3. Final result is 100% converged optimal with 0 recommendations and nil revised steps!
        #expect(result.isConvergedOptimal == true)
        #expect(result.report.verdict.viability == .optimal)
        #expect(result.report.recommendations.isEmpty)
        #expect(result.report.revisedBakingSteps == nil)
        #expect(result.convergenceOutcome?.suppressedRecommendationTitles.count == 2)
    }

    private static func decodeBody(_ request: URLRequest) -> [String: Any]? {
        let data: Data? = {
            if let d = request.httpBody { return d }
            guard let stream = request.httpBodyStream else { return nil }
            stream.open()
            defer { stream.close() }
            var buf = Data()
            let chunkSize = 4096
            let ptr = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
            defer { ptr.deallocate() }
            while stream.hasBytesAvailable {
                let n = stream.read(ptr, maxLength: chunkSize)
                if n > 0 { buf.append(ptr, count: n) } else { break }
            }
            return buf
        }()
        guard let data, let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        return obj
    }
}

private final class MockConvergenceURLProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var handlers: [String: @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)] = [:]

    static func setHandler(
        for url: URL,
        _ block: @escaping @Sendable (URLRequest) throws -> (HTTPURLResponse, Data)
    ) {
        lock.lock()
        handlers[url.absoluteString] = block
        lock.unlock()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let key = request.url?.absoluteString ?? ""
        Self.lock.lock()
        let handler = Self.handlers[key]
        Self.lock.unlock()

        guard let handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (resp, data) = try handler(request)
            client?.urlProtocol(self, didReceive: resp, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}
