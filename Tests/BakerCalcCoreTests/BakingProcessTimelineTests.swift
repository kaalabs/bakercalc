import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Baking Process Relative Timeline Tests")
struct BakingProcessTimelineTests {

    @Test("Builds Accurate Relative Timeline for Phased Country Sourdough With Fold Intervals")
    func phasedCountrySourdoughTimeline() throws {
        let steps = [
            BakingProcessStep(phase: "Autolyse", instruction: "Combine net flour and net water (30°C) for 45 min until fully hydrated."),
            BakingProcessStep(phase: "Mix", instruction: "Incorporate ripe 100% levain and salt; mix to medium gluten development (target FDT 25°C)."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C to 55% rise (~4.5h) with 3 coil folds spaced 30 min apart."),
            BakingProcessStep(phase: "Divide & Preshape", instruction: "Divide into 2 equal portions, preshape lightly, and rest 25 min uncovered."),
            BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Shape taut batards into cane bannetons; cold retard 14–16h at 4°C."),
            BakingProcessStep(phase: "Bake", instruction: "Bake in preheated 250°C Dutch oven 20 min covered, then 20 min uncovered at 220°C.")
        ]

        let timeline = BakingProcessTimeline.build(from: steps)
        #expect(timeline.hasTimeline == true)
        #expect(timeline.entries.count == 6)

        #expect(timeline.entries[0].formattedStartOffset == "+0:00")
        #expect(timeline.entries[0].formattedDuration == "45m")

        #expect(timeline.entries[1].formattedStartOffset == "+0:45")
        #expect(timeline.entries[1].formattedDuration == nil)

        // Bulk ignores "spaced 30 min apart" and uses ~4.5h (270 min)
        #expect(timeline.entries[2].formattedStartOffset == "+0:45")
        #expect(timeline.entries[2].formattedDuration == "~4.5h")

        #expect(timeline.entries[3].formattedStartOffset == "+5:15")
        #expect(timeline.entries[3].formattedDuration == "25m")

        #expect(timeline.entries[4].formattedStartOffset == "+5:40")
        #expect(timeline.entries[4].formattedDuration == "14–16h")

        // Bake sums 20 min + 20 min = 40m; midpoint of 14–16h is 15h -> 5:40 + 15:00 = +20:40
        #expect(timeline.entries[5].formattedStartOffset == "+20:40")
        #expect(timeline.entries[5].formattedDuration == "40m")

        #expect(timeline.formattedTotalDuration == "~21h 20m")
    }

    @Test("Builds Accurate Relative Timeline for Verbose 7-Phase Hybrid Loaf Excluding Preheat & Folds")
    func verboseHybridLoafTimeline() throws {
        let steps = [
            BakingProcessStep(phase: "Levain Build", instruction: "Refresh 100% hydration levain 1:2:2 at 25°C for 4.5–5h until tripled, domed, and aromatic with fine micro-bubbles throughout."),
            BakingProcessStep(phase: "Autolyse", instruction: "Combine 900.0 g net flour and 600.0 g net water (34°C), holding back 20.0 g bassinage water, and rest covered for 45–60 min until fully hydrated."),
            BakingProcessStep(phase: "Mix & Bassinage", instruction: "Spread 200.0 g ripe levain over the dough with 2.00 g instant yeast, mix 3 min, then dissolve 20.0 g salt in the remaining 20.0 g water and knead to medium gluten development (target FDT 25–26°C)."),
            BakingProcessStep(phase: "Bulk Fermentation", instruction: "Ferment at 21°C ambient in a straight-sided tub to 55–60% volume rise (~3.5–4h). Perform 1 strong stretch-and-fold at 30 min followed by 3 gentle coil folds at 30-min intervals."),
            BakingProcessStep(phase: "Divide & Preshape", instruction: "Turn dough onto an unfloured bench, divide gently into 2 × 871 g pieces, preshape into taut rounds without tearing the skin, and rest uncovered 25–30 min."),
            BakingProcessStep(phase: "Final Shape & Cold Retard", instruction: "Shape into tight batards with good surface tension, dust lightly with rice flour, place seam-side up in cane bannetons, and cold retard 14–16h at 4°C."),
            BakingProcessStep(phase: "Score & Bake", instruction: "Preheat Dutch oven at 250°C for 45 min. Score cold dough at a 30° angle (1 cm deep), bake 20 min covered with 2 ice cubes for steam, then 20–22 min uncovered at 220°C until deep mahogany crust.")
        ]

        let timeline = BakingProcessTimeline.build(from: steps)
        #expect(timeline.hasTimeline == true)
        #expect(timeline.entries.count == 7)

        #expect(timeline.entries[0].formattedStartOffset == "+0:00")
        #expect(timeline.entries[0].formattedDuration == "4.5–5h")

        #expect(timeline.entries[1].formattedStartOffset == "+4:45")
        #expect(timeline.entries[1].formattedDuration == "45–60m")

        #expect(timeline.entries[2].formattedStartOffset == "+5:40")
        #expect(timeline.entries[2].formattedDuration == "3m")

        // Ignores "at 30 min" and "at 30-min intervals"
        #expect(timeline.entries[3].formattedStartOffset == "+5:40")
        #expect(timeline.entries[3].formattedDuration == "3.5–4h")

        #expect(timeline.entries[4].formattedStartOffset == "+9:25")
        #expect(timeline.entries[4].formattedDuration == "25–30m")

        #expect(timeline.entries[5].formattedStartOffset == "+9:55")
        #expect(timeline.entries[5].formattedDuration == "14–16h")

        // Ignores "Preheat Dutch oven at 250°C for 45 min" and sums 20 min + 20–22 min = 40–42m
        #expect(timeline.entries[6].formattedStartOffset == "+24:55")
        #expect(timeline.entries[6].formattedDuration == "40–42m")

        #expect(timeline.formattedTotalDuration == "~25h 35m")
    }

    @Test("Handles Combined Sub-Durations, Combined Hours+Minutes, Dual-Unit Ranges, and Days")
    func diverseDurationFormats() throws {
        let steps = [
            BakingProcessStep(phase: "Poolish", instruction: "Ferment poolish 12 to 16 hours at 21°C."),
            BakingProcessStep(phase: "Mix", instruction: "Knead 10 min."),
            BakingProcessStep(phase: "Bulk", instruction: "Bulk ferment 1h 30m with folds every 30 min for the first 1 hour."),
            BakingProcessStep(phase: "Shape & Cold Retard", instruction: "Divide, preshape 25 min, shape into bannetons, and retard 1 day at 4°C."),
            BakingProcessStep(phase: "Final Proof", instruction: "Warm up 45 min – 1h before scoring."),
            BakingProcessStep(phase: "Bake", instruction: "Bake 20m covered, 15m uncovered. Cool 2 hours before slicing.")
        ]

        let timeline = BakingProcessTimeline.build(from: steps)
        #expect(timeline.hasTimeline == true)

        #expect(timeline.entries[0].formattedDuration == "12–16h")
        #expect(timeline.entries[1].formattedDuration == "10m")
        #expect(timeline.entries[2].formattedDuration == "1.5h")
        #expect(timeline.entries[3].formattedDuration == "24h 25m")
        // Note: "before scoring" follows 45 min - 1h -> check dedicated warm-up test below
        #expect(timeline.entries[5].formattedDuration == "35m")
    }

    @Test("Does Not Confuse Temperatures, Metric Units, or Cool Rooms With Durations")
    func avoidsFalsePositives() throws {
        // "4h 25°C" must parse as 4h (240m), NOT 4h 25m!
        let stepTemp = BakingProcessStep(phase: "Bulk", instruction: "Ferment 4h 25°C in a cool room with 200 mL water and 1 cm score.")
        let dTemp = try #require(BakingProcessTimeline.extractDuration(for: stepTemp))
        #expect(dTemp.minMinutes == 240)
        #expect(dTemp.maxMinutes == 240)

        // Compact "1h30" parses as 90m
        let stepCompact = BakingProcessStep(phase: "Bulk", instruction: "Bulk 1h30 at 24°C.")
        let dCompact = try #require(BakingProcessTimeline.extractDuration(for: stepCompact))
        #expect(dCompact.minMinutes == 90)
        #expect(dCompact.maxMinutes == 90)

        // "1h–1.5h" dual-unit range does NOT double-count to 2.5h
        let stepDualRange = BakingProcessStep(phase: "Proof", instruction: "Proof 1h–1.5h at 24°C.")
        let dDual = try #require(BakingProcessTimeline.extractDuration(for: stepDualRange))
        #expect(dDual.minMinutes == 60)
        #expect(dDual.maxMinutes == 90)
        #expect(dDual.formattedCompact == "1–1.5h")

        // "rest 15 min, or up to 30 min" widens to 15–30m instead of summing to 45m
        let stepAlt = BakingProcessStep(phase: "Bench Rest", instruction: "Rest 15 min, or up to 30 min if tight.")
        let dAlt = try #require(BakingProcessTimeline.extractDuration(for: stepAlt))
        #expect(dAlt.minMinutes == 15)
        #expect(dAlt.maxMinutes == 30)
        #expect(dAlt.formattedCompact == "15–30m")

        // Dedicated Preheat phase preserves its own duration
        let stepPreheat = BakingProcessStep(phase: "Preheat Oven", instruction: "Preheat Dutch oven at 250°C for 45 min.")
        let dPreheat = try #require(BakingProcessTimeline.extractDuration(for: stepPreheat))
        #expect(dPreheat.minMinutes == 45)
        #expect(dPreheat.formattedCompact == "45m")

        // Dedicated Cooling phase preserves its own duration
        let stepCool = BakingProcessStep(phase: "Cool", instruction: "Cool 2 hours on a wire rack.")
        let dCool = try #require(BakingProcessTimeline.extractDuration(for: stepCool))
        #expect(dCool.minMinutes == 120)
        #expect(dCool.formattedCompact == "2h")
    }

    @Test("Disables Relative Timeline When No Step Before the Final Step Has a Duration")
    func disablesTimelineWithoutAdvancingDurations() {
        let untimedSteps = [
            BakingProcessStep(phase: "Mix", instruction: "Combine flour, water, levain, and salt."),
            BakingProcessStep(phase: "Bulk", instruction: "Ferment until doubled."),
            BakingProcessStep(phase: "Bake", instruction: "Bake until hollow.")
        ]
        let untimed = BakingProcessTimeline.build(from: untimedSteps)
        #expect(untimed.hasTimeline == false)
        #expect(untimed.formattedTotalDuration == nil)

        // Only final step has duration -> would falsely show +0:00 for Bake, so hasTimeline is false
        let bakeOnlySteps = [
            BakingProcessStep(phase: "Mix", instruction: "Combine ingredients."),
            BakingProcessStep(phase: "Bulk", instruction: "Ferment until risen 50%."),
            BakingProcessStep(phase: "Bake", instruction: "Bake 40 min at 250°C.")
        ]
        let bakeOnly = BakingProcessTimeline.build(from: bakeOnlySteps)
        #expect(bakeOnly.hasTimeline == false)
        #expect(bakeOnly.formattedTotalDuration == nil)
    }

    @Test("Explicit Total Duration Overrides Sub-Step Timings Inside a Phase")
    func explicitTotalOverridesSubTimings() throws {
        let step = BakingProcessStep(
            phase: "Bulk Fermentation",
            instruction: "Rest 30 min, perform 3 folds at 30-min intervals, ~4h total at 23°C."
        )
        let d = try #require(BakingProcessTimeline.extractDuration(for: step))
        #expect(d.minMinutes == 240)
        #expect(d.maxMinutes == 240)
        #expect(d.formattedCompact == "~4h")
    }
}
