import SwiftUI
import BakerCalcCore

private extension Color {
    static let metaAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let metaTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let metaCardSurface = Color(nsColor: .controlBackgroundColor)
    static let metaBorder = Color(nsColor: .separatorColor)
}

/// First-class Recipe Metadata card for setting Flour composition, Home Environment & Equipment (Section 2),
/// and Target Outcome & Schedule (Section 3). Shared seamlessly between the main recipe pane and AI Recipe Check.
struct RecipeMetadataCard: View {
    @Bindable var viewModel: RecipeViewModel
    @Binding var isExpanded: Bool
    var includeSpecificQuestion: Bool = false

    var body: some View {
        let ctx = viewModel.bakingContext
        let envGoalsCount = ctx.envAndGoalsFilledCount
        let envGoalsTotal = BakingContext.envAndGoalsTotalCount
        let hasCoreTemps = ctx.hasCoreTemperatures

        VStack(alignment: .leading, spacing: 10) {
            // Header with live readiness badge
            Button {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isExpanded.toggle()
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)

                    Text("RECIPE METADATA · ENVIRONMENT & GOALS")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Spacer()

                    readinessBadge(filled: envGoalsCount, total: envGoalsTotal, hasCoreTemps: hasCoreTemps)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Compact summary pills when collapsed so critical temps are always visible at a glance
            if !isExpanded {
                collapsedSummary(ctx: ctx)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    // Temperature accuracy callout when either room or fridge temp is missing
                    if !hasCoreTemps {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "thermometer.medium")
                                .font(.caption)
                                .foregroundStyle(Color.metaAmber)
                                .padding(.top, 1)
                            Text("Even a 2°C shift in ambient room or fridge temperature changes the ideal levain % and bulk rise target.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.metaAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                    }

                    // SECTION 2: HOME ENVIRONMENT & EQUIPMENT
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("HOME ENVIRONMENT & EQUIPMENT", systemImage: "house")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(Color.metaAmber)
                            Spacer()
                            Button {
                                viewModel.saveCurrentAsKitchenDefaults()
                            } label: {
                                Label(
                                    viewModel.kitchenProfileSavedConfirmation ? "Kitchen Saved" : "Save Kitchen Defaults",
                                    systemImage: viewModel.kitchenProfileSavedConfirmation ? "checkmark.circle.fill" : "square.and.arrow.down"
                                )
                                .font(.caption2.weight(.medium))
                            }
                            .buttonStyle(.link)
                            .foregroundStyle(viewModel.kitchenProfileSavedConfirmation ? Color.metaTeal : Color.metaAmber)
                            .help("Remember your room temp, fridge temp, proofing vessel, and baking setup across all recipes")
                        }

                        // Ambient Room Temp + Cold Retard Temp
                        HStack(alignment: .top, spacing: 10) {
                            temperatureField(
                                label: "Ambient Room Temp",
                                placeholder: "e.g. 21°C",
                                text: $viewModel.bakingContext.ambientTempC,
                                presets: ["18°C", "20°C", "21°C", "23°C", "25°C"],
                                isImportantMissing: viewModel.bakingContext.ambientTempC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )

                            temperatureField(
                                label: "Cold Retard Temp",
                                placeholder: "e.g. 4°C",
                                text: $viewModel.bakingContext.coldRetardTempC,
                                presets: ["3°C", "4°C", "6°C", "8°C", "10°C"],
                                isImportantMissing: viewModel.bakingContext.coldRetardTempC.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            )
                        }

                        // Proofing Vessel
                        fieldWithChips(
                            label: "Proofing Vessel",
                            placeholder: "e.g. Cane banneton / linen-lined bowl",
                            text: $viewModel.bakingContext.proofingVessel,
                            chips: ["Cane banneton", "Linen-lined bowl", "Loaf pan"]
                        )

                        // Baking Setup
                        fieldWithChips(
                            label: "Baking Setup",
                            placeholder: "e.g. Preheated Dutch oven 250°C (20m lid on / 20m off @ 220°C)",
                            text: $viewModel.bakingContext.bakingSetup,
                            chips: [
                                "Dutch oven 250°C (20m on / 20m off @ 220°C)",
                                "Baking steel 250°C + steam tray",
                                "Cast-iron combo cooker 250°C"
                            ]
                        )
                    }

                    Divider()

                    // SECTION 1 EXTRA: FLOUR & FERMENTATION SPECIFICS
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Label("FLOUR & MIX SPECIFICS", systemImage: "leaf")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button {
                                viewModel.openFlourDatabase()
                            } label: {
                                Label("Flour Database…", systemImage: "leaf.circle")
                                    .font(.caption2.weight(.medium))
                            }
                            .buttonStyle(.link)
                            .foregroundStyle(Color.metaTeal)
                        }

                        if !ctx.flourBlend.isEmpty {
                            let blendMetrics = ctx.flourBlendMetrics
                            VStack(alignment: .leading, spacing: 3) {
                                Text(blendMetrics.conciseSummary)
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.primary)
                                    .fixedSize(horizontal: false, vertical: true)
                                if !blendMetrics.compositeSpecsSummary.isEmpty {
                                    Text(blendMetrics.compositeSpecsSummary)
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(Color.metaTeal)
                                }
                            }
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.metaTeal.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
                        }

