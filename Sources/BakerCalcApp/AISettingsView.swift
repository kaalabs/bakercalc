import AppKit
import SwiftUI
import BakerCalcCore

private extension Color {
    static let settingsAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let settingsTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
}

/// Shared view for configuring the Gemini API key (stored in macOS Keychain), model routing,
/// agentic capabilities, and inspecting/managing the agent's Persistent Memory.
/// Used both in the AI Check settings sheet and the native macOS Settings window (⌘,).
struct AISettingsView: View {
    @Bindable var auditViewModel: RecipeAuditViewModel
    var updateViewModel: AppUpdateViewModel?
    var onDismiss: (() -> Void)?

    @Environment(AppUpdateViewModel.self) private var envUpdateViewModel: AppUpdateViewModel?

    private var resolvedUpdateVM: AppUpdateViewModel? {
        updateViewModel ?? envUpdateViewModel
    }

    private var headerIcon: String {
        switch auditViewModel.activeSettingsSection {
        case .general: return "sparkles"
        case .memory: return "brain"
        case .updates: return "arrow.down.circle.fill"
        }
    }

    private var headerTitle: String {
        switch auditViewModel.activeSettingsSection {
        case .general: return "Gemini AI Settings"
        case .memory: return "Agent Persistent Memory"
        case .updates: return "App Version & Updates"
        }
    }

