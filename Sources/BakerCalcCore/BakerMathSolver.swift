import Foundation

/// Bidirectional algebraic constraint solver for professional Baker's Math (SFBI / Hamelman standards)
/// supporting all 10 Bread-Style Templates, generalized preferments, flour scalds/Tangzhong/soakers,
/// enrichments (oil/fat, sugar/malt, eggs, dairy), dual hydration physics, and dough inclusions.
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
            validateNonNegative(input.levainGrams, name: input.prefermentType.shortName),
            validateNonNegative(input.levainPercent, name: "\(input.prefermentType.shortName) %"),
            validateNonNegative(input.levainHydration, name: "\(input.prefermentType.shortName) Hydration %"),
            validateNonNegative(input.saltGrams, name: "Salt"),
            validateNonNegative(input.saltPercent, name: "Salt %"),
            validateNonNegative(input.fatGrams, name: input.fatKind.shortName),
            validateNonNegative(input.fatPercent, name: "\(input.fatKind.shortName) %"),
            validateNonNegative(input.sweetenerGrams, name: input.sweetenerKind.shortName),
            validateNonNegative(input.sweetenerPercent, name: "\(input.sweetenerKind.shortName) %"),
            validateNonNegative(input.eggGrams, name: input.eggKind.shortName),
            validateNonNegative(input.eggPercent, name: "\(input.eggKind.shortName) %"),
            validateNonNegative(input.dairyGrams, name: input.dairyKind.shortName),
            validateNonNegative(input.dairyPercent, name: "\(input.dairyKind.shortName) %"),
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

        // Preferment component fractions:
        // Preferment = Flour + Water, where Water = Flour * (H_L / 100)
        let hL = input.levainHydration / 100.0
        let levainFlourFraction = 1.0 / (1.0 + hL)
        let levainWaterFraction = hL / (1.0 + hL)

        // Flour-part scald / Tangzhong / Yudane fractions of Total Flour (if active):
        let flourScaldFlourRatio: Double = {
            guard let scald = input.scaldOrSoaker, scald.kind.isPartOfTotalFlour, scald.dryPercentOfTotalFlour > 0 else {
                return 0.0
            }
            return scald.dryPercentOfTotalFlour / 100.0
        }()
        let flourScaldWaterRatio: Double = {
            guard let scald = input.scaldOrSoaker, scald.kind.isPartOfTotalFlour, scald.dryPercentOfTotalFlour > 0 else {
                return 0.0
            }
            return (scald.dryPercentOfTotalFlour / 100.0) * (scald.liquidRatioPercent / 100.0)
        }()

        // 2. Initialize mutable solver state
        var totalFlour: Double? = (input.inputBasis == .totalFormula) ? input.flourGrams : nil
        var netFlour: Double? = (input.inputBasis == .netMix) ? input.flourGrams : nil

        var totalWater: Double? = (input.inputBasis == .totalFormula) ? input.waterGrams : nil
        var netWater: Double? = (input.inputBasis == .netMix) ? input.waterGrams : nil
        var waterPct: Double? = input.waterPercent

        var yeastGrams: Double? = input.yeastGrams
        var yeastPct: Double? = input.yeastPercent

        let prefermentDisabled = (input.prefermentType == .straightDough)
        var levainGrams: Double? = prefermentDisabled ? 0 : input.levainGrams
        var levainPct: Double? = prefermentDisabled ? 0 : input.levainPercent

        var saltGrams: Double? = input.saltGrams
        var saltPct: Double? = input.saltPercent

        var fatGrams: Double? = input.fatGrams
        var fatPct: Double? = input.fatPercent

        var sweetenerGrams: Double? = input.sweetenerGrams
        var sweetenerPct: Double? = input.sweetenerPercent

        var eggGrams: Double? = input.eggGrams
        var eggPct: Double? = input.eggPercent

        var dairyGrams: Double? = input.dairyGrams
        var dairyPct: Double? = input.dairyPercent

        var totalDough: Double? = input.targetDoughWeight

        // Track default-zero origins
        var yeastDefaultedZero = false
        var levainDefaultedZero = prefermentDisabled
        var saltDefaultedZero = false
        var fatDefaultedZero = false
        var sweetenerDefaultedZero = false
        var eggDefaultedZero = false
        var dairyDefaultedZero = false
        var waterDefaultedZero = false

        // 3. Apply explicit zero equivalences (0 g <-> 0 %)
        if waterPct == 0, totalWater == nil, input.inputBasis == .totalFormula { totalWater = 0 }
        if totalWater == 0, waterPct == nil, input.inputBasis == .totalFormula { waterPct = 0 }
        if yeastGrams == 0, yeastPct == nil { yeastPct = 0 }
        if yeastPct == 0, yeastGrams == nil { yeastGrams = 0 }
        if levainGrams == 0, levainPct == nil { levainPct = 0 }
        if levainPct == 0, levainGrams == nil { levainGrams = 0 }
        if saltGrams == 0, saltPct == nil { saltPct = 0 }
        if saltPct == 0, saltGrams == nil { saltGrams = 0 }
        if fatGrams == 0, fatPct == nil { fatPct = 0 }
        if fatPct == 0, fatGrams == nil { fatGrams = 0 }
        if sweetenerGrams == 0, sweetenerPct == nil { sweetenerPct = 0 }
        if sweetenerPct == 0, sweetenerGrams == nil { sweetenerGrams = 0 }
        if eggGrams == 0, eggPct == nil { eggPct = 0 }
        if eggPct == 0, eggGrams == nil { eggGrams = 0 }
        if dairyGrams == 0, dairyPct == nil { dairyPct = 0 }
        if dairyPct == 0, dairyGrams == nil { dairyGrams = 0 }

        // 4. Smart defaulting for blank optional ingredients
        let waterUnspecified = (input.waterGrams == nil && input.waterPercent == nil)
        let yeastUnspecified = (input.yeastGrams == nil && input.yeastPercent == nil)
        let levainUnspecified = (!prefermentDisabled && input.levainGrams == nil && input.levainPercent == nil)
        let saltUnspecified = (input.saltGrams == nil && input.saltPercent == nil)
        let fatUnspecified = (input.fatGrams == nil && input.fatPercent == nil)
        let sweetenerUnspecified = (input.sweetenerGrams == nil && input.sweetenerPercent == nil)
        let eggUnspecified = (input.eggGrams == nil && input.eggPercent == nil)
        let dairyUnspecified = (input.dairyGrams == nil && input.dairyPercent == nil)

        // Blank optional enrichments always default cleanly to 0 unless entered.
        if fatUnspecified { fatGrams = 0; fatPct = 0; fatDefaultedZero = true }
        if sweetenerUnspecified { sweetenerGrams = 0; sweetenerPct = 0; sweetenerDefaultedZero = true }
        if eggUnspecified { eggGrams = 0; eggPct = 0; eggDefaultedZero = true }
        if dairyUnspecified { dairyGrams = 0; dairyPct = 0; dairyDefaultedZero = true }

        // When milk or eggs supply liquid hydration (e.g. classic brioche) and pure water is left blank without a target-dough solve for water:
        let hasLiquidEnrichmentSpecified = (
            (!dairyUnspecified && input.dairyKind.waterContentFraction > 0 && ((dairyGrams ?? 0) > 0 || (dairyPct ?? 0) > 0)) ||
            (!eggUnspecified && ((eggGrams ?? 0) > 0 || (eggPct ?? 0) > 0))
        )

        // Special Net-Mix case: Net Flour + Net Water + Target Dough (without hydration %) can solve for missing Levain
        let canSolveLevainFromNetMixDough = (
            input.inputBasis == .netMix &&
            levainUnspecified &&
            flourScaldFlourRatio < epsilon &&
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
            (!prefermentDisabled && input.levainGrams != nil && (input.levainPercent ?? 0) > epsilon) ||
            (input.yeastGrams != nil && (input.yeastPercent ?? 0) > epsilon) ||
            (input.saltGrams != nil && (input.saltPercent ?? 0) > epsilon) ||
            (input.fatGrams != nil && (input.fatPercent ?? 0) > epsilon) ||
            (input.sweetenerGrams != nil && (input.sweetenerPercent ?? 0) > epsilon) ||
            (input.eggGrams != nil && (input.eggPercent ?? 0) > epsilon) ||
            (input.dairyGrams != nil && (input.dairyPercent ?? 0) > epsilon)
        )

        if totalDough != nil && hasDirectFlourAnchor {
            if waterUnspecified {
                if yeastUnspecified {
                    yeastGrams = 0; yeastPct = 0; yeastDefaultedZero = true
                }
                if saltUnspecified {
                    saltGrams = 0; saltPct = 0; saltDefaultedZero = true
                }
            } else if yeastUnspecified {
                if saltUnspecified {
                    saltGrams = 0; saltPct = 0; saltDefaultedZero = true
                }
            }
        } else {
            if yeastUnspecified {
                yeastGrams = 0; yeastPct = 0; yeastDefaultedZero = true
            }
            if saltUnspecified {
                saltGrams = 0; saltPct = 0; saltDefaultedZero = true
            }
            // In enriched doughs where milk/eggs are entered and pure water was left blank, default pure water to 0
            if waterUnspecified && hasLiquidEnrichmentSpecified {
                totalWater = 0
                waterPct = 0
                waterDefaultedZero = true
            }
        }

        @discardableResult
        func assignIfNil(_ target: inout Double?, _ value: Double) -> Bool {
            guard target == nil, value.isFinite else { return false }
            target = value
            return true
        }

        // 5. Fixed-point algebraic constraint propagation
        var conflictDuringSolve = false

        for _ in 0..<28 {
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
                } else if let f = fatGrams, let p = fatPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, f / (p / 100.0)) || changed
                } else if let sw = sweetenerGrams, let p = sweetenerPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, sw / (p / 100.0)) || changed
                } else if let e = eggGrams, let p = eggPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, e / (p / 100.0)) || changed
                } else if let d = dairyGrams, let p = dairyPct, p > epsilon {
                    changed = assignIfNil(&totalFlour, d / (p / 100.0)) || changed
                }
            }

            // Rule B: Net <-> Total Flour & Water via known Preferment grams + Flour-part Scald/Tangzhong
            if let l = levainGrams {
                let fL = l * levainFlourFraction
                let wL = l * levainWaterFraction

                if let tf = totalFlour {
                    let fScald = tf * flourScaldFlourRatio
                    changed = assignIfNil(&netFlour, tf - fL - fScald) || changed
                } else if let nf = netFlour {
                    let denom = 1.0 - flourScaldFlourRatio
                    if denom > epsilon {
                        changed = assignIfNil(&totalFlour, (nf + fL) / denom) || changed
                    }
                }

                if let tw = totalWater, let tf = totalFlour {
                    let wScald = tf * flourScaldWaterRatio
                    changed = assignIfNil(&netWater, tw - wL - wScald) || changed
                } else if let tw = totalWater, flourScaldWaterRatio < epsilon {
                    changed = assignIfNil(&netWater, tw - wL) || changed
                } else if let nw = netWater, let tf = totalFlour {
                    let wScald = tf * flourScaldWaterRatio
                    changed = assignIfNil(&totalWater, nw + wL + wScald) || changed
                } else if let nw = netWater, flourScaldWaterRatio < epsilon {
                    changed = assignIfNil(&totalWater, nw + wL) || changed
                }
            }

            // Rule C: Net Flour + Preferment % -> Total Flour
            // F_net = F_total * (1 - (p_L / 100) * f_L - scaldFlourRatio)
            if totalFlour == nil, let nf = netFlour, let pL = levainPct {
                let pffRatio = (pL / 100.0) * levainFlourFraction
                let denom = 1.0 - pffRatio - flourScaldFlourRatio
                if denom > epsilon {
                    changed = assignIfNil(&totalFlour, nf / denom) || changed
                } else if nf > epsilon {
                    issues.append(ValidationIssue(
                        id: "impossible-pff-net-flour",
                        severity: .error,
                        title: "Impossible \(input.prefermentType.shortName) Percentage",
                        detail: "Pre-fermented & scalded flour (\(WeightRoundingMode.formatPercent((pffRatio + flourScaldFlourRatio) * 100))) cannot be 100% or higher when Net Flour is greater than 0 g."
                    ))
                    conflictDuringSolve = true
                    break
                }
            }

            // Rule D: Net Water + True Hydration % + Preferment % -> Total Flour
            // W_net = F_total * (p_W/100 - (p_L/100) * w_L - scaldWaterRatio)
            if totalFlour == nil, let nw = netWater, let pW = waterPct, let pL = levainPct {
                let coeff = (pW / 100.0) - (pL / 100.0) * levainWaterFraction - flourScaldWaterRatio
                if coeff > epsilon {
                    changed = assignIfNil(&totalFlour, nw / coeff) || changed
                } else if nw > epsilon {
                    issues.append(ValidationIssue(
                        id: "impossible-net-water-hydration",
                        severity: .error,
                        title: "Impossible Hydration With \(input.prefermentType.shortName)",
                        detail: "Preferment/scald contributes more water than the specified Water Hydration (\(WeightRoundingMode.formatPercent(pW)))."
                    ))
                    conflictDuringSolve = true
                    break
                }
            }

            // Rule E: Total Flour known -> derive missing grams from % or missing % from grams
            if let tf = totalFlour, tf > epsilon {
                func syncPair(_ grams: inout Double?, _ pct: inout Double?) {
                    if let p = pct {
                        changed = assignIfNil(&grams, tf * (p / 100.0)) || changed
                    } else if let g = grams {
                        changed = assignIfNil(&pct, (g / tf) * 100.0) || changed
                    }
                }
                syncPair(&totalWater, &waterPct)
                syncPair(&levainGrams, &levainPct)
                syncPair(&yeastGrams, &yeastPct)
                syncPair(&saltGrams, &saltPct)
                syncPair(&fatGrams, &fatPct)
                syncPair(&sweetenerGrams, &sweetenerPct)
                syncPair(&eggGrams, &eggPct)
                syncPair(&dairyGrams, &dairyPct)
            }

            // Rule F: Total Base Dough Weight equations
            // Core Professional Rule: D = Total Flour + Total Water + Yeast + Salt + Fat + Sweetener + Eggs + Dairy
            // (Preferment and Flour-part Scald/Tangzhong are NEVER double-counted!)
            if let tf = totalFlour, let tw = totalWater, let y = yeastGrams, let s = saltGrams,
               let f = fatGrams, let sw = sweetenerGrams, let e = eggGrams, let da = dairyGrams {
                changed = assignIfNil(&totalDough, tf + tw + y + s + f + sw + e + da) || changed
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
                    fixedSum += nw
                    multiplier += (pL / 100.0) * levainWaterFraction + flourScaldWaterRatio
                } else {
                    allMassKnown = false
                }

                func accumulateComponent(_ grams: Double?, _ pct: Double?) {
                    if let g = grams {
                        fixedSum += g
                    } else if let p = pct {
                        multiplier += p / 100.0
                    } else {
                        allMassKnown = false
                    }
                }

                accumulateComponent(yeastGrams, yeastPct)
                accumulateComponent(saltGrams, saltPct)
                accumulateComponent(fatGrams, fatPct)
                accumulateComponent(sweetenerGrams, sweetenerPct)
                accumulateComponent(eggGrams, eggPct)
                accumulateComponent(dairyGrams, dairyPct)

                if allMassKnown && multiplier > epsilon {
                    let solvedFlour = (d - fixedSum) / multiplier
                    changed = assignIfNil(&totalFlour, solvedFlour) || changed
                }
            }

            // F3: Solve a single missing mass ingredient from Target Dough Weight when Total Flour is known
            if let d = totalDough, let tf = totalFlour,
               let f = fatGrams, let sw = sweetenerGrams, let e = eggGrams, let da = dairyGrams {
                let enrichSum = f + sw + e + da
                if totalWater == nil, let y = yeastGrams, let s = saltGrams {
                    changed = assignIfNil(&totalWater, d - tf - y - s - enrichSum) || changed
                } else if yeastGrams == nil, let tw = totalWater, let s = saltGrams {
                    changed = assignIfNil(&yeastGrams, d - tf - tw - s - enrichSum) || changed
                } else if saltGrams == nil, let tw = totalWater, let y = yeastGrams {
                    changed = assignIfNil(&saltGrams, d - tf - tw - y - enrichSum) || changed
                }
            }

            // F4: Special Net Mix solve for Levain when Net Flour, Net Water, Yeast, Salt, Enrichments, Target Dough are all known
            if canSolveLevainFromNetMixDough,
               levainGrams == nil,
               let d = totalDough,
               let nf = netFlour,
               let nw = netWater,
               let y = yeastGrams,
               let s = saltGrams,
               let f = fatGrams,
               let sw = sweetenerGrams,
               let e = eggGrams,
               let da = dairyGrams {
                changed = assignIfNil(&levainGrams, d - nf - nw - y - s - f - sw - e - da) || changed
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
                        detail: "Entered Net Water (\(formatNum(userW)) g) conflicts with \(formatNum(nw)) g implied by Hydration %, Preferment, and Flour."
                    ))
                }
            }

            func verifyPctAgreement(id: String, name: String, userPct: Double?, grams: Double?) {
                guard let userPct, let grams, tf > epsilon else { return }
                let impliedPct = (grams / tf) * 100.0
                if !approxEqual(impliedPct, userPct) {
                    issues.append(ValidationIssue(
                        id: id,
                        severity: .error,
                        title: "\(name) Weight & % Disagree",
                        detail: "\(formatNum(grams)) g \(name.lowercased()) on \(formatNum(tf)) g total flour is \(formatNum(impliedPct))%, not \(formatNum(userPct))%. Clear one field to calculate it."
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

            verifyPctAgreement(id: "conflict-yeast-pct", name: "Yeast", userPct: input.yeastPercent, grams: yeastGrams)
            if !prefermentDisabled {
                verifyPctAgreement(id: "conflict-levain-pct", name: input.prefermentType.shortName, userPct: input.levainPercent, grams: levainGrams)
            }
            verifyPctAgreement(id: "conflict-salt-pct", name: "Salt", userPct: input.saltPercent, grams: saltGrams)
            verifyPctAgreement(id: "conflict-fat-pct", name: input.fatKind.shortName, userPct: input.fatPercent, grams: fatGrams)
            verifyPctAgreement(id: "conflict-sweetener-pct", name: input.sweetenerKind.shortName, userPct: input.sweetenerPercent, grams: sweetenerGrams)
            verifyPctAgreement(id: "conflict-egg-pct", name: input.eggKind.shortName, userPct: input.eggPercent, grams: eggGrams)
            verifyPctAgreement(id: "conflict-dairy-pct", name: input.dairyKind.shortName, userPct: input.dairyPercent, grams: dairyGrams)

            if let userDough = input.targetDoughWeight,
               let tw = totalWater, let y = yeastGrams, let s = saltGrams,
               let f = fatGrams, let sw = sweetenerGrams, let e = eggGrams, let da = dairyGrams {
                let sumDough = tf + tw + y + s + f + sw + e + da
                if !approxEqual(sumDough, userDough) {
                    issues.append(ValidationIssue(
                        id: "conflict-target-dough",
                        severity: .error,
                        title: "Target Dough Weight Disagrees With Ingredients",
                        detail: "Base dough ingredients sum to \(formatNum(sumDough)) g, which differs from Target Dough Weight (\(formatNum(userDough)) g). Clear Flour (g) or Target Dough Weight to scale cleanly."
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
                detail: "Calculated Yeast is negative (\(formatNum(y)) g). Target Dough Weight is smaller than other ingredients."
            ))
        }
        if let s = saltGrams, s < -1e-4 {
            issues.append(ValidationIssue(
                id: "negative-solved-salt",
                severity: .error,
                title: "Impossible Salt Weight",
                detail: "Calculated Salt is negative (\(formatNum(s)) g). Target Dough Weight is smaller than other ingredients."
            ))
        }
        if let l = levainGrams, l < -1e-4 {
            issues.append(ValidationIssue(
                id: "negative-solved-levain",
                severity: .error,
                title: "Impossible \(input.prefermentType.shortName) Weight",
                detail: "Calculated \(input.prefermentType.shortName) is negative (\(formatNum(l)) g). Target Dough Weight is smaller than the net mix weights."
            ))
        }
        if let nf = netFlour, nf < -1e-4, let tf = totalFlour {
            let deducted = tf - nf
            issues.append(ValidationIssue(
                id: "negative-net-flour",
                severity: .error,
                title: "Pre-Fermented / Scalded Flour Exceeds Total Flour",
                detail: "Preferment & scald contribute \(formatNum(deducted)) g of flour, which exceeds Total Flour (\(formatNum(tf)) g). Reduce preferment/scald dosage or increase Total Flour."
            ))
        }
        if let nw = netWater, nw < -1e-4, let tw = totalWater {
            let deducted = tw - nw
            issues.append(ValidationIssue(
                id: "negative-net-water",
                severity: .error,
                title: "Pre-Fermented / Scalded Water Exceeds Total Water",
                detail: "Preferment & scald contribute \(formatNum(deducted)) g of water, which exceeds Total Water (\(formatNum(tw)) g). Increase Water Hydration or reduce preferment/scald ratio."
            ))
        }

        // Clamp tiny floating-point negatives near zero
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
        fatGrams = clampNearZero(fatGrams)
        fatPct = clampNearZero(fatPct)
        sweetenerGrams = clampNearZero(sweetenerGrams)
        sweetenerPct = clampNearZero(sweetenerPct)
        eggGrams = clampNearZero(eggGrams)
        eggPct = clampNearZero(eggPct)
        dairyGrams = clampNearZero(dairyGrams)
        dairyPct = clampNearZero(dairyPct)
        totalDough = clampNearZero(totalDough)

        // 8. Compute derived professional metrics (PFF, Preferment Breakdown, Scald/Soaker, Dual Hydration, Inclusions)
        let pffPercent: Double? = {
            if prefermentDisabled { return 0.0 }
            if let lPct = levainPct {
                return lPct * levainFlourFraction
            }
            return nil
        }()

        let levainBreakdown: LevainBreakdown? = {
            guard !prefermentDisabled, let l = levainGrams, let lPct = levainPct, l > 1e-6 else { return nil }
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

        let prefermentYeastGrams: Double? = {
            guard !prefermentDisabled,
                  input.prefermentType.usesCommercialYeastInPreferment,
                  let pyPct = input.prefermentYeastPercent, pyPct > 0.0001,
                  let tf = totalFlour, tf > epsilon else { return nil }
            return tf * (pyPct / 100.0)
        }()

        let scaldBreakdown: ScaldOrSoakerBreakdown? = {
            guard let scald = input.scaldOrSoaker, scald.dryPercentOfTotalFlour > 0.0001,
                  let tf = totalFlour, tf > epsilon else { return nil }
            let dryG = tf * (scald.dryPercentOfTotalFlour / 100.0)
            let liqG = dryG * (scald.liquidRatioPercent / 100.0)
            return ScaldOrSoakerBreakdown(
                kind: scald.kind,
                label: scald.effectiveLabel,
                dryGrams: dryG,
                liquidGrams: liqG,
                dryPercentOfTotalFlour: scald.dryPercentOfTotalFlour,
                liquidPercentOfTotalFlour: (liqG / tf) * 100.0,
                isSubtractedFromNetMix: scald.kind.isPartOfTotalFlour
            )
        }()

        let mixHydration: Double? = {
            guard let nf = netFlour, let nw = netWater, nf > epsilon else { return nil }
            return (nw / nf) * 100.0
        }()

        let effectiveLiquidHydration: Double? = {
            guard let pW = waterPct else { return nil }
            let dairyWaterPct = (dairyPct ?? 0) * input.dairyKind.waterContentFraction
            let eggWaterPct = (eggPct ?? 0) * input.eggKind.waterContentFraction
            let fatWaterPct = (fatPct ?? 0) * input.fatKind.waterContentFraction
            let sweetWaterPct = (sweetenerPct ?? 0) * input.sweetenerKind.waterContentFraction
            return pW + dairyWaterPct + eggWaterPct + fatWaterPct + sweetWaterPct
        }()

        let totalMassPercent: Double? = {
            guard let pW = waterPct, let pY = yeastPct, let pS = saltPct,
                  let pF = fatPct, let pSw = sweetenerPct, let pE = eggPct, let pD = dairyPct else {
                return nil
            }
            return 100.0 + pW + pY + pS + pF + pSw + pE + pD
        }()

        // Resolve optional folded-in inclusions cleanly against Total Flour
        var solvedInclusions: [SolvedInclusionItem] = []
        if let tf = totalFlour, tf > epsilon {
            for item in input.inclusions {
                let cleanName = item.name.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !cleanName.isEmpty else { continue }
                if let p = item.percent, p > 0 {
                    solvedInclusions.append(SolvedInclusionItem(id: item.id, name: cleanName, grams: tf * (p / 100.0), percent: p))
                } else if let g = item.grams, g > 0 {
                    solvedInclusions.append(SolvedInclusionItem(id: item.id, name: cleanName, grams: g, percent: (g / tf) * 100.0))
                }
            }
        }
        let totalInclusionsGrams = solvedInclusions.reduce(0.0) { $0 + $1.grams }
        let totalInclusionsPercent = solvedInclusions.reduce(0.0) { $0 + $1.percent }
        let nonFlourSoakerMass = (scaldBreakdown?.isSubtractedFromNetMix == false) ? (scaldBreakdown?.totalGrams ?? 0.0) : 0.0
        let totalBatchWithInclusions: Double? = totalDough.map { $0 + totalInclusionsGrams + nonFlourSoakerMass }

        // 9. Determine overall solve status
        let hasErrors = issues.contains { $0.severity == .error }
        let status: SolveStatus
        if hasErrors {
            status = .invalid
        } else if totalFlour != nil && totalWater != nil && waterPct != nil &&
                  yeastGrams != nil && yeastPct != nil &&
                  levainGrams != nil && levainPct != nil &&
                  saltGrams != nil && saltPct != nil &&
                  fatGrams != nil && fatPct != nil &&
                  sweetenerGrams != nil && sweetenerPct != nil &&
                  eggGrams != nil && eggPct != nil &&
                  dairyGrams != nil && dairyPct != nil &&
                  totalDough != nil && netFlour != nil && netWater != nil {
            status = .solved
        } else if totalFlour == nil && (waterPct != nil || hasLiquidEnrichmentSpecified) {
            status = .needsWeightAnchor
            issues.append(ValidationIssue(
                id: "needs-anchor",
                severity: .info,
                title: "Percentages Ready — Add Any Weight to Scale",
                detail: "Enter Total Flour (g), Water (g), Target Dough Weight (g), or use the Pan/Ball scaler to calculate exact gram dosages."
            ))
        } else {
            status = .incomplete
            if totalFlour != nil && waterPct == nil && totalWater == nil {
                issues.append(ValidationIssue(
                    id: "missing-water",
                    severity: .info,
                    title: "Water Needed",
                    detail: "Enter Water (g), Hydration (%), or Target Dough Weight (g) to complete the formula."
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

        // 10. Style-Calibrated Professional Bakery Range Advisories (non-blocking)
        if status == .solved {
            let template = BreadStyleRegistry.template(for: input.breadStyle)
            let adv = template.advisoryProfile

            let evalHydration = adv.useEffectiveLiquidHydration
                ? (effectiveLiquidHydration ?? waterPct)
                : waterPct
            let hydrLabel = (effectiveLiquidHydration != nil && abs((effectiveLiquidHydration ?? 0) - (waterPct ?? 0)) >= 0.5)
                ? "Effective Hydration"
                : "Hydration"

            if let h = evalHydration, h > 0 {
                if h < adv.hydrationRange.lowerBound {
                    issues.append(ValidationIssue(
                        id: "advisory-low-hydration",
                        severity: .warning,
                        title: "Low \(hydrLabel) for \(template.shortName) (\(WeightRoundingMode.formatPercent(h)))",
                        detail: adv.lowHydrationHint
                    ))
                } else if h > adv.hydrationRange.upperBound {
                    issues.append(ValidationIssue(
                        id: "advisory-high-hydration",
                        severity: .warning,
                        title: "High \(hydrLabel) for \(template.shortName) (\(WeightRoundingMode.formatPercent(h)))",
                        detail: adv.highHydrationHint
                    ))
                }
            }

            if let pff = pffPercent, pff > adv.maxPFFPercent {
                issues.append(ValidationIssue(
                    id: "advisory-high-pff",
                    severity: .warning,
                    title: "High Pre-Fermented Flour (\(WeightRoundingMode.formatPercent(pff)) PFF)",
                    detail: "Over \(Int(adv.maxPFFPercent))% pre-fermented flour for \(template.displayName) accelerates acidity buildup and may weaken gluten during long fermentation."
                ))
            }

            if let pS = saltPct, pS > 0 {
                if !adv.saltRange.contains(pS) {
                    issues.append(ValidationIssue(
                        id: "advisory-salt-range",
                        severity: .warning,
                        title: "Salt Outside \(template.shortName) Range (\(WeightRoundingMode.formatPercent(pS, isMicroIngredient: true)))",
                        detail: adv.saltRangeHint
                    ))
                }
            }

            if let pY = yeastPct, pY > 0 {
                let factor = input.yeastType.factorFromInstant
                let styleMin = adv.instantYeastRange.lowerBound * factor
                let styleMax = adv.instantYeastRange.upperBound * factor
                if pY < styleMin || pY > styleMax {
                    issues.append(ValidationIssue(
                        id: "advisory-yeast-range",
                        severity: .warning,
                        title: "\(input.yeastType.shortName) Yeast Outside \(template.shortName) Range (\(WeightRoundingMode.formatPercent(pY, isMicroIngredient: true)))",
                        detail: "Typical \(template.displayName) range for \(input.yeastType.rawValue) is \(WeightRoundingMode.formatPercent(styleMin, isMicroIngredient: true)) – \(WeightRoundingMode.formatPercent(styleMax, isMicroIngredient: true))."
                    ))
                }
            }

            if let sugarThreshold = adv.highSugarOsmoticThreshold, let pSw = sweetenerPct, pSw >= sugarThreshold {
                issues.append(ValidationIssue(
                    id: "advisory-high-sugar-osmotic",
                    severity: .info,
                    title: "High Sugar Osmotic Load (\(WeightRoundingMode.formatPercent(pSw)))",
                    detail: "Above \(Int(sugarThreshold))% sugar slows standard yeast via osmotic pressure—use osmotolerant instant yeast (e.g. SAF Gold) or a sweet stiff levain."
                ))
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
            breadStyle: input.breadStyle,
            inputBasis: input.inputBasis,
            yeastType: input.yeastType,
            prefermentType: input.prefermentType,
            totalFlour: wrap(totalFlour, userEntered: input.inputBasis == .totalFormula && input.flourGrams != nil),
            totalWater: wrap(totalWater, userEntered: input.inputBasis == .totalFormula && input.waterGrams != nil, defaultedZero: waterDefaultedZero),
            trueHydrationPercent: wrap(waterPct, userEntered: input.waterPercent != nil, defaultedZero: waterDefaultedZero),
            effectiveLiquidHydrationPercent: effectiveLiquidHydration,
            netFlour: wrap(netFlour, userEntered: input.inputBasis == .netMix && input.flourGrams != nil),
            netWater: wrap(netWater, userEntered: input.inputBasis == .netMix && input.waterGrams != nil, defaultedZero: waterDefaultedZero),
            mixHydrationPercent: mixHydration,
            levainGrams: wrap(levainGrams, userEntered: !prefermentDisabled && input.levainGrams != nil, defaultedZero: levainDefaultedZero),
            levainPercent: wrap(levainPct, userEntered: !prefermentDisabled && input.levainPercent != nil, defaultedZero: levainDefaultedZero),
            levainHydration: input.levainHydration,
            levainBreakdown: levainBreakdown,
            prefermentedFlourPercent: pffPercent,
            prefermentYeastGrams: prefermentYeastGrams,
            yeastGrams: wrap(yeastGrams, userEntered: input.yeastGrams != nil, defaultedZero: yeastDefaultedZero),
            yeastPercent: wrap(yeastPct, userEntered: input.yeastPercent != nil, defaultedZero: yeastDefaultedZero),
            saltGrams: wrap(saltGrams, userEntered: input.saltGrams != nil, defaultedZero: saltDefaultedZero),
            saltPercent: wrap(saltPct, userEntered: input.saltPercent != nil, defaultedZero: saltDefaultedZero),
            fatGrams: wrap(fatGrams, userEntered: input.fatGrams != nil, defaultedZero: fatDefaultedZero),
            fatPercent: wrap(fatPct, userEntered: input.fatPercent != nil, defaultedZero: fatDefaultedZero),
            fatKind: input.fatKind,
            sweetenerGrams: wrap(sweetenerGrams, userEntered: input.sweetenerGrams != nil, defaultedZero: sweetenerDefaultedZero),
            sweetenerPercent: wrap(sweetenerPct, userEntered: input.sweetenerPercent != nil, defaultedZero: sweetenerDefaultedZero),
            sweetenerKind: input.sweetenerKind,
            eggGrams: wrap(eggGrams, userEntered: input.eggGrams != nil, defaultedZero: eggDefaultedZero),
            eggPercent: wrap(eggPct, userEntered: input.eggPercent != nil, defaultedZero: eggDefaultedZero),
            eggKind: input.eggKind,
            dairyGrams: wrap(dairyGrams, userEntered: input.dairyGrams != nil, defaultedZero: dairyDefaultedZero),
            dairyPercent: wrap(dairyPct, userEntered: input.dairyPercent != nil, defaultedZero: dairyDefaultedZero),
            dairyKind: input.dairyKind,
            scaldBreakdown: scaldBreakdown,
            solvedInclusions: solvedInclusions,
            totalInclusionsGrams: totalInclusionsGrams,
            totalInclusionsPercent: totalInclusionsPercent,
            finishingItems: input.finishingItems,
            totalDoughWeight: wrap(totalDough, userEntered: input.targetDoughWeight != nil),
            totalMassPercent: totalMassPercent,
            totalBatchWeightWithInclusions: totalBatchWithInclusions,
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
            breadStyle: input.breadStyle,
            inputBasis: input.inputBasis,
            yeastType: input.yeastType,
            prefermentType: input.prefermentType,
            totalFlour: nil,
            totalWater: nil,
            trueHydrationPercent: nil,
            effectiveLiquidHydrationPercent: nil,
            netFlour: nil,
            netWater: nil,
            mixHydrationPercent: nil,
            levainGrams: nil,
            levainPercent: nil,
            levainHydration: input.levainHydration,
            levainBreakdown: nil,
            prefermentedFlourPercent: nil,
            prefermentYeastGrams: nil,
            yeastGrams: nil,
            yeastPercent: nil,
            saltGrams: nil,
            saltPercent: nil,
            fatGrams: nil,
            fatPercent: nil,
            fatKind: input.fatKind,
            sweetenerGrams: nil,
            sweetenerPercent: nil,
            sweetenerKind: input.sweetenerKind,
            eggGrams: nil,
            eggPercent: nil,
            eggKind: input.eggKind,
            dairyGrams: nil,
            dairyPercent: nil,
            dairyKind: input.dairyKind,
            scaldBreakdown: nil,
            solvedInclusions: [],
            totalInclusionsGrams: 0,
            totalInclusionsPercent: 0,
            finishingItems: input.finishingItems,
            totalDoughWeight: nil,
            totalMassPercent: nil,
            totalBatchWeightWithInclusions: nil,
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