                        fieldWithChips(
                            label: ctx.flourBlend.isEmpty ? "Flour Blend & Protein % (or pick from Flour DB)" : "Additional Flour Notes (Optional)",
                            placeholder: ctx.flourBlend.isEmpty
                                ? "e.g. 100% bread flour (12.5%) or 85% T65 / 15% whole wheat"
                                : "e.g. Freshly stone-milled batch, sifted 10% bran, etc.",
                            text: $viewModel.bakingContext.flourDescription,
                            chips: ctx.flourBlend.isEmpty ? [
                                "100% bread flour (12.5% protein)",
                                "85% T65 / 15% whole wheat",
                                "100% all-purpose (11% protein)"
                            ] : []
                        )

                        HStack(alignment: .top, spacing: 10) {
                            temperatureField(
                                label: "Water Temp (Optional)",
                                placeholder: "e.g. 32°C",
                                text: $viewModel.bakingContext.waterTemperatureC,
                                presets: ["20°C", "28°C", "32°C", "38°C"],
                                isImportantMissing: false
                            )

                            fieldWithChips(
                                label: "Levain State",
                                placeholder: "e.g. Used at peak (tripled)",
                                text: $viewModel.bakingContext.levainState,
                                chips: ["At peak (2.5–3×)", "Young / rising", "Just past peak"]
                            )
                        }
                    }

                    Divider()

                    // SECTION 3: GOALS & CONSTRAINTS
                    VStack(alignment: .leading, spacing: 8) {
                        Label("GOALS & SCHEDULE CONSTRAINTS", systemImage: "target")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(Color.metaTeal)

                        HStack(alignment: .top, spacing: 10) {
                            fieldWithChips(
                                label: "Target Crumb",
                                placeholder: "e.g. Open and airy",
                                text: $viewModel.bakingContext.targetCrumb,
                                chips: ["Open & airy", "Even & tender", "Custardy & wild"]
                            )

                            fieldWithChips(
                                label: "Target Crust",
                                placeholder: "e.g. Thin and crispy",
                                text: $viewModel.bakingContext.targetCrust,
                                chips: ["Thin & crispy", "Thick & blistered", "Soft & golden"]
                            )
                        }

                        HStack(alignment: .top, spacing: 10) {
                            fieldWithChips(
                                label: "Flavor Profile",
                                placeholder: "e.g. Mild and lactic",
                                text: $viewModel.bakingContext.flavorProfile,
                                chips: ["Mild & lactic", "Balanced tang", "Pronounced sour"]
                            )

                            fieldWithChips(
                                label: "Schedule Constraints",
                                placeholder: "e.g. 3–4h bulk, bake next AM",
                                text: $viewModel.bakingContext.scheduleConstraints,
                                chips: ["3–4h bulk, bake AM", "Same-day bake", "14–16h cold retard"]
                            )
                        }
                    }

                    if includeSpecificQuestion {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Specific Question for AI (Optional)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                            TextField(
                                "e.g. Is my inoculation too high for this bulk time? How to swap to 11% flour?",
                                text: $viewModel.bakingContext.specificQuestions
                            )
                            .textFieldStyle(.roundedBorder)
                            .font(.caption)
                        }
                    }
                }
                .padding(.top, 2)
            }
        }
        .padding(14)
        .background(Color.metaCardSurface, in: RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(hasCoreTemps ? Color.metaBorder.opacity(0.6) : Color.metaAmber.opacity(0.4), lineWidth: 1)
        )
    }

    // MARK: - Subviews

    private func readinessBadge(filled: Int, total: Int, hasCoreTemps: Bool) -> some View {
        let color: Color = {
            if filled >= 6 && hasCoreTemps { return .metaTeal }
            if hasCoreTemps { return .metaAmber }
            return .orange
        }()
        let text: String = {
            if !hasCoreTemps { return "Set Room/Fridge °C (\(filled)/\(total))" }
            return "\(filled)/\(total) Env & Goals"
        }()

        return HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 6, height: 6)
            Text(text)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(color)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.13), in: Capsule())
    }

    private func collapsedSummary(ctx: BakingContext) -> some View {
        let pills: [String] = {
            var items: [String] = []
            if !ctx.flourBlend.isEmpty {
                items.append(ctx.flourBlendMetrics.conciseSummary)
            }
            let room = BakingContext.formatTemperatureDisplay(ctx.ambientTempC)
            if !room.isEmpty { items.append("Room \(room)") }
            let fridge = BakingContext.formatTemperatureDisplay(ctx.coldRetardTempC)
            if !fridge.isEmpty { items.append("Retard \(fridge)") }
            let vessel = ctx.proofingVessel.trimmingCharacters(in: .whitespacesAndNewlines)
            if !vessel.isEmpty { items.append(vessel) }
            let crumb = ctx.targetCrumb.trimmingCharacters(in: .whitespacesAndNewlines)
            if !crumb.isEmpty { items.append(crumb) }
            let crust = ctx.targetCrust.trimmingCharacters(in: .whitespacesAndNewlines)
            if !crust.isEmpty { items.append(crust) }
            return items
        }()

        return Group {
            if pills.isEmpty {
                Text("Click to set room/fridge temps, flour strength, oven setup & target crumb/crust for accurate AI checks.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                Text(pills.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
        }
    }

    private func temperatureField(
        label: String,
        placeholder: String,
        text: Binding<String>,
        presets: [String],
        isImportantMissing: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(isImportantMissing ? Color.metaAmber : .secondary)
                if isImportantMissing {
                    Circle().fill(Color.orange).frame(width: 5, height: 5)
                }
            }

            HStack(spacing: 4) {
                TextField(placeholder, text: text)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospacedDigit())

                // Quick ±1°C fine-adjustment stepper buttons
                Button {
                    adjustTemperature(text, delta: -1)
                } label: {
                    Image(systemName: "minus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 18, height: 20)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Decrease temperature by 1°C")

                Button {
                    adjustTemperature(text, delta: 1)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 18, height: 20)
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .help("Increase temperature by 1°C")
            }

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(presets, id: \.self) { preset in
                        let normalizedCurrent = BakingContext.formatTemperatureDisplay(text.wrappedValue)
                        let isSelected = normalizedCurrent.caseInsensitiveCompare(preset) == .orderedSame
                        Button(preset) {
                            text.wrappedValue = preset
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 10, weight: isSelected ? .semibold : .regular).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            isSelected ? Color.metaAmber.opacity(0.20) : Color.secondary.opacity(0.10),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.metaAmber : .secondary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func fieldWithChips(
        label: String,
        placeholder: String,
        text: Binding<String>,
        chips: [String]
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)

            TextField(placeholder, text: text)
                .textFieldStyle(.roundedBorder)
                .font(.caption)

            if !chips.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 4) {
                        ForEach(chips, id: \.self) { chip in
                            let isSelected = text.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                .caseInsensitiveCompare(chip) == .orderedSame
                            Button(chip) {
                                text.wrappedValue = chip
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: isSelected ? .semibold : .regular))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(
                                isSelected ? Color.metaTeal.opacity(0.18) : Color.secondary.opacity(0.10),
                                in: Capsule()
                            )
                            .foregroundStyle(isSelected ? Color.metaTeal : .secondary)
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Parses the leading numeric Celsius value (if any) and steps it by ±1°C cleanly.
    private func adjustTemperature(_ binding: Binding<String>, delta: Int) {
        let trimmed = binding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        let digits = trimmed.prefix { $0.isNumber || $0 == "." || $0 == "-" || $0 == "," }
            .replacingOccurrences(of: ",", with: ".")
        let current = Double(digits) ?? (delta > 0 ? 20.0 : 22.0)
        let next = max(-5.0, min(60.0, current + Double(delta)))
        if abs(next.rounded() - next) < 0.05 {
            binding.wrappedValue = "\(Int(next.rounded()))°C"
        } else {
            binding.wrappedValue = String(format: "%.1f°C", next)
        }
    }
}
