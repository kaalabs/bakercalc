import AppKit
import Foundation
import Observation
import BakerCalcCore

/// Manages BakerCalc's GitHub Releases self-update lifecycle, background polling,
/// verified streaming downloads, macOS bundle replacement, and UI state.
@MainActor
@Observable
public final class AppUpdateViewModel {
    public var uiState: UpdateUIState = .idle
    public var popoverOpen: Bool = false
    public var dismissedForSession: Bool = false
    public var preferences: UpdatePreferences
    public var targetStatus: UpdateTargetStatus
    public var lastCheckDisplay: String = "Never checked"

    // Pill marquee, drag-scrub & hover UI state (kept in @Observable to avoid SwiftUIMacros @State)
    public var pillScrollOffset: CGFloat = 0
    public var pillScrollDirection: CGFloat = 1
    public var pillPauseRemainingMs: Double = 1600
    public var pillScrollKey: String = ""
    public var pillHovered: Bool = false
    public var pillDragging: Bool = false
    public var pillDragStartOffset: CGFloat = 0
    public var pillDragMoved: Bool = false
    public var pillCTAHovered: Bool = false
    public var pillCloseHovered: Bool = false
    public var popoverFooterHovered: Bool = false
    private var pillScrollMonitor: Any?

    public let currentVersion: String
    public let currentBuild: String
    public let versionDisplay: String

    private let service: AppUpdateService
    private let preferencesStore: UpdatePreferencesStore
    private let openURL: (URL) -> Void
    private let terminateApp: () -> Void

    private var generation: UInt64 = 0
    private var initialCheckDone: Bool = false
    private var activeJobTask: Task<Void, Never>?
    private var backgroundLoopTask: Task<Void, Never>?
    private var notFoundDismissTask: Task<Void, Never>?

    public var isPillVisible: Bool {
        if popoverOpen {
            return uiState != .idle
        }
        if dismissedForSession {
            return false
        }
        switch uiState {
        case .idle:
            return false
        case .checking(let manual):
            return manual
        default:
            return true
        }
    }

    public init(
        service: AppUpdateService = AppUpdateService(),
        preferencesStore: UpdatePreferencesStore = .default,
        targetStatus: UpdateTargetStatus = MacOSAppUpdateInstaller.checkTarget(),
        currentVersion: String = AppVersion.runtimeVersion(),
        currentBuild: String = AppVersion.runtimeBuild(),
        startBackgroundLoop: Bool = true,
        openURL: @escaping (URL) -> Void = { NSWorkspace.shared.open($0) },
        terminateApp: @escaping () -> Void = { NSApp.terminate(nil) }
    ) {
        self.service = service
        self.preferencesStore = preferencesStore
        self.targetStatus = targetStatus
        self.currentVersion = currentVersion
        self.currentBuild = currentBuild
        self.versionDisplay = "\(currentVersion) (Build \(currentBuild))"
        self.preferences = preferencesStore.load()
        self.openURL = openURL
        self.terminateApp = terminateApp

        refreshLastCheckDisplay()

        if let simulated = Self.simulatedStateFromEnvironment() {
            self.uiState = simulated
            self.initialCheckDone = true
            if case .notFound = simulated {
                scheduleNotFoundAutoDismiss()
            }
        } else if startBackgroundLoop {
            startBackgroundPolling()
        }
    }

    // MARK: - Background Polling