    private var headerSubtitle: String {
        switch auditViewModel.activeSettingsSection {
        case .general:
            return "Uses the Gemini Interactions API (v1) & Decisions API (v1beta)"
        case .memory:
            return "Stored locally at ~/Library/Application Support/BakerCalc/agent-memory.json"
        case .updates:
            return "Automatic GitHub Releases updates for BakerCalc (\(AppVersion.githubRepo))"
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack(spacing: 10) {
                Image(systemName: headerIcon)
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.settingsAmber)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headerTitle)
                        .font(.title3.weight(.semibold))
                    Text(headerSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                if let onDismiss {
                    Button("Done") {
                        auditViewModel.memoryUI.cancelEditing()
                        onDismiss()
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 12)

            // Section Selector: API & Models, Persistent Memory, Updates
            HStack(spacing: 8) {
                sectionButton(
                    section: .general,
                    title: "API & Models",
                    icon: "slider.horizontal.3",
                    badge: nil
                )
                sectionButton(
                    section: .memory,
                    title: "Persistent Memory",
                    icon: "brain",
                    badge: "\(auditViewModel.activeMemoryCount)"
                )
                if let updVM = resolvedUpdateVM {
                    let updateBadge: String? = updVM.uiState.canTriggerInstall ? "New" : nil
                    sectionButton(
                        section: .updates,
                        title: "Updates",
                        icon: "arrow.down.circle",
                        badge: updateBadge
                    )
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 12)

            Divider()

            switch auditViewModel.activeSettingsSection {
            case .memory:
                memorySectionBody
            case .updates:
                if let updVM = resolvedUpdateVM {
                    ScrollView {
                        AppUpdatesSettingsView(updateVM: updVM)
                            .padding(20)
                    }
                } else {
                    ScrollView {
                        generalSectionBody
                            .padding(20)
                    }
                }
            case .general:
                ScrollView {
                    generalSectionBody
                        .padding(20)
                }
            }
        }
        .frame(width: 600, height: 640)
        .onAppear {
            auditViewModel.refreshAPIKeyStatus()
            auditViewModel.refreshMemories()
            resolvedUpdateVM?.refreshLastCheckDisplay()
        }
    }

    private func sectionButton(
        section: AISettingsSection,
        title: String,
        icon: String,
        badge: String?
    ) -> some View {
        let isSelected = (auditViewModel.activeSettingsSection == section)
        return Button {
            auditViewModel.activeSettingsSection = section
            if section == .memory {
                auditViewModel.refreshMemories()
            }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                Text(title)
                    .font(.subheadline.weight(isSelected ? .semibold : .medium))
                if let badge {
                    Text(badge)
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background(
                            (isSelected ? Color.settingsAmber : Color.secondary).opacity(0.16),
                            in: Capsule()
                        )
                        .foregroundStyle(isSelected ? Color.settingsAmber : .secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 7)
            .background(
                isSelected ? Color.settingsAmber.opacity(0.12) : Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 8)
            )
            .foregroundStyle(isSelected ? Color.settingsAmber : .primary)
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isSelected ? Color.settingsAmber.opacity(0.55) : Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Persistent Memory Section

    private var memorySectionBody: some View {
        let ui = auditViewModel.memoryUI
        return VStack(spacing: 0) {
            HStack(spacing: 10) {
                Toggle("Enable Persistent Memory", isOn: $auditViewModel.isMemoryEnabled)
                    .toggleStyle(.checkbox)
                    .font(.caption.weight(.medium))

                Spacer()

                Button {
                    let md = auditViewModel.exportMemoriesMarkdown()
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(md, forType: .string)
                    ui.copiedExport = true
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(1.8))
                        ui.copiedExport = false
                    }
                } label: {
                    Label(ui.copiedExport ? "Copied" : "Export MD", systemImage: ui.copiedExport ? "checkmark" : "doc.on.doc")
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(auditViewModel.memories.isEmpty)

                Button {
                    ui.beginCreatingNew()
                } label: {
                    Label("Add Memory", systemImage: "plus")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.borderedProminent)
                .tint(.settingsAmber)
                .controlSize(.small)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.45))

            Divider()

            AgentMemoryBrowserContent(auditVM: auditViewModel)
        }
    }

    // MARK: - General Settings Section

    private var generalSectionBody: some View {
        VStack(alignment: .leading, spacing: 18) {
            // API Key Section
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("GEMINI API KEY")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    statusPill
                }

                HStack(spacing: 8) {
                    SecureField("Paste your Gemini API key (AIza…)", text: $auditViewModel.apiKeyDraft)
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())

                    Button("Save Key") {
                        let trimmed = auditViewModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        if auditViewModel.saveAPIKey(trimmed) {
                            auditViewModel.apiKeyDraft = ""
                            auditViewModel.saveFeedback = "Saved to macOS Keychain."
                        } else {
                            auditViewModel.saveFeedback = "Could not save key to Keychain."
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.settingsAmber)
                    .disabled(auditViewModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                HStack(spacing: 10) {
                    Button {
                        let draft = auditViewModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                        auditViewModel.testConnection(candidateKey: draft.isEmpty ? nil : draft)
                    } label: {
                        HStack(spacing: 5) {
                            if auditViewModel.isTestingConnection {
                                ProgressView()
                                    .controlSize(.small)
                            } else {
                                Image(systemName: "checkmark.shield")
                            }
                            Text("Test Connection")
                        }
                    }
                    .disabled(
                        auditViewModel.isTestingConnection ||
                        (!auditViewModel.hasAPIKey && auditViewModel.apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    )

                    if case .keychain = auditViewModel.apiKeySource {
                        Button("Remove Key", role: .destructive) {
                            auditViewModel.removeStoredAPIKey()
                            auditViewModel.saveFeedback = "Removed from Keychain."
                        }
                    }

                    Spacer()

                    if let studioURL = URL(string: "https://aistudio.google.com/apikey") {
                        Link(destination: studioURL) {
                            Label("Get API Key", systemImage: "arrow.up.right.square")
                                .font(.caption)
                        }
                    }
                }

                if let saveFeedback = auditViewModel.saveFeedback {
                    Text(saveFeedback)
                        .font(.caption)
                        .foregroundStyle(Color.settingsTeal)
                }

                if let message = auditViewModel.connectionTestMessage {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: auditViewModel.connectionTestSucceeded == true ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .foregroundStyle(auditViewModel.connectionTestSucceeded == true ? .green : .red)
                        Text(message)
                            .font(.caption)
                            .foregroundStyle(auditViewModel.connectionTestSucceeded == true ? Color.primary : Color.red)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(8)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        (auditViewModel.connectionTestSucceeded == true ? Color.green : Color.red).opacity(0.08),
                        in: RoundedRectangle(cornerRadius: 6)
                    )
                }

                Text("Your key is stored locally in your macOS Keychain and sent only to generativelanguage.googleapis.com. You can also supply GEMINI_API_KEY via the environment.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            // Model Routing Strategy
            VStack(alignment: .leading, spacing: 8) {
                Text("MODEL ROUTING STRATEGY")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                ForEach([AIModelRoutingMode.bestFit, AIModelRoutingMode.fastFreeTier]) { mode in
                    let isSelected = (auditViewModel.routingMode == mode)
                    Button {
                        auditViewModel.routingMode = mode
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                                    .foregroundStyle(isSelected ? Color.settingsAmber : .secondary)

                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(mode.displayName)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(mode.badge)
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 1)
                                            .background(
                                                (mode == .bestFit ? Color.settingsAmber : Color.settingsTeal).opacity(0.16),
                                                in: Capsule()
                                            )
                                            .foregroundStyle(mode == .bestFit ? Color.settingsAmber : Color.settingsTeal)
                                    }
                                    Text(mode.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer()
                            }

                            if mode == .bestFit && isSelected {
                                VStack(alignment: .leading, spacing: 3) {
                                    routingHintRow(label: "Recipe Check", value: "Neon / Carbon (medium) → Decision 2 gate → Helium patch & follow-ups")
                                    routingHintRow(label: "Baker Chat", value: "Helium (simple/standard) / Carbon (deep) agent loop → 3.5 Flash-Lite proposals")
                                    routingHintRow(label: "Flour Search", value: "Helium direct (single) or Helium catalog → Select → Helium deep specs → Decision 2")
                                    routingHintRow(label: "Key Check", value: "Gemini 3.5 Flash-Lite (minimal)")
                                }
                                .padding(.leading, 26)
                                .padding(.top, 2)
                            }
                        }
                        .padding(10)
                        .background(
                            isSelected ? Color.settingsAmber.opacity(0.08) : Color(nsColor: .controlBackgroundColor),
                            in: RoundedRectangle(cornerRadius: 8)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .stroke(isSelected ? Color.settingsAmber.opacity(0.5) : Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }

                // Optional Manual Pin Override
                VStack(alignment: .leading, spacing: 6) {
                    Text("MANUAL OVERRIDE (OPTIONAL)")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.tertiary)
                        .padding(.top, 4)

                    HStack(spacing: 6) {
                        ForEach([AIModelRoutingMode.manualCarbon, .manualNeon, .manualHelium]) { mode in
                            let isSelected = (auditViewModel.routingMode == mode)
                            Button {
                                auditViewModel.routingMode = mode
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                                        .font(.caption2)
                                        .foregroundStyle(isSelected ? Color.settingsAmber : .secondary)
                                    Text(mode.shortDisplayName)
                                        .font(.caption.weight(isSelected ? .semibold : .medium))
                                        .foregroundStyle(.primary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.settingsAmber.opacity(0.10) : Color(nsColor: .controlBackgroundColor),
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 7)
                                        .stroke(isSelected ? Color.settingsAmber.opacity(0.5) : Color(nsColor: .separatorColor).opacity(0.55), lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Divider()

            // Agentic Capabilities
            VStack(alignment: .leading, spacing: 8) {
                Text("AGENTIC BAKER CHAT CAPABILITIES")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                Toggle(isOn: $auditViewModel.isWebAccessEnabled) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Internet Access (Web Search & Page Crawling)")
                            .font(.subheadline.weight(.medium))
                        Text("Allows Baker Chat to use Google Search, URL Context, and native webpage/mill crawling.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.checkbox)

                HStack(alignment: .center) {
                    Toggle(isOn: $auditViewModel.isMemoryEnabled) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Persistent Memory & Feedback Learning")
                                .font(.subheadline.weight(.medium))
                            Text("Remembers baker preferences, oven quirks, bake outcomes, and agent notes across sessions.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .toggleStyle(.checkbox)

                    Spacer()

                    Button("View Contents (\(auditViewModel.activeMemoryCount))") {
                        auditViewModel.refreshMemories()
                        auditViewModel.activeSettingsSection = .memory
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                Text("Database & recipe mutations always present one end-to-end confirmation plan before running, with 1-click Undo.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func routingHintRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label + ":")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .frame(width: 78, alignment: .leading)
            Text(value)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var statusPill: some View {
        HStack(spacing: 4) {
            Circle()
                .fill(auditViewModel.hasAPIKey ? Color.green : Color.orange)
                .frame(width: 7, height: 7)
            Text(auditViewModel.apiKeySource.statusDescription)
                .font(.caption2.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(Color.secondary.opacity(0.1), in: Capsule())
    }
}
