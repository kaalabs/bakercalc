import Testing
@testable import BakerCalcCore

@Suite("Baker's Math Solver Tests")
struct BakerMathSolverTests {

    private func approx(_ a: Double?, _ b: Double, accuracy: Double = 0.01) -> Bool {
        guard let a else { return false }
        return abs(a - b) <= accuracy
    }

    private func verifyMassConservation(_ result: SolvedRecipe) {
        guard let tf = result.totalFlour?.value,
              let tw = result.totalWater?.value,
              let nf = result.netFlour?.value,
              let nw = result.netWater?.value,
              let l = result.levainGrams?.value,
              let y = result.yeastGrams?.value,
              let s = result.saltGrams?.value,
              let d = result.totalDoughWeight?.value else {
            Issue.record("Missing solved values for mass conservation check")
            return
        }
        #expect(abs((tf + tw + y + s) - d) <= 0.001, "Master formula sum must equal Total Dough Weight")
        #expect(abs((nf + nw + l + y + s) - d) <= 0.001, "Net bowl mix sum must equal Total Dough Weight")
    }

    // MARK: - 1. Forward Calculation (Master Formula -> Net Dosages)

    @Test("Forward Country Sourdough with 100% Hydration Levain")
    func forwardCountrySourdough() {
        // SFBI / Hamelman standard example:
        // Total Flour = 1000g (100%), True Hydration = 73%, Levain = 20% @ 100% hydr, Salt = 2%
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterPercent: 73,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )

        let result = BakerMathSolver.solve(input)

        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 1000))
        #expect(approx(result.totalWater?.value, 730))
        #expect(approx(result.trueHydrationPercent?.value, 73))
        #expect(approx(result.levainGrams?.value, 200))
        #expect(approx(result.levainBreakdown?.flourGrams, 100))
        #expect(approx(result.levainBreakdown?.waterGrams, 100))
        #expect(approx(result.prefermentedFlourPercent, 10))

        // Net dosages distributed from levain:
        // Net Flour = 1000 - 100 = 900g; Net Water = 730 - 100 = 630g
        #expect(approx(result.netFlour?.value, 900))
        #expect(approx(result.netWater?.value, 630))
        #expect(approx(result.mixHydrationPercent, 70))

        // Total dough weight NEVER double-counts levain:
        // Total = 1000 + 730 + 0 + 20 = 1750g
        #expect(approx(result.totalDoughWeight?.value, 1750))
        #expect(approx(result.totalMassPercent, 175))
        verifyMassConservation(result)
    }

    @Test("Stiff Levain (60% Hydration) Distribution")
    func stiffLevain60PercentHydration() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterPercent: 68,
            levainPercent: 25,
            levainHydration: 60,
            saltPercent: 2.0
        )

        let result = BakerMathSolver.solve(input)

        #expect(result.status == .solved)
        #expect(approx(result.levainGrams?.value, 250))
        #expect(approx(result.levainBreakdown?.flourGrams, 156.25))
        #expect(approx(result.levainBreakdown?.waterGrams, 93.75))
        #expect(approx(result.prefermentedFlourPercent, 15.625))
        #expect(approx(result.netFlour?.value, 843.75))
        #expect(approx(result.netWater?.value, 586.25))
        #expect(approx(result.mixHydrationPercent, (586.25 / 843.75) * 100))
        verifyMassConservation(result)
    }

    @Test("Wet Levain (125% Hydration) Distribution")
    func wetLevain125PercentHydration() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterPercent: 75,
            levainGrams: 225,
            levainHydration: 125,
            saltPercent: 2.0
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.levainPercent?.value, 22.5))
        #expect(approx(result.levainBreakdown?.flourGrams, 100))
        #expect(approx(result.levainBreakdown?.waterGrams, 125))
        #expect(approx(result.netFlour?.value, 900))
        #expect(approx(result.netWater?.value, 625))
        verifyMassConservation(result)
    }

    // MARK: - 2. Solving Any Missing Variable Backwards

    @Test("Solve Missing Flour from Water Grams and Hydration %")
    func solveMissingFlourFromWater() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            waterGrams: 750,
            waterPercent: 75,
            yeastGrams: 2,
            levainGrams: 200,
            levainHydration: 100,
            saltGrams: 20
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 1000))
        #expect(result.totalFlour?.origin == .calculated)
        #expect(approx(result.levainPercent?.value, 20))
        #expect(approx(result.yeastPercent?.value, 0.2, accuracy: 0.001))
        #expect(approx(result.saltPercent?.value, 2.0))
        #expect(approx(result.netFlour?.value, 900))
        #expect(approx(result.netWater?.value, 650))
        verifyMassConservation(result)
    }

    @Test("Solve Missing Flour from Levain Grams and Levain %")
    func solveMissingFlourFromLevain() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            waterPercent: 75,
            yeastPercent: 0.5,
            levainGrams: 200,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 1000))
        #expect(approx(result.totalWater?.value, 750))
        #expect(approx(result.yeastGrams?.value, 5))
        #expect(approx(result.saltGrams?.value, 20))
        #expect(approx(result.netFlour?.value, 900))
        #expect(approx(result.netWater?.value, 650))
        verifyMassConservation(result)
    }

    @Test("Solve Missing Flour from Yeast Grams and Yeast %")
    func solveMissingFlourFromYeast() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            waterPercent: 68,
            yeastGrams: 7,
            yeastPercent: 0.7,
            saltPercent: 2.0
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 1000))
        #expect(approx(result.totalWater?.value, 680))
        #expect(approx(result.saltGrams?.value, 20))
        #expect(approx(result.levainGrams?.value, 0))
        #expect(approx(result.netFlour?.value, 1000))
        #expect(approx(result.netWater?.value, 680))
        verifyMassConservation(result)
    }

    @Test("Scale Backwards from 15 kg Target Commercial Dough Weight")
    func scaleBackwardsFromTargetDoughWeight() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            waterPercent: 73,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2,
            targetDoughWeight: 15000
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 15000.0 / 1.75))
        #expect(approx(result.totalWater?.value, (15000.0 / 1.75) * 0.73))
        #expect(approx(result.levainGrams?.value, (15000.0 / 1.75) * 0.20))
        #expect(approx(result.netFlour?.value, 7714.29, accuracy: 0.05))
        #expect(approx(result.netWater?.value, 5400.0, accuracy: 0.05))
        #expect(approx(result.totalDoughWeight?.value, 15000))
        verifyMassConservation(result)
    }

    @Test("Solve Missing Water from Target Dough Weight")
    func solveMissingWaterFromTargetDoughWeight() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            yeastGrams: 2,
            levainGrams: 200,
            levainHydration: 100,
            saltGrams: 20,
            targetDoughWeight: 1752
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalWater?.value, 730))
        #expect(approx(result.trueHydrationPercent?.value, 73))
        #expect(approx(result.netWater?.value, 630))
        verifyMassConservation(result)
    }

    @Test("Solve Missing Yeast from Target Dough Weight")
    func solveMissingYeastFromTargetDoughWeight() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterGrams: 700,
            saltGrams: 20,
            targetDoughWeight: 1725
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.yeastGrams?.value, 5))
        #expect(approx(result.yeastPercent?.value, 0.5, accuracy: 0.001))
        verifyMassConservation(result)
    }

    // MARK: - 3. Final Mix (Net) Input Basis Mode

    @Test("Final Mix (Net) Mode Computes True Totals and True Hydration")
    func netMixModeComputesTrueTotals() {
        // SFBI bench example:
        // Bowl has 1000g main flour, 700g main water, 200g levain (100% hydr), 20g salt.
        let input = RecipeInput(
            inputBasis: .netMix,
            flourGrams: 1000,
            waterGrams: 700,
            levainGrams: 200,
            levainHydration: 100,
            saltGrams: 20
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.netFlour?.value, 1000))
        #expect(approx(result.netWater?.value, 700))
        #expect(approx(result.totalFlour?.value, 1100))
        #expect(approx(result.totalWater?.value, 800))
        #expect(approx(result.trueHydrationPercent?.value, (800.0 / 1100.0) * 100.0))
        #expect(approx(result.mixHydrationPercent, 70.0))
        #expect(approx(result.levainPercent?.value, (200.0 / 1100.0) * 100.0))
        #expect(approx(result.prefermentedFlourPercent, (100.0 / 1100.0) * 100.0))
        #expect(approx(result.totalDoughWeight?.value, 1920))
        verifyMassConservation(result)
    }

    @Test("Final Mix (Net) Mode Solves Backwards from Net Flour and Levain %")
    func netMixModeSolveFromNetFlourAndLevainPct() {
        let input = RecipeInput(
            inputBasis: .netMix,
            flourGrams: 900,
            waterPercent: 73,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 1000))
        #expect(approx(result.levainGrams?.value, 200))
        #expect(approx(result.totalWater?.value, 730))
        #expect(approx(result.netWater?.value, 630))
        verifyMassConservation(result)
    }

    @Test("Final Mix (Net) Mode Solves from Net Water, True Hydration, and Levain %")
    func netMixModeSolveFromNetWaterHydrationLevainPct() {
        let input = RecipeInput(
            inputBasis: .netMix,
            waterGrams: 630,
            waterPercent: 73,
            levainPercent: 20,
            levainHydration: 100
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .solved)
        #expect(approx(result.totalFlour?.value, 1000))
        #expect(approx(result.netFlour?.value, 900))
        #expect(approx(result.levainGrams?.value, 200))
        #expect(approx(result.totalWater?.value, 730))
        verifyMassConservation(result)
    }

    // MARK: - 4. Yeast Conversions (1 : 1.25 : 3)

    @Test("Professional Yeast Conversion Ratios (1 : 1.25 : 3)")
    func yeastConversionRatios() {
        #expect(approx(YeastType.instantDry.convert(10, to: .activeDry), 12.5, accuracy: 0.001))
        #expect(approx(YeastType.instantDry.convert(10, to: .fresh), 30.0, accuracy: 0.001))
        #expect(approx(YeastType.activeDry.convert(12.5, to: .instantDry), 10.0, accuracy: 0.001))
        #expect(approx(YeastType.activeDry.convert(12.5, to: .fresh), 30.0, accuracy: 0.001))
        #expect(approx(YeastType.fresh.convert(30, to: .instantDry), 10.0, accuracy: 0.001))
        #expect(approx(YeastType.fresh.convert(30, to: .activeDry), 12.5, accuracy: 0.001))
    }

    // MARK: - 5. Validation, Conflicts & Edge Cases

    @Test("Detect Impossible Negative Net Water")
    func detectImpossibleNegativeNetWater() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 500,
            waterGrams: 300,
            levainGrams: 700,
            levainHydration: 100
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .invalid)
        #expect(result.errors.contains { $0.id == "negative-net-water" })
    }

    @Test("Detect Conflicting Over-Constrained Inputs")
    func detectConflictingInputs() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            flourGrams: 1000,
            waterGrams: 700,
            waterPercent: 80
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .invalid)
        #expect(result.errors.contains { $0.id == "conflict-water-pct" })
    }

    @Test("Needs Weight Anchor When Only Percentages Provided")
    func needsWeightAnchor() {
        let input = RecipeInput(
            inputBasis: .totalFormula,
            waterPercent: 75,
            yeastPercent: 0.2,
            levainPercent: 20,
            levainHydration: 100,
            saltPercent: 2.0
        )

        let result = BakerMathSolver.solve(input)
        #expect(result.status == .needsWeightAnchor)
        #expect(approx(result.totalMassPercent, 177.2))
        #expect(approx(result.prefermentedFlourPercent, 10.0))
        #expect(!result.isPrintable)
    }

    @Test("Representative Saved Formulas Solve Cleanly with Mass Conservation")
    func representativeFormulasSolveCleanly() {
        let samples: [(String, RecipeInput)] = [
            ("Country Sourdough", RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 75, yeastType: .instantDry, levainPercent: 20, levainHydration: 100, saltPercent: 2.0)),
            ("Hybrid Country Loaf", RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 72, yeastPercent: 0.2, yeastType: .instantDry, levainPercent: 20, levainHydration: 100, saltPercent: 2.0)),
            ("Stiff Levain", RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 68, yeastType: .instantDry, levainPercent: 25, levainHydration: 60, saltPercent: 2.0)),
            ("Straight Baguette", RecipeInput(inputBasis: .totalFormula, flourGrams: 1000, waterPercent: 68, yeastPercent: 0.5, yeastType: .instantDry, levainHydration: 100, saltPercent: 2.0)),
            ("Target Dough Batch", RecipeInput(inputBasis: .totalFormula, waterPercent: 75, yeastType: .instantDry, levainPercent: 20, levainHydration: 100, saltPercent: 2.0, targetDoughWeight: 1800))
        ]
        for (name, input) in samples {
            let result = BakerMathSolver.solve(input)
            #expect(result.status == .solved, "Formula \(name) failed to solve")
            #expect(result.errors.isEmpty, "Formula \(name) reported errors")
            #expect(result.isPrintable, "Formula \(name) should be printable")
            verifyMassConservation(result)
        }
    }
}