    public func startBackgroundPolling() {
        backgroundLoopTask?.cancel()
        backgroundLoopTask = Task { @MainActor [weak self] in
            // Initial check 10 seconds after launch
            try? await Task.sleep(for: .seconds(AppUpdateConstants.initialBackgroundDelaySeconds))
            guard !Task.isCancelled, let self else { return }
            self.handleBackgroundTick()

            // Check due-ness every 60 seconds (performs network check every 5 minutes)
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(AppUpdateConstants.backgroundPollTickSeconds))
                guard !Task.isCancelled else { return }
                self.refreshLastCheckDisplay()
                self.handleBackgroundTick()
            }
        }
    }

    public func stopBackgroundPolling() {
        backgroundLoopTask?.cancel()
        backgroundLoopTask = nil
        activeJobTask?.cancel()
        activeJobTask = nil
        notFoundDismissTask?.cancel()
        notFoundDismissTask = nil
    }

    private func handleBackgroundTick() {
        let isInitial = !initialCheckDone
        initialCheckDone = true
        guard preferences.automation != .off else { return }
        guard uiState == .idle else { return }

        let nowSecs = Int64(Date().timeIntervalSince1970)
        let due = isInitial
            || preferences.lastCheckUnixSeconds <= 0
            || (nowSecs - preferences.lastCheckUnixSeconds) >= AppUpdateConstants.checkIntervalSeconds
        guard due else { return }

        beginCheck(manual: false)
    }

    public func refreshLastCheckDisplay() {
        let nowSecs = Int64(Date().timeIntervalSince1970)
        lastCheckDisplay = AppUpdateParser.formatRelativeCheckTime(
            lastCheckUnixSeconds: preferences.lastCheckUnixSeconds,
            nowUnixSeconds: nowSecs
        )
    }

    // MARK: - User Actions

    public func triggerMenuAction() {
        if uiState.canTriggerInstall {
            dismissedForSession = false
            popoverOpen = true
        } else if case .checking = uiState {
            dismissedForSession = false
            popoverOpen = true
        } else if case .downloading = uiState {
            dismissedForSession = false
            popoverOpen = true
        } else {
            checkForUpdatesNow()
        }
    }

    public func checkForUpdatesNow() {
        dismissedForSession = false
        popoverOpen = false
        beginCheck(manual: true)
    }

    public func togglePopover() {
        if case .notFound = uiState, !popoverOpen {
            cancelNotFoundDismiss()
            uiState = .idle
            popoverOpen = false
            dismissedForSession = false
            return
        }
        if uiState != .idle {
            popoverOpen.toggle()
        }
    }

    public func closePopover() {
        popoverOpen = false
    }

    public func dismissNotice() {
        popoverOpen = false
        cancelNotFoundDismiss()
        resetPillScroll()
        switch uiState {
        case .notFound, .error:
            uiState = .idle
            dismissedForSession = false
        default:
            dismissedForSession = true
        }
    }

    // MARK: - Pill Marquee, Drag & Scroll Helpers

    public func resetPillScroll() {
        pillScrollOffset = 0
        pillScrollDirection = 1
        pillPauseRemainingMs = 1600
        pillScrollKey = ""
        pillHovered = false
        pillDragging = false
        pillDragMoved = false
        removePillScrollMonitor()
    }

    public func syncPillScrollKey(_ key: String) {
        if pillScrollKey != key {
            pillScrollKey = key
            pillScrollOffset = 0
            pillScrollDirection = 1
            pillPauseRemainingMs = 1600
            pillDragging = false
            pillDragMoved = false
        }
    }

    public func stepPillMarquee(overflow: CGFloat, dtMs: Double = 16.67) {
        guard overflow > 0.5, !pillHovered, !pillDragging, !popoverOpen else { return }
        if pillPauseRemainingMs > 0 {
            pillPauseRemainingMs = max(0, pillPauseRemainingMs - dtMs)
            return
        }
        let dtSec = CGFloat(dtMs / 1000.0)
        if pillScrollDirection >= 0 {
            let next = pillScrollOffset + 30.0 * dtSec
            if next >= overflow {
                pillScrollOffset = overflow
                pillScrollDirection = -1
                pillPauseRemainingMs = 1400
            } else {
                pillScrollOffset = next
            }
        } else {
            let next = pillScrollOffset - 38.0 * dtSec
            if next <= 0 {
                pillScrollOffset = 0
                pillScrollDirection = 1
                pillPauseRemainingMs = 1800
            } else {
                pillScrollOffset = next
            }
        }
    }

    public func installPillScrollMonitor(maxScroll: CGFloat) {
        removePillScrollMonitor()
        guard maxScroll > 0.5 else { return }
        pillScrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self else { return event }
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            let delta = abs(dx) > 0.01 ? -dx : -dy
            if abs(delta) > 0.01 {
                self.pillScrollOffset = min(max(self.pillScrollOffset + delta, 0), maxScroll)
                self.pillPauseRemainingMs = 2400
                return nil
            }
            return event
        }
    }

    public func removePillScrollMonitor() {
        if let monitor = pillScrollMonitor {
            NSEvent.removeMonitor(monitor)
            pillScrollMonitor = nil
        }
    }

    public func cancelActive() {
        generation &+= 1
        activeJobTask?.cancel()
        activeJobTask = nil
        popoverOpen = false

        switch uiState {
        case .checking:
            uiState = .idle
        case .downloading(let update, _, _, _):
            uiState = .updateAvailable(update)
        default:
            break
        }
    }

    public func skipCurrentVersion() {
        if let active = uiState.activeUpdate {
            preferences.skippedVersion = active.version
            preferencesStore.save(preferences)
        }
        cancelNotFoundDismiss()
        uiState = .idle
        popoverOpen = false
        dismissedForSession = false
    }

    public func clearSkippedVersionAndCheck() {
        preferences.skippedVersion = ""
        preferencesStore.save(preferences)
        checkForUpdatesNow()
    }

    public func openReleaseNotes() {
        popoverOpen = false
        let raw = uiState.activeUpdate?.htmlURL ?? AppVersion.githubReleasesBaseURL
        if let url = URL(string: raw) {
            openURL(url)
        }
    }

    public func startInstall() {
        popoverOpen = false
        if !targetStatus.canSelfUpdate {
            let raw = uiState.activeUpdate?.htmlURL ?? AppVersion.githubReleasesBaseURL
            if let url = URL(string: raw) {
                openURL(url)
            }
            return
        }

        switch uiState {
        case .readyToInstall(let update, let cachedPath):
            dismissedForSession = false
            beginPrepareAndInstall(update: update, cachedPath: cachedPath)
        case .updateAvailable(let update):
            dismissedForSession = false
            beginDownload(update: update, autoInstall: true)
        default:
            break
        }
    }

    public func retry() {
        popoverOpen = false
        if case let .error(_, retryUpdate, retryCachedPath) = uiState {
            if let upd = retryUpdate, let path = retryCachedPath, targetStatus.canSelfUpdate {
                dismissedForSession = false
                beginPrepareAndInstall(update: upd, cachedPath: path)
                return
            }
            if let upd = retryUpdate {
                dismissedForSession = false
                beginDownload(update: upd, autoInstall: true)
                return
            }
        }
        checkForUpdatesNow()
    }

    public func selectAutomation(_ mode: UpdateAutomation) {
        preferences.automation = mode
        preferencesStore.save(preferences)

        if mode == .download,
           targetStatus.canSelfUpdate,
           case .updateAvailable(let update) = uiState {
            beginDownload(update: update, autoInstall: false)
        }
    }

    public func selectChannel(_ channel: UpdateChannel) {
        guard preferences.channel != channel else { return }
        preferences.channel = channel
        preferences.skippedVersion = ""
        preferencesStore.save(preferences)

        if preferences.automation != .off {
            checkForUpdatesNow()
        }
    }

    // MARK: - Internal Async Pipelines

    private func beginCheck(manual: Bool) {
        cancelNotFoundDismiss()
        generation &+= 1
        let gen = generation
        activeJobTask?.cancel()

        uiState = .checking(manual: manual)
        let channel = preferences.channel
        let curVer = currentVersion
        let svc = service

        activeJobTask = Task { @MainActor [weak self] in
            let nowSecs = Int64(Date().timeIntervalSince1970)
            do {
                let update = try await svc.fetchGitHubReleaseUpdate(
                    currentVersion: curVer,
                    channel: channel
                )
                guard let self, !Task.isCancelled, self.generation == gen else { return }
                self.finishCheck(manual: manual, checkedAtSecs: nowSecs, update: update, error: nil)
            } catch is CancellationError {
                return
            } catch {
                guard let self, !Task.isCancelled, self.generation == gen else { return }
                self.finishCheck(manual: manual, checkedAtSecs: nowSecs, update: nil, error: error.localizedDescription)
            }
        }
    }

    private func finishCheck(
        manual: Bool,
        checkedAtSecs: Int64,
        update: AvailableUpdate?,
        error: String?
    ) {
        if checkedAtSecs > 0 {
            preferences.lastCheckUnixSeconds = checkedAtSecs
            lastCheckDisplay = "Just now"
            preferencesStore.save(preferences)
        }

        if let err = error {
            if manual {
                uiState = .error(message: err, retryUpdate: nil, retryCachedPath: nil)
                dismissedForSession = false
            } else {
                uiState = .idle
            }
            return
        }

        if let upd = update {
            let isSkipped = !manual
                && !preferences.skippedVersion.isEmpty
                && preferences.skippedVersion == upd.version
            if isSkipped {
                uiState = .idle
            } else if preferences.automation == .download && targetStatus.canSelfUpdate {
                dismissedForSession = false
                beginDownload(update: upd, autoInstall: false)
            } else {
                dismissedForSession = false
                uiState = .updateAvailable(upd)
            }
            return
        }

        if manual {
            dismissedForSession = false
            uiState = .notFound(checkedAt: Date())
            scheduleNotFoundAutoDismiss()
        } else {
            uiState = .idle
        }
    }

    private func beginDownload(update: AvailableUpdate, autoInstall: Bool) {
        cancelNotFoundDismiss()
        generation &+= 1
        let gen = generation
        activeJobTask?.cancel()

        uiState = .downloading(
            update: update,
            downloadedBytes: 0,
            totalBytes: update.asset.sizeBytes,
            autoInstall: autoInstall
        )

        let svc = service
        let onProgress: @Sendable (UInt64, UInt64) -> Void = { [weak self] downloaded, total in
            Task { @MainActor [weak self] in
                guard let self, self.generation == gen else { return }
                if case let .downloading(curUpd, _, _, curAuto) = self.uiState {
                    self.uiState = .downloading(
                        update: curUpd,
                        downloadedBytes: downloaded,
                        totalBytes: total,
                        autoInstall: curAuto
                    )
                }
            }
        }
        activeJobTask = Task { @MainActor [weak self] in
            let outcome = await svc.streamDownloadVerified(update: update, onProgress: onProgress)

            guard let self, !Task.isCancelled, self.generation == gen else { return }

            switch outcome {
            case .cancelled:
                self.uiState = .updateAvailable(update)
            case .failed(let err):
                if autoInstall {
                    self.uiState = .error(message: err, retryUpdate: update, retryCachedPath: nil)
                } else {
                    // Background pre-download failed quietly: keep UpdateAvailable pill so user can click to retry
                    self.uiState = .updateAvailable(update)
                }
            case .ready(let path):
                if autoInstall {
                    self.beginPrepareAndInstall(update: update, cachedPath: path)
                } else {
                    self.dismissedForSession = false
                    self.uiState = .readyToInstall(update: update, cachedPath: path)
                }
            }
        }
    }

    private func beginPrepareAndInstall(update: AvailableUpdate, cachedPath: String) {
        cancelNotFoundDismiss()
        generation &+= 1
        let gen = generation
        activeJobTask?.cancel()

        uiState = .preparing(update: update, detail: "Mounting disk image and verifying signature…")

        let cacheDir = service.cacheDirectory
        let targetPath = targetStatus.targetPath
        let pid = ProcessInfo.processInfo.processIdentifier
        let stageDir = cacheDir.appendingPathComponent("stage-\(pid)-\(gen)", isDirectory: true).path

        activeJobTask = Task { @MainActor [weak self] in
            let prepResult = await Task.detached(priority: .userInitiated) {
                MacOSAppUpdateInstaller.prepareArtifact(
                    dmgPath: cachedPath,
                    expectedVersion: update.version,
                    stageDirectory: stageDir
                )
            }.value

            guard let self, !Task.isCancelled, self.generation == gen else { return }

            switch prepResult {
            case .failure(let prepErr):
                self.uiState = .error(
                    message: prepErr.localizedDescription,
                    retryUpdate: update,
                    retryCachedPath: cachedPath
                )
                return

            case .success(let stagedAppPath):
                self.uiState = .installing(
                    update: update,
                    detail: "Installing BakerCalc \(update.version) and relaunching…"
                )

                let installOutcome = await Task.detached(priority: .userInitiated) {
                    MacOSAppUpdateInstaller.installAndScheduleRelaunch(
                        stagedAppPath: stagedAppPath,
                        targetAppPath: targetPath
                    )
                }.value

                guard self.generation == gen else { return }

                switch installOutcome {
                case .relaunchScheduled:
                    self.terminateApp()
                case .cancelled:
                    self.uiState = .readyToInstall(update: update, cachedPath: cachedPath)
                case .failed(let err):
                    self.uiState = .error(
                        message: err,
                        retryUpdate: update,
                        retryCachedPath: cachedPath
                    )
                }
            }
        }
    }

    private func scheduleNotFoundAutoDismiss() {
        cancelNotFoundDismiss()
        notFoundDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(AppUpdateConstants.notFoundAutoDismissSeconds))
            guard !Task.isCancelled, let self else { return }
            if case .notFound = self.uiState {
                self.uiState = .idle
                self.popoverOpen = false
                self.dismissedForSession = false
            }
        }
    }

    private func cancelNotFoundDismiss() {
        notFoundDismissTask?.cancel()
        notFoundDismissTask = nil
    }

    // MARK: - Simulation Mode (Testing & UI Inspection)

    public static func simulatedStateFromEnvironment(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> UpdateUIState? {
        guard let raw = environment["BAKERCALC_UPDATE_SIMULATE"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
              !raw.isEmpty else {
            return nil
        }

        let fakeAsset = ReleaseAssetInfo(
            name: "BakerCalc-v0.8.0-macOS-arm64.dmg",
            downloadURL: "https://github.com/kaalabs/bakercalc/releases/download/v0.8.0/BakerCalc-v0.8.0-macOS-arm64.dmg",
            sizeBytes: 5_240_000,
            sha256Hex: "57f3ac65c1ceb02ba38569bbe5444a929cd70b2f61e1938db671ddb6c73117a7"
        )
        let fakeUpdate = AvailableUpdate(
            tagName: "v0.8.0",
            version: "0.8.0",
            title: "BakerCalc v0.8.0",
            htmlURL: "https://github.com/kaalabs/bakercalc/releases/tag/v0.8.0",
            publishedDate: "Dec 29, 2026",
            isPrerelease: false,
            asset: fakeAsset,
            checksumsURL: nil
        )

        switch raw {
        case "checking":
            return .checking(manual: true)
        case "available":
            return .updateAvailable(fakeUpdate)
        case "downloading":
            return .downloading(update: fakeUpdate, downloadedBytes: 2_310_000, totalBytes: 5_240_000, autoInstall: false)
        case "preparing":
            return .preparing(update: fakeUpdate, detail: "Verifying signature and extracting BakerCalc.app…")
        case "ready":
            return .readyToInstall(update: fakeUpdate, cachedPath: "/tmp/BakerCalc-v0.8.0-macOS-arm64.dmg")
        case "installing":
            return .installing(update: fakeUpdate, detail: "Replacing BakerCalc.app and relaunching…")
        case "not_found":
            return .notFound(checkedAt: Date())
        case "error":
            return .error(
                message: "Could not connect to GitHub. Check your internet connection and retry.",
                retryUpdate: fakeUpdate,
                retryCachedPath: nil
            )
        default:
            return nil
        }
    }
}
