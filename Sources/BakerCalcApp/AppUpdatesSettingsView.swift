import SwiftUI
import BakerCalcCore

private extension Color {
    static let updateAmber = Color(red: 0.76, green: 0.41, blue: 0.10)
    static let updateTeal = Color(red: 0.13, green: 0.50, blue: 0.52)
}

/// Settings -> App Version & Software Updates view (equivalent to LoyaltyBase's Settings -> General -> App Version).
struct AppUpdatesSettingsView: View {
    @Bindable var updateVM: AppUpdateViewModel

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // App Version & Status Card
            VStack(alignment: .leading, spacing: 14) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("APP VERSION")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)

                        Text("BakerCalc \(updateVM.versionDisplay)")
                            .font(.headline)

                        statusLine
                            .padding(.top, 2)
                    }

                    Spacer()

                    actionButtons
                }

                if !updateVM.targetStatus.canSelfUpdate && !updateVM.targetStatus.reason.isEmpty {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle.fill")
                            .foregroundStyle(.orange)
                            .font(.caption)
                            .padding(.top, 1)
                        Text(updateVM.targetStatus.reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                }
            }
            .padding(14)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )

            Divider()

            // Automatic Updates
            VStack(alignment: .leading, spacing: 8) {
                Text("AUTOMATIC UPDATES")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    "Automatic Updates",
                    selection: Binding(
                        get: { updateVM.preferences.automation },
                        set: { updateVM.selectAutomation($0) }
                    )
                ) {
                    ForEach(UpdateAutomation.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 320)

                Text(updateVM.preferences.automation.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            // Update Channel
            VStack(alignment: .leading, spacing: 8) {
                Text("UPDATE CHANNEL")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                Picker(
                    "Update Channel",
                    selection: Binding(
                        get: { updateVM.preferences.channel },
                        set: { updateVM.selectChannel($0) }
                    )
                ) {
                    ForEach(UpdateChannel.allCases) { channel in
                        Text(channel.displayName).tag(channel)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 240)

                Text(updateVM.preferences.channel.descriptionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider()

            // Security & Verification Summary
            VStack(alignment: .leading, spacing: 6) {
                Text("VERIFICATION & SOURCE")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(Color.updateTeal)
                        .font(.subheadline)
                    Text("All updates are fetched over HTTPS from GitHub Releases, verified against their SHA-256 digest and code signature, and swapped atomically before relaunch.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: 12) {
                    if let releasesURL = URL(string: AppVersion.githubReleasesBaseURL) {
                        Link(destination: releasesURL) {
                            Label("View GitHub Releases", systemImage: "arrow.up.right.square")
                                .font(.caption)
                        }
                    }

                    if !updateVM.preferences.skippedVersion.isEmpty {
                        Spacer()
                        Button("Clear Skipped Version (\(updateVM.preferences.skippedVersion))") {
                            updateVM.clearSkippedVersionAndCheck()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
                .padding(.top, 2)
            }
        }
        .onAppear {
            updateVM.refreshLastCheckDisplay()
        }
    }

    @ViewBuilder
    private var statusLine: some View {
        switch updateVM.uiState {
        case .idle:
            let checked = updateVM.lastCheckDisplay
            let note = updateVM.preferences.automation == .off
                ? "Automatic checks turned off · \(checked)"
                : "Up to date · Last checked: \(checked)"
            Text(note)
                .font(.caption)
                .foregroundStyle(.secondary)

        case .checking:
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
                Text("Checking GitHub Releases…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .updateAvailable(let update):
            let sz = update.asset.sizeBytes > 0 ? " (\(AppUpdateParser.formatByteSize(update.asset.sizeBytes)))" : ""
            Text("BakerCalc \(update.version) is available\(sz).")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)

        case .downloading(let update, let downloaded, let total, _):
            let txt: String = {
                if total > 0 {
                    let pct = Int((min(max(Double(downloaded) / Double(total), 0), 1) * 100.0).rounded())
                    return "Downloading BakerCalc \(update.version) (\(pct)%)…"
                }
                return "Downloading BakerCalc \(update.version)…"
            }()
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
                Text(txt)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }

        case .preparing(let update, let detail):
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
                Text("Preparing \(update.version): \(detail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .readyToInstall(let update, _):
            Text("BakerCalc \(update.version) is downloaded and SHA-256 verified.")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)

        case .installing(let update, let detail):
            HStack(spacing: 6) {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.75)
                Text("Installing \(update.version): \(detail)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

        case .notFound:
            Text("You're running the latest version.")
                .font(.caption.weight(.medium))
                .foregroundStyle(.green)

        case .error(let message, _, _):
            Text(message)
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private var actionButtons: some View {
        switch updateVM.uiState {
        case .checking, .downloading:
            Button("Cancel") {
                updateVM.cancelActive()
            }
            .controlSize(.small)

        case .preparing, .installing:
            EmptyView()

        case .updateAvailable, .readyToInstall:
            HStack(spacing: 6) {
                Button("Release Notes") {
                    updateVM.openReleaseNotes()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)

                let cta: String = {
                    if !updateVM.targetStatus.canSelfUpdate {
                        return "Download…"
                    }
                    if case .readyToInstall = updateVM.uiState {
                        return "Restart to Update"
                    }
                    return "Install and Relaunch"
                }()

                Button(cta) {
                    updateVM.startInstall()
                }
                .buttonStyle(.borderedProminent)
                .tint(.updateAmber)
                .controlSize(.small)
            }

        default:
            Button("Check for Updates") {
                updateVM.checkForUpdatesNow()
            }
            .controlSize(.small)
        }
    }
}
