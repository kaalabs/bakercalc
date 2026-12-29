import SwiftUI
import BakerCalcCore

private extension Color {
    static let pickerAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let pickerTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let pickerCard = Color(nsColor: .controlBackgroundColor)
    static let pickerBorder = Color(nsColor: .separatorColor)
}

/// Quick Bread-Style Template Picker presented on fresh launches (no saved recipes) or via New Formula (`⌘N`).
/// Lets the baker pick one of the 11 bread styles and start either from a blank style workspace
/// or a curated sub-style starter preset without cluttering their personal Saved Recipes library.
struct QuickTemplatePickerSheet: View {
    @Bindable var viewModel: RecipeViewModel
    @Environment(\.dismiss) private var dismiss

    private var selectedStyle: BreadStyleID {
        viewModel.quickTemplatePickerSelection
    }

    private var activeSelection: BreadStyleTemplate {
        BreadStyleRegistry.template(for: selectedStyle)
    }

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            HSplitView {
                // Left: 2-column grid of all 11 Bread-Style Templates
                ScrollView {
                    LazyVGrid(
                        columns: [
                            GridItem(.flexible(), spacing: 10),
                            GridItem(.flexible(), spacing: 10)
                        ],
                        spacing: 10
                    ) {
                        ForEach(BreadStyleRegistry.allTemplates) { template in
                            templateTile(template)
                        }
                    }
                    .padding(16)
                }
                .frame(minWidth: 480, idealWidth: 530)
                .background(Color(nsColor: .windowBackgroundColor))

                // Right: Selected Template Details & Curated Starter Sub-Style Presets
                ScrollView {
                    selectedTemplateDetailPane(activeSelection)
                        .padding(18)
                }
                .frame(minWidth: 310, idealWidth: 350)
                .background(Color(nsColor: .underPageBackgroundColor))
            }

            Divider()
            footerBar
        }
        .frame(minWidth: 830, idealWidth: 900, minHeight: 560, idealHeight: 620)
        .onAppear {
            viewModel.quickTemplatePickerSelection = viewModel.breadStyle
        }
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "square.grid.2x2.fill")
                .font(.title2)
                .foregroundStyle(Color.pickerAmber)

            VStack(alignment: .leading, spacing: 2) {
                Text("Choose a Bread-Style Template")
                    .font(.headline)
                Text("Optimizes formula ingredients, pan/ball scaling, kitchen equipment defaults, Baker's Log metrics, and AI guidance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button("Cancel") {
                viewModel.isQuickTemplatePickerPresented = false
                dismiss()
            }
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .background(Color.pickerCard)
    }

    private func templateTile(_ template: BreadStyleTemplate) -> some View {
        let isSelected = (template.id == selectedStyle)

        return Button {
            viewModel.quickTemplatePickerSelection = template.id
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Image(systemName: template.systemImage)
                        .font(.subheadline)
                        .foregroundStyle(isSelected ? Color.pickerAmber : Color.pickerTeal)
                        .frame(width: 22, height: 22)
                        .background(
                            (isSelected ? Color.pickerAmber : Color.pickerTeal).opacity(0.14),
                            in: RoundedRectangle(cornerRadius: 6)
                        )

                    Text(template.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Spacer(minLength: 2)

                    if isSelected {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(Color.pickerAmber)
                    }
                }

                Text(template.tagline)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text(template.highlightSummary)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(isSelected ? Color.pickerAmber : Color.pickerTeal)
                    .lineLimit(1)
            }
            .padding(11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                isSelected ? Color.pickerAmber.opacity(0.12) : Color.pickerCard,
                in: RoundedRectangle(cornerRadius: 10)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(isSelected ? Color.pickerAmber.opacity(0.65) : Color.pickerBorder.opacity(0.55), lineWidth: isSelected ? 1.5 : 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func selectedTemplateDetailPane(_ template: BreadStyleTemplate) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 8) {
                    Image(systemName: template.systemImage)
                        .font(.title3)
                        .foregroundStyle(Color.pickerAmber)
                    Text(template.displayName)
                        .font(.title3.weight(.bold))
                }
                Text(template.tagline)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Key Template Optimizations Summary
            VStack(alignment: .leading, spacing: 6) {
                detailBadgeRow(icon: "scalemass", label: "Scaler", value: template.defaultGeometryMode.displayName)
                detailBadgeRow(icon: "oven", label: "Default Setup", value: template.defaultEquipment.bakingSetup)
                detailBadgeRow(icon: "list.number", label: "Phases", value: template.defaultPhases.prefix(4).joined(separator: " → ") + (template.defaultPhases.count > 4 ? "…" : ""))
            }
            .padding(11)
            .background(Color.pickerCard, in: RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.pickerBorder.opacity(0.55), lineWidth: 1))

            // Curated Starter Sub-Style Presets
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("STARTER FORMULAS")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Click to start")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }

                ForEach(template.starterPresets) { preset in
                    Button {
                        viewModel.startNewFormula(withStyle: template.id, starterPreset: preset)
                        dismiss()
                    } label: {
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(preset.name)
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(preset.tagline)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "arrow.right.circle.fill")
                                .font(.body)
                                .foregroundStyle(Color.pickerAmber)
                                .padding(.top, 2)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.pickerCard, in: RoundedRectangle(cornerRadius: 9))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(Color.pickerAmber.opacity(0.32), lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Button {
                viewModel.startNewFormula(withStyle: template.id, starterPreset: nil)
                dismiss()
            } label: {
                Label("Start Blank \(template.displayName) Formula", systemImage: "doc.badge.plus")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.regular)
        }
    }

    private func detailBadgeRow(icon: String, label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 7) {
            Image(systemName: icon)
                .font(.caption2)
                .foregroundStyle(Color.pickerTeal)
                .frame(width: 14)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 1) {
                Text(label.uppercased())
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.caption2)
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var footerBar: some View {
        HStack {
            Text("Built-in starter formulas stay here and in the Style Bar—your Saved Recipes stays strictly personal.")
                .font(.caption2)
                .foregroundStyle(.secondary)

            Spacer()

            if let firstPreset = activeSelection.starterPresets.first {
                Button {
                    viewModel.startNewFormula(withStyle: activeSelection.id, starterPreset: firstPreset)
                    dismiss()
                } label: {
                    Label("Use \(firstPreset.name)", systemImage: "sparkles")
                        .fontWeight(.semibold)
                }
                .buttonStyle(.borderedProminent)
                .tint(.pickerAmber)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .background(Color.pickerCard)
    }
}
