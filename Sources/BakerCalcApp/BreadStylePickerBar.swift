import SwiftUI
import BakerCalcCore

private extension Color {
    static let styleAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let styleTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
    static let styleBorder = Color(nsColor: .separatorColor)
}

/// Compact Bread-Style Template Bar rendered at the top of `recipeHeaderCard`.
/// Allows non-destructive switching across all 10 templates, 1-click sub-style starter preset loading (with Undo),
/// and re-opening the Quick Template Picker anytime.
struct BreadStylePickerBar: View {
    @Bindable var viewModel: RecipeViewModel

    var body: some View {
        let template = viewModel.activeTemplate

        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                // Active Bread-Style Switcher Menu
                Menu {
                    Section("Switch Bread-Style Template (Preserves Your Numbers)") {
                        ForEach(BreadStyleRegistry.allTemplates) { style in
                            Button {
                                viewModel.selectBreadStyle(style.id, showStarterBanner: true)
                            } label: {
                                Label(
                                    style.id == viewModel.breadStyle ? "✓ \(style.displayName)" : style.displayName,
                                    systemImage: style.systemImage
                                )
                            }
                        }
                    }

                    Divider()

                    Button {
                        viewModel.isQuickTemplatePickerPresented = true
                    } label: {
                        Label("Browse All Templates & Starters…", systemImage: "square.grid.2x2")
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: template.systemImage)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.styleAmber)
                        Text(template.displayName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Image(systemName: "chevron.up.chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Color.styleAmber.opacity(0.13), in: Capsule())
                    .overlay(Capsule().stroke(Color.styleAmber.opacity(0.40), lineWidth: 1))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Switch active bread-style template (adapts UI, advisories, Baker's Log, and AI without erasing your formula)")

                Spacer(minLength: 4)

                // Sub-Style Starter Presets Menu (kept separate from Saved Recipes)
                Menu {
                    Section("\(template.displayName) Starter Formulas") {
                        ForEach(template.starterPresets) { preset in
                            Button {
                                viewModel.applyStarterPreset(preset, preserveUndo: true)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(preset.name)
                                    Text(preset.tagline)
                                }
                            }
                        }
                    }

                    Divider()

                    Button {
                        viewModel.insertActiveStylePhaseSkeleton()
                    } label: {
                        Label("Insert \(template.shortName) Phase Skeleton into Notes", systemImage: "list.number")
                    }

                    Button {
                        viewModel.isQuickTemplatePickerPresented = true
                    } label: {
                        Label("New Formula from Template Picker…", systemImage: "square.grid.2x2")
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "wand.and.stars")
                            .font(.system(size: 10))
                        Text("Starters")
                            .font(.caption2.weight(.semibold))
                    }
                    .foregroundStyle(Color.styleTeal)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.styleTeal.opacity(0.11), in: Capsule())
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Load a curated \(template.displayName) starter formula or phase skeleton")
            }

            // Non-destructive switch helper banner (with 1-click starter preset & Undo)
            if let switchedID = viewModel.styleSwitchBannerStyle, switchedID == viewModel.breadStyle {
                let switchedTemplate = BreadStyleRegistry.template(for: switchedID)
                HStack(spacing: 7) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color.styleTeal)

                    Text("Adapted UI & AI to **\(switchedTemplate.shortName)** (your numbers kept).")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)

                    Spacer(minLength: 4)

                    if let starter = switchedTemplate.starterPresets.first {
                        Button("Load Starter") {
                            viewModel.applyStarterPreset(starter, preserveUndo: true)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help("Load \(starter.name) starter percentages & phases")
                    }

                    if viewModel.lastStyleSwitchSnapshot != nil {
                        Button("Undo") {
                            viewModel.undoLastStyleAction()
                        }
                        .buttonStyle(.link)
                        .font(.caption2)
                    }

                    Button {
                        viewModel.styleSwitchBannerStyle = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background(Color.styleTeal.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color.styleTeal.opacity(0.28), lineWidth: 0.8))
            } else if let undoLabel = viewModel.lastStyleSwitchUndoLabel, viewModel.lastStyleSwitchSnapshot != nil {
                HStack(spacing: 6) {
                    Image(systemName: "sparkles")
                        .font(.caption2)
                        .foregroundStyle(Color.styleAmber)
                    Text(undoLabel)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                    Spacer()
                    Button("Undo") {
                        viewModel.undoLastStyleAction()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button {
                        viewModel.lastStyleSwitchSnapshot = nil
                        viewModel.lastStyleSwitchUndoLabel = nil
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(.tertiary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Color.styleAmber.opacity(0.09), in: RoundedRectangle(cornerRadius: 7))
            }
        }
    }
}
