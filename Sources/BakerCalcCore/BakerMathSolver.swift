import Foundation

/// Bidirectional algebraic constraint solver for professional Baker's Math (SFBI / Hamelman standards).
public enum BakerMathSolver {

    private static let epsilon: Double = 1e-9

    public static func solve(_ input: RecipeInput) -> SolvedRecipe {
        var issues: [ValidationIssue] = []

        // 1. Validate raw non-negativity & finiteness
        func validateNonNegative(_ value: Double?, name: String) -> Bool {
            guard let value else { return true }
            if !value.isFinite {
                issues.append(ValidationIssue(
                    id: "invalid-\(name)",
                    severity: .error,
                    title: "Invalid \(name)",
                    detail: "\(name) must be a valid finite number."
                ))
                return false
            }
            if value < 0 {
                issues.append(ValidationIssue(
                    id: "negative-\(name)",
                    severity: .error,
                    title: "Negative \(name)",
                    detail: "\(name) cannot be negative."
                ))
                return false
            }
            return true
        }

        let validInputs = [
            validateNonNegative(input.flourGrams, name: "Flour"),
            validateNonNegative(input.waterGrams, name: "Water"),
            validateNonNegative(input.waterPercent, name: "Water %"),
            validateNonNegative(input.yeastGrams, name: "Yeast"),
            validateNonNegative(input.yeastPercent, name: "Yeast %"),
            validateNonNegative(input.levainGrams, name: "Levain"),
            validateNonNegative(input.levainPercent, name: "Levain %"),
            validateNonNegative(input.levainHydration, name: "Levain Hydration %"),
            validateNonNegative(input.saltGrams, name: "Salt"),
            validateNonNegative(input.saltPercent, name: "Salt %"),
            validateNonNegative(input.targetDoughWeight, name: "Target Dough Weight")
        ].allSatisfy { $0 }

        if let flour = input.flourGrams, flour <= 0, input.inputBasis == .totalFormula {
            issues.append(ValidationIssue(
                id: "zero-total-flour",
                severity: .error,
                title: "Total Flour Must Be Greater Than Zero",
                detail: "In baker's math, Total Flour is the 100% baseline and must be positive."
            ))
        }
        if let target = input.targetDoughWeight, target <= 0 {
            issues.append(ValidationIssue(
                id: "zero-target-dough",
                severity: .error,
                title: "Target Dough Weight Must Be Positive",
                detail: "Enter a positive target total dough weight in grams."
            ))
        }

        if !validInputs || !issues.isEmpty {
            return makeEmptyResult(input: input, status: .invalid, issues: issues)
        }

        // Levain component fractions:
        // Levain = Levain Flour + Levain Water, where Levain Water = Levain Flour * (H_L / 100)
        let hL = input.levainHydration / 100.0
        let levainFlourFraction = 1.0 / (1.0 + hL)
        let levainWaterFraction = hL / (1.0 + hL)

        // 2. Initialize mutable solver state
        var totalFlour: Double? = (input.inputBasis == .totalFormula) ? input.flourGrams : nil
        var netFlour: Double? = (input.inputBasis == .netMix) ? input.flourGrams : nil

        var totalWater: Double? = (input.inputBasis == .totalFormula) ? input.waterGrams : nil
        var netWater: Double? = (input.inputBasis == .netMix) ? input.waterGrams : nil
        var waterPct: Double? = input.waterPercent

        var yeastGrams: Double? = input.yeastGrams
        var yeastPct: Double? = input.yeastPercent

        var levainGrams: Double? = input.levainGrams
        var levainPct: Double? = input.levainPercent

        var saltGrams: Double? = input.saltGrams
        var saltPct: Double? = input.saltPercent

        var totalDough: Double? = input.targetDoughWeight

        // Track origins
        var yeastDefaultedZero = false
        var levainDefaultedZero = false
        var saltDefaultedZero = false

        // 3. Apply explicit zero equivalences (0 g <-> 0 %)
        if yeastGrams == 0, yeastPct == nil { yeastPct = 0 }
        if yeastPct == 0, yeastGrams == nil { yeastGrams = 0 }
        if levainGrams == 0, levainPct == nil { levainPct = 0 }
        if levainPct == 0, levainGrams == nil { levainGrams = 0 }
        if saltGrams == 0, saltPct == nil { saltPct = 0 }
        if saltPct == 0, saltGrams == nil { saltGrams = 0 }

        // 4. Smart defaulting for blank optional ingredients (Levain, Yeast, Salt)
        let waterUnspecified = (input.waterGrams == nil && input.waterPercent == nil)
        let yeastUnspecified = (input.yeastGrams == nil && input.yeastPercent == nil)
        let levainUnspecified = (input.levainGrams == nil && input.levainPercent == nil)
        let saltUnspecified = (input.saltGrams == nil && input.saltPercent == nil)

        // Special Net-Mix case: Net Flour + Net Water + Target Dough (without hydration %) can solve for missing Levain
        let canSolveLevainFromNetMixDough = (
            input.inputBasis == .netMix &&
            levainUnspecified &&
            totalDough != nil &&
            netFlour != nil &&
            netWater != nil &&
            waterPct == nil
        )

        if levainUnspecified && !canSolveLevainFromNetMixDough {
            levainGrams = 0
            levainPct = 0
            levainDefaultedZero = true
        }

        let hasDirectFlourAnchor = (
            input.flourGrams != nil ||
            (input.waterGrams != nil && (input.waterPercent ?? 0) > epsilon) ||
            (input.levainGrams != nil && (input.levainPercent ?? 0) > epsilon) ||
            (input.yeastGrams != nil && (input.yeastPercent ?? 0) > epsilon) ||
            (input.saltGrams != nil && (input.saltPercent ?? 0) > epsilon)
        )

        if totalDough != nil && hasDirectFlourAnchor {
            if waterUnspecified {
                // Leave water unsolved so targetDoughWeight can solve it; default blank yeast & salt to 0
                if yeastUnspecified {
                    yeastGrams = 0
                    yeastPct = 0
                    yeastDefaultedZero = true
                }
                if saltUnspecified {
                    saltGrams = 0
                    saltPct = 0
                    saltDefaultedZero = true
                }
            } else if yeastUnspecified {
                // Leave yeast unsolved so targetDoughWeight can solve it; default blank salt to 0
                if saltUnspecified {
                    saltGrams = 0
                    saltPct = 0
                    saltDefaultedZero = true
                }
            }
            // Else if only salt is unspecified, leave salt unsolved so targetDoughWeight solves it!
        } else {
            // Either no target dough weight, or target dough weight is needed to scale Total Flour backwards:
            // blank optional yeast or salt defaults to 0 (e.g. pure sourdough or unsalted formula).
            if yeastUnspecified {
                yeastGrams = 0
                yeastPct = 0
                yeastDefaultedZero = true
            }
            if saltUnspecified {
                saltGrams = 0
                saltPct = 0
                saltDefaultedZero = true
            }
        }

        // Helper to set an optional Double if nil, returning true if changed
        @discardableResult
        func assignIfNil(_ target: inout Double?, _ value: Double) -> Bool {
            guard target == nil, value.isFinite else { return false }
            target = value
            return true
        }

        // 5. Fixed-point algebraic constraint propagation
        var conflictDuringSolve = false

        for _ in 0..<24 {
            var changed = false

            // Rule A: Direct anchor for Total Flour from any (grams, pct) pair where pct > 0
            if totalFlour == nil {
                if let w = totalWater, let p = waterPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, w / (p / 100.0)) || changed
                } else if let l = levainGrams, let p = levainPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, l / (p / 100.0)) || changed
                } else if let y = yeastGrams, let p = yeastPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, y / (p / 100.0)) || changed
                } else if let s = saltGrams, let p = saltPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, s / (p / 100.0)) || changed
                }
            }

            // Rule B: Net <-> Total Flour & Water via known Levain grams
            if let l = levainGrams {
                let fL = l * levainFlourFraction
                let wL = l * levainWaterFraction

                if let tf = totalFlour {
                    changed = assignIfNil(&netFlour, tf - fL) || changed
                } else if let nf = netFlour {
                    changed = assignIfNil(&totalFlour, nf + fL) || changed
                }

                if let tw = totalWater {
                    changed = assignIfNil(&netWater, tw - wL) || changed
                } else if let nw = netWater {
                    changed = assignIfNil(&totalWater, nw + wL) || changed
                }
            }

            // Rule C: Net Flour + Levain % -> Total Flour
            // F_net = F_total * (1 - (p_L / 100) * f_L)
            if totalFlour == nil, let nf = netFlour, let pL = levainPct {
                let pffRatio = (pL / 100.0) * levainFlourFraction
                let denom = 1.0 - pffRatio
                if denom > epsilon {
                    changed = assignIfNil(&totalFlour, nf / denom) || changed
                } else if nf > epsilon {
                    issues.append(ValidationIssue(
                        id: "impossible-pff-net-flour",
                        severity: .error,
                        title: "Impossible Levain Percentage",
                        detail: "Pre-fermented flour (\(WeightRoundingMode.formatPercent(pffRatio * 100))) cannot be 100% or higher when Net Flour is greater than 0 g."
                    ))
                    conflictDuringSolve = true
                    break
                }
            }

            // Rule D: Net Water + True Hydration % + Levain % -> Total Flour
            // W_net = F_total * (p_W/100 - (p_L/100) * w_L)
            if totalFlour == nil, let nw = netWater, let pW = waterPct, let pL = levainPct {
                let coeff = (pW / 100.0) - (pL / 100.0) * levainWaterFraction
                if coeff > epsilon {
                    changed = assignIfNil(&totalFlour, nw / coeff) || changed
                } else if nw > epsilon {
                    issues.append(ValidationIssue(
                        id: "impossible-net-water-hydration",
                        severity: .error,
                        title: "Impossible Hydration With Levain",
                        detail: "Levain contributes more water (\(WeightRoundingMode.formatPercent(pL * levainWaterFraction)) of flour) than the specified True Hydration (\(WeightRoundingMode.formatPercent(pW)))."
                    ))
                    conflictDuringSolve = true
                    break
                }
            }

            // Rule E: Total Flour known -> derive missing grams from % or missing % from grams
            if let tf = totalFlour, tf > epsilon {
                if let pW = waterPct {
                    changed = assignIfNil(&totalWater, tf * (pW / 100.0)) || changed
                } else if let tw = totalWater {
                    changed = assignIfNil(&waterPct, (tw / tf) * 100.0) || changed
                }

                if let pL = levainPct {
                    changed = assignIfNil(&levainGrams, tf * (pL / 100.0)) || changed
                } else if let l = levainGrams {
                    changed = assignIfNil(&levainPct, (l / tf) * 100.0) || changed
                }

                if let pY = yeastPct {
                    changed = assignIfNil(&yeastGrams, tf * (pY / 100.0)) || changed
                } else if let y = yeastGrams {
                    changed = assignIfNil(&yeastPct, (y / tf) * 100.0) || changed
                }

                if let pS = saltPct {
                    changed = assignIfNil(&saltGrams, tf * (pS / 100.0)) || changed
                } else if let s = saltGrams {
                    changed = assignIfNil(&saltPct, (s / tf) * 100.0) || changed
                }
            }

            // Rule F: Total Dough Weight equations
            // Core Professional Rule: D = Total Flour + Total Water + Yeast + Salt
            // (Levain is NEVER double-counted because Levain = Levain Flour + Levain Water!)
            if let tf = totalFlour, let tw = totalWater, let y = yeastGrams, let s = saltGrams {
                changed = assignIfNil(&totalDough, tf + tw + y + s) || changed
            }

            // F2: Solve Total Flour backwards from Target Dough Weight + known percentages & fixed weights
            if totalFlour == nil, let d = totalDough {
                var multiplier = 1.0 // Total Flour = 100%
                var fixedSum = 0.0
                var allMassKnown = true

                // Water contribution
                if let tw = totalWater {
                    fixedSum += tw
                } else if let pW = waterPct {
                    multiplier += pW / 100.0
                } else if let nw = netWater, let pL = levainPct {
                    // Total Water = Net Water + F_total * (pL/100) * wL
                    fixedSum += nw
                    multiplier += (pL / 100.0) * levainWaterFraction
                } else {
                    allMassKnown = false
                }

                // Yeast contribution
                if let y = yeastGrams {
                    fixedSum += y
                } else if let pY = yeastPct {
                    multiplier += pY / 100.0
                } else {
                    allMassKnown = false
                }

                // Salt contribution
                if let s = saltGrams {
                    fixedSum += s
                } else if let pS = saltPct {
                    multiplier += pS / 100.0
                } else {
                    allMassKnown = false
                }

                if allMassKnown && multiplier > epsilon {
                    let solvedFlour = (d - fixedSum) / multiplier
                    changed = assignIfNil(&totalFlour, solvedFlour) || changed
                }
            }

            // F3: Solve a single missing mass ingredient from Target Dough Weight when Total Flour is known
            if let d = totalDough, let tf = totalFlour {
                if totalWater == nil, let y = yeastGrams, let s = saltGrams {
                    changed = assignIfNil(&totalWater, d - tf - y - s) || changed
                } else if yeastGrams == nil, let tw = totalWater, let s = saltGrams {
                    changed = assignIfNil(&yeastGrams, d - tf - tw - s) || changed
                } else if saltGrams == nil, let tw = totalWater, let y = yeastGrams {
                    changed = assignIfNil(&saltGrams, d - tf - tw - y) || changed
                }
            }

            // F4: Special Net Mix solve for Levain when Net Flour, Net Water, Yeast, Salt, Target Dough are all known
            if canSolveLevainFromNetMixDough,
               levainGrams == nil,
               let d = totalDough,
               let nf = netFlour,
               let nw = netWater,
               let y = yeastGrams,
               let s = saltGrams {
                changed = assignIfNil(&levainGrams, d - nf - nw - y - s) || changed
            }

            if !changed {
                break
            }
        }

        if conflictDuringSolve {
            return makeEmptyResult(input: input, status: .invalid, issues: issues)
        }

        // 6. Post-solve consistency verification against ALL explicit user inputs
        func approxEqual(_ a: Double, _ b: Double) -> Bool {
            let tol = max(0.02, 0.005 * max(abs(a), abs(b)))
            return abs(a - b) <= tol
        }

        if let tf = totalFlour {
            if tf <= epsilon {
                issues.append(ValidationIssue(
                    id: "nonpositive-solved-flour",
                    severity: .error,
                    title: "Impossible Formula",
                    detail: "Calculated Total Flour is \(String(format: "%.1f", tf)) g (must be greater than 0 g). Check Target Dough Weight and ingredient weights."
                ))
            }

            if input.inputBasis == .totalFormula, let userF = input.flourGrams, !approxEqual(tf, userF) {
                issues.append(ValidationIssue(
                    id: "conflict-total-flour",
                    severity: .error,
                    title: "Conflicting Total Flour",
                    detail: "Entered Total Flour (\(formatNum(userF)) g) conflicts with other inputs that imply \(formatNum(tf)) g."
                ))
            }
            if input.inputBasis == .netMix, let userNF = input.flourGrams, let nf = netFlour, !approxEqual(nf, userNF) {
                issues.append(ValidationIssue(
                    id: "conflict-net-flour",
                    severity: .error,
                    title: "Conflicting Net Flour",
                    detail: "Entered Net Flour (\(formatNum(userNF)) g) conflicts with other inputs that imply \(formatNum(nf)) g."
                ))
            }

            if let userW = input.waterGrams {
                if input.inputBasis == .totalFormula, let tw = totalWater, !approxEqual(tw, userW) {
                    issues.append(ValidationIssue(
                        id: "conflict-total-water",
                        severity: .error,
                        title: "Conflicting Water Inputs",
                        detail: "Entered Total Water (\(formatNum(userW)) g) conflicts with \(formatNum(tw)) g implied by Hydration % and Total Flour."
                    ))
                } else if input.inputBasis == .netMix, let nw = netWater, !approxEqual(nw, userW) {
                    issues.append(ValidationIssue(
                        id: "conflict-net-water",
                        severity: .error,
                        title: "Conflicting Net Water Inputs",
                        detail: "Entered Net Water (\(formatNum(userW)) g) conflicts with \(formatNum(nw)) g implied by Hydration %, Levain, and Flour."
                    ))
                }
            }

            if let userWPct = input.waterPercent, let tw = totalWater, tf > epsilon {
                let impliedPct = (tw / tf) * 100.0
                if !approxEqual(impliedPct, userWPct) {
                    issues.append(ValidationIssue(
                        id: "conflict-water-pct",
                        severity: .error,
                        title: "Water Weight & Hydration % Disagree",
                        detail: "\(formatNum(tw)) g total water on \(formatNum(tf)) g total flour is \(formatNum(impliedPct))% hydration, not \(formatNum(userWPct))%. Clear one field to calculate it."
                    ))
                }
            }

            if let userYPct = input.yeastPercent, let y = yeastGrams, tf > epsilon {
                let impliedPct = (y / tf) * 100.0
                if !approxEqual(impliedPct, userYPct) {
                    issues.append(ValidationIssue(
                        id: "conflict-yeast-pct",
                        severity: .error,
                        title: "Yeast Weight & % Disagree",
                        detail: "\(formatNum(y)) g yeast on \(formatNum(tf)) g total flour is \(formatNum(impliedPct))%, not \(formatNum(userYPct))%. Clear one field to calculate it."
                    ))
                }
            }

            if let userLPct = input.levainPercent, let l = levainGrams, tf > epsilon {
                let impliedPct = (l / tf) * 100.0
                if !approxEqual(impliedPct, userLPct) {
                    issues.append(ValidationIssue(
                        id: "conflict-levain-pct",
                        severity: .error,
                        title: "Levain Weight & % Disagree",
                        detail: "\(formatNum(l)) g levain on \(formatNum(tf)) g total flour is \(formatNum(impliedPct))%, not \(formatNum(userLPct))%. Clear one field to calculate it."
                    ))
                }
            }

            if let userSPct = input.saltPercent, let s = saltGrams, tf > epsilon {
                let impliedPct = (s / tf) * 100.0
                if !approxEqual(impliedPct, userSPct) {
                    issues.append(ValidationIssue(
                        id: "conflict-salt-pct",
                        severity: .error,
                        title: "Salt Weight & % Disagree",
                        detail: "\(formatNum(s)) g salt on \(formatNum(tf)) g total flour is \(formatNum(impliedPct))%, not \(formatNum(userSPct))%. Clear one field to calculate it."
                    ))
                }
            }

            if let userDough = input.targetDoughWeight,
               let tw = totalWater,
               let y = yeastGrams,
               let s = saltGrams {
                let sumDough = tf + tw + y + s
                if !approxEqual(sumDough, userDough) {
                    issues.append(ValidationIssue(
                        id: "conflict-target-dough",
                        severity: .error,
                        title: "Target Dough Weight Disagrees With Ingredients",
                        detail: "Ingredients sum to \(formatNum(sumDough)) g, which differs from Target Dough Weight (\(formatNum(userDough)) g). Clear Flour (g) or Target Dough Weight to scale cleanly."
                    ))
                }
            }
        }

        // 7. Physical feasibility checks (no negative solved ingredients or net dosages)
        if let tw = totalWater, tw < -1e-4 {
            issues.append(ValidationIssue(
                id: "negative-solved-water",
                severity: .error,
                title: "Impossible Water Weight",
                detail: "Calculated Total Water is negative (\(formatNum(tw)) g). Increase Target Dough Weight or reduce other weights."
            ))
        }
        if let y = yeastGrams, y < -1e-4 {
            issues.append(ValidationIssue(
                id: "negative-solved-yeast",
                severity: .error,
                title: "Impossible Yeast Weight",
                detail: "Calculated Yeast is negative (\(formatNum(y)) g). Target Dough Weight is smaller than Flour + Water + Salt."
            ))
        }
        if let s = saltGrams, s < -1e-4 {
            issues.append(ValidationIssue(
                id: "negative-solved-salt",
                severity: .error,
                title: "Impossible Salt Weight",
                detail: "Calculated Salt is negative (\(formatNum(s)) g). Target Dough Weight is smaller than Flour + Water + Yeast."
            ))
        }
        if let l = levainGrams, l < -1e-4 {
            issues.append(ValidationIssue(
                id: "negative-solved-levain",
                severity: .error,
                title: "Impossible Levain Weight",
                detail: "Calculated Levain is negative (\(formatNum(l)) g). Target Dough Weight is smaller than the net mix weights."
            ))
        }
        if let nf = netFlour, nf < -1e-4, let tf = totalFlour, let l = levainGrams {
            let fL = l * levainFlourFraction
            issues.append(ValidationIssue(
                id: "negative-net-flour",
                severity: .error,
                title: "Levain Flour Exceeds Total Flour",
                detail: "Levain contributes \(formatNum(fL)) g of flour, which exceeds Total Flour (\(formatNum(tf)) g). Reduce Levain dosage or increase Total Flour."
            ))
        }
        if let nw = netWater, nw < -1e-4, let tw = totalWater, let l = levainGrams {
            let wL = l * levainWaterFraction
            issues.append(ValidationIssue(
                id: "negative-net-water",
                severity: .error,
                title: "Levain Water Exceeds Total Water",
                detail: "Levain contributes \(formatNum(wL)) g of water, which exceeds Total Water (\(formatNum(tw)) g). Increase True Hydration or reduce Levain dosage/hydration."
            ))
        }

        // Clamp tiny floating-point negatives near zero (e.g. -0.0000001 -> 0)
        func clampNearZero(_ v: Double?) -> Double? {
            guard let v else { return nil }
            return abs(v) < 1e-6 ? 0.0 : v
        }
        totalFlour = clampNearZero(totalFlour)
        netFlour = clampNearZero(netFlour)
        totalWater = clampNearZero(totalWater)
        netWater = clampNearZero(netWater)
        waterPct = clampNearZero(waterPct)
        yeastGrams = clampNearZero(yeastGrams)
        yeastPct = clampNearZero(yeastPct)
        levainGrams = clampNearZero(levainGrams)
        levainPct = clampNearZero(levainPct)
        saltGrams = clampNearZero(saltGrams)
        saltPct = clampNearZero(saltPct)
        totalDough = clampNearZero(totalDough)

        // 8. Compute derived professional metrics (PFF, Levain Breakdown, Mix Hydration, Total Mass %)
        let pffPercent: Double? = {
            if let lPct = levainPct {
                return lPct * levainFlourFraction
            }
            return nil
        }()

        let levainBreakdown: LevainBreakdown? = {
            guard let l = levainGrams, let lPct = levainPct, l > 1e-6 else { return nil }
            let fL = l * levainFlourFraction
            let wL = l * levainWaterFraction
            return LevainBreakdown(
                totalGrams: l,
                flourGrams: fL,
                waterGrams: wL,
                hydrationPercent: input.levainHydration,
                levainPercent: lPct,
                prefermentedFlourPercent: lPct * levainFlourFraction
            )
        }()

        let mixHydration: Double? = {
            guard let nf = netFlour, let nw = netWater, nf > epsilon else { return nil }
            return (nw / nf) * 100.0
        }()

        let totalMassPercent: Double? = {
            guard let pW = waterPct, let pY = yeastPct, let pS = saltPct else { return nil }
            // Never add levain % here because its flour & water are already inside 100% + pW!
            return 100.0 + pW + pY + pS
        }()

        // 9. Determine overall solve status
        let hasErrors = issues.contains { $0.severity == .error }
        let status: SolveStatus
        if hasErrors {
            status = .invalid
        } else if totalFlour != nil && totalWater != nil && waterPct != nil &&
                  yeastGrams != nil && yeastPct != nil &&
                  levainGrams != nil && levainPct != nil &&
                  saltGrams != nil && saltPct != nil &&
                  totalDough != nil && netFlour != nil && netWater != nil {
            status = .solved
        } else if totalFlour == nil && waterPct != nil {
            status = .needsWeightAnchor
            issues.append(ValidationIssue(
                id: "needs-anchor",
                severity: .info,
                title: "Percentages Ready — Add Any Weight to Scale",
                detail: "Enter Total Flour (g), Water (g), Levain (g), Yeast (g), Salt (g), or Target Dough Weight (g) to calculate exact gram dosages."
            ))
        } else {
            status = .incomplete
            if totalFlour != nil && waterPct == nil && totalWater == nil {
                issues.append(ValidationIssue(
                    id: "missing-water",
                    severity: .info,
                    title: "Water Needed",
                    detail: "Enter Water (g), True Hydration (%), or Target Dough Weight (g) to complete the formula."
                ))
            } else {
                issues.append(ValidationIssue(
                    id: "incomplete-formula",
                    severity: .info,
                    title: "Enter Formula Variables",
                    detail: "Provide Flour (or Target Dough Weight) and Water (grams or hydration %) — any missing variables will be calculated automatically."
                ))
            }
        }

        // 10. Professional Bakery Range Advisories (non-blocking)
        if status == .solved {
            if let pW = waterPct {
                if pW > 0 && pW < 50 {
                    issues.append(ValidationIssue(
                        id: "advisory-low-hydration",
                        severity: .warning,
                        title: "Very Stiff Dough (\(WeightRoundingMode.formatPercent(pW)) Hydration)",
                        detail: "Hydration below 50% is unusually stiff (typical of pasta or dense bagels)."
                    ))
                } else if pW > 85 {
                    issues.append(ValidationIssue(
                        id: "advisory-high-hydration",
                        severity: .warning,
                        title: "Very High Hydration (\(WeightRoundingMode.formatPercent(pW)))",
                        detail: "Hydration above 85% (ciabatta / pan de cristal) requires high-protein flour and careful bassinage."
                    ))
                }
            }

            if let pff = pffPercent, pff > 40 {
                issues.append(ValidationIssue(
                    id: "advisory-high-pff",
                    severity: .warning,
                    title: "High Pre-Fermented Flour (\(WeightRoundingMode.formatPercent(pff)) PFF)",
                    detail: "Over 40% pre-fermented flour accelerates acidity buildup and may weaken gluten during long fermentation."
                ))
            }

            if let pS = saltPct, pS > 0 {
                if pS < 1.5 || pS > 2.5 {
                    issues.append(ValidationIssue(
                        id: "advisory-salt-range",
                        severity: .warning,
                        title: "Salt Outside Standard Range (\(WeightRoundingMode.formatPercent(pS, isMicroIngredient: true)))",
                        detail: "Professional artisan formulas typically use 1.8% – 2.2% salt for optimal flavor and gluten strength."
                    ))
                }
            }

            if let pY = yeastPct, pY > 0 {
                if !input.yeastType.typicalRange.contains(pY) {
                    issues.append(ValidationIssue(
                        id: "advisory-yeast-range",
                        severity: .warning,
                        title: "\(input.yeastType.shortName) Yeast Outside Typical Range (\(WeightRoundingMode.formatPercent(pY, isMicroIngredient: true)))",
                        detail: "Typical professional range for \(input.yeastType.rawValue) is \(input.yeastType.recommendedRangeDescription)."
                    ))
                }
            }
        }

        // 11. Wrap solved values with provenance
        func wrap(_ value: Double?, userEntered: Bool, defaultedZero: Bool = false) -> SolvedValue? {
            guard let value else { return nil }
            if userEntered { return SolvedValue(value, origin: .userInput) }
            if defaultedZero { return SolvedValue(value, origin: .defaultZero) }
            return SolvedValue(value, origin: .calculated)
        }

        return SolvedRecipe(
            status: status,
            inputBasis: input.inputBasis,
            yeastType: input.yeastType,
            totalFlour: wrap(totalFlour, userEntered: input.inputBasis == .totalFormula && input.flourGrams != nil),
            totalWater: wrap(totalWater, userEntered: input.inputBasis == .totalFormula && input.waterGrams != nil),
            trueHydrationPercent: wrap(waterPct, userEntered: input.waterPercent != nil),
            netFlour: wrap(netFlour, userEntered: input.inputBasis == .netMix && input.flourGrams != nil),
            netWater: wrap(netWater, userEntered: input.inputBasis == .netMix && input.waterGrams != nil),
            mixHydrationPercent: mixHydration,
            levainGrams: wrap(levainGrams, userEntered: input.levainGrams != nil, defaultedZero: levainDefaultedZero),
            levainPercent: wrap(levainPct, userEntered: input.levainPercent != nil, defaultedZero: levainDefaultedZero),
            levainHydration: input.levainHydration,
            levainBreakdown: levainBreakdown,
            prefermentedFlourPercent: pffPercent,
            yeastGrams: wrap(yeastGrams, userEntered: input.yeastGrams != nil, defaultedZero: yeastDefaultedZero),
            yeastPercent: wrap(yeastPct, userEntered: input.yeastPercent != nil, defaultedZero: yeastDefaultedZero),
            saltGrams: wrap(saltGrams, userEntered: input.saltGrams != nil, defaultedZero: saltDefaultedZero),
            saltPercent: wrap(saltPct, userEntered: input.saltPercent != nil, defaultedZero: saltDefaultedZero),
            totalDoughWeight: wrap(totalDough, userEntered: input.targetDoughWeight != nil),
            totalMassPercent: totalMassPercent,
            issues: issues
        )
    }

    private static func makeEmptyResult(
        input: RecipeInput,
        status: SolveStatus,
        issues: [ValidationIssue]
    ) -> SolvedRecipe {
        SolvedRecipe(
            status: status,
            inputBasis: input.inputBasis,
            yeastType: input.yeastType,
            totalFlour: nil,
            totalWater: nil,
            trueHydrationPercent: nil,
            netFlour: nil,
            netWater: nil,
            mixHydrationPercent: nil,
            levainGrams: nil,
            levainPercent: nil,
            levainHydration: input.levainHydration,
            levainBreakdown: nil,
            prefermentedFlourPercent: nil,
            yeastGrams: nil,
            yeastPercent: nil,
            saltGrams: nil,
            saltPercent: nil,
            totalDoughWeight: nil,
            totalMassPercent: nil,
            issues: issues
        )
    }

    private static func formatNum(_ v: Double) -> String {
        if abs(v.rounded() - v) < 0.05 {
            return String(format: "%.0f", v)
        }
        return String(format: "%.1f", v)
    }
}
