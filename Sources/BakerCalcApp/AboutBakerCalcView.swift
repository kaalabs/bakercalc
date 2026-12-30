import AppKit
import Observation
import SwiftUI
import BakerCalcCore

// MARK: - About Window Controller

/// Dedicated native macOS About window with a full-bleed transparent titlebar,
/// background drag support, Escape-to-close, and live bindings to BakerCalc's state.
@MainActor
final class AboutWindowController: NSObject, NSWindowDelegate {
    static let shared = AboutWindowController()

    private var window: AboutPanelWindow?
    private let screenState = AboutScreenState()

    private override init() {
        super.init()
    }

    func show(
        recipeViewModel: RecipeViewModel,
        bakeLogViewModel: BakeLogViewModel,
        updateViewModel: AppUpdateViewModel
    ) {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let contentView = AboutBakerCalcView(
            state: screenState,
            recipeViewModel: recipeViewModel,
            bakeLogViewModel: bakeLogViewModel,
            updateViewModel: updateViewModel
        )

        let hostingController = NSHostingController(rootView: contentView)
        let panel = AboutPanelWindow(
            contentRect: NSRect(x: 0, y: 0, width: 512, height: 678),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hostingController
        panel.title = "About BakerCalc"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.standardWindowButton(.miniaturizeButton)?.isHidden = true
        panel.standardWindowButton(.zoomButton)?.isHidden = true
        panel.backgroundColor = .windowBackgroundColor
        panel.hasShadow = true
        panel.delegate = self
        panel.setContentSize(NSSize(width: 512, height: 678))
        panel.center()

        self.window = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func windowWillClose(_ notification: Notification) {
        screenState.resetTransientFeedback()
    }
}

/// Custom NSWindow subclass that supports Escape (`cancelOperation`) to close cleanly.
private final class AboutPanelWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

// MARK: - Observable State (Avoids SwiftUIMacros @State for CommandLineTools builds)

enum AboutTab: String, CaseIterable, Identifiable {
    case formula
    case craft
    case shortcuts

    var id: String { rawValue }

    var title: String {
        switch self {
        case .formula: return "Formula"
        case .craft: return "Craft & Mills"
        case .shortcuts: return "Bench Keys"
        }
    }

    var systemImage: String {
        switch self {
        case .formula: return "percent"
        case .craft: return "leaf"
        case .shortcuts: return "keyboard"
        }
    }
}

enum BouleScoringPattern: Int, CaseIterable {
    case classicTriple = 0
    case artisanEar = 1
    case wheatEpi = 2
    case polkaCross = 3

    var displayName: String {
        switch self {
        case .classicTriple: return "Classic 3-Slash"
        case .artisanEar: return "Artisan Ear"
        case .wheatEpi: return "Wheat Épi"
        case .polkaCross: return "Miche Cross"
        }
    }
}

@MainActor
@Observable
final class AboutScreenState {
    var selectedTab: AboutTab = .formula
    var scoringPatternIndex: Int = 0
    var scoreCount: Int = 0
    var lastScoreDate: Date? = nil
    var isBouleHovered: Bool = false
    var isBoulePressed: Bool = false
    var isVersionHovered: Bool = false
    var copiedDiagnostics: Bool = false
    var hoveredFooterID: String? = nil

    private var copyResetTask: Task<Void, Never>?
    private var bounceResetTask: Task<Void, Never>?

    static let bakerProverbs: [String] = [
        "Artisan Baker's Math & AI Baking Studio for macOS",
        "Flour is always 100%. Everything else is poetry in proportion.",
        "Time and temperature are the fifth and sixth ingredients.",
        "1 : 1.25 : 3 — Instant, Active Dry, Fresh. Zero guesswork.",
        "High hydration rewards patience and gentle coil folds.",
        "May your crust blister gold and your crumb sing open.",
        "Pre-fermented flour builds character before the bowl even wakes.",
        "Score boldly at 30° — give the oven spring a path to rise."
    ]

    var activePattern: BouleScoringPattern {
        BouleScoringPattern(rawValue: scoringPatternIndex % BouleScoringPattern.allCases.count) ?? .classicTriple
    }

    var activeTagline: String {
        if scoreCount == 0 {
            return Self.bakerProverbs[0]
        }
        let idx = 1 + ((scoreCount - 1) % (Self.bakerProverbs.count - 1))
        return Self.bakerProverbs[idx]
    }

    func scoreLoaf() {
        scoreCount += 1
        scoringPatternIndex = (scoringPatternIndex + 1) % BouleScoringPattern.allCases.count
        lastScoreDate = Date()
        isBoulePressed = true

        bounceResetTask?.cancel()
        bounceResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            self?.isBoulePressed = false
        }
    }

    func copyDiagnostics(updateViewModel: AppUpdateViewModel) {
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let arch = UpdateArchitecture.current == .arm64 ? "Apple Silicon (arm64)" : "Intel (x86_64)"
        let channel = updateViewModel.preferences.channel.displayName
        let summary = """
        BakerCalc \(updateViewModel.versionDisplay)
        Bundle ID: \(AppVersion.bundleIdentifier)
        Architecture: \(arch)
        macOS: \(osVersion)
        Update Channel: \(channel)
        Repository: \(AppVersion.githubRepoURL)
        """

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(summary, forType: .string)

        copiedDiagnostics = true
        copyResetTask?.cancel()
        copyResetTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.0))
            guard !Task.isCancelled else { return }
            self?.copiedDiagnostics = false
        }
    }

    func resetTransientFeedback() {
        copyResetTask?.cancel()
        bounceResetTask?.cancel()
        copiedDiagnostics = false
        isBoulePressed = false
        isBouleHovered = false
        isVersionHovered = false
        hoveredFooterID = nil
    }
}

// MARK: - Adaptive Palette

private struct AboutPalette {
    let isDark: Bool

    var amber: Color {
        isDark
            ? Color(red: 0.94, green: 0.64, blue: 0.28)
            : Color(red: 0.76, green: 0.41, blue: 0.10)
    }

    var wheat: Color {
        isDark
            ? Color(red: 0.96, green: 0.77, blue: 0.42)
            : Color(red: 0.85, green: 0.62, blue: 0.25)
    }

    var teal: Color {
        isDark
            ? Color(red: 0.32, green: 0.75, blue: 0.76)
            : Color(red: 0.13, green: 0.50, blue: 0.52)
    }

    var heroTop: Color {
        isDark
            ? Color(red: 0.11, green: 0.085, blue: 0.07)
            : Color(red: 0.99, green: 0.965, blue: 0.915)
    }

    var heroMid: Color {
        isDark
            ? Color(red: 0.17, green: 0.115, blue: 0.075)
            : Color(red: 0.965, green: 0.895, blue: 0.765)
    }

    var heroBottom: Color {
        isDark
            ? Color(red: 0.13, green: 0.10, blue: 0.085)
            : Color(red: 0.94, green: 0.84, blue: 0.67)
    }

    var hearthGlow: Color {
        isDark
            ? Color(red: 0.85, green: 0.45, blue: 0.12).opacity(0.36)
            : Color(red: 0.96, green: 0.70, blue: 0.28).opacity(0.42)
    }

    var cardBackground: Color {
        isDark
            ? Color(nsColor: .controlBackgroundColor).opacity(0.85)
            : Color(nsColor: .controlBackgroundColor)
    }

    var cardBorder: Color {
        isDark
            ? Color.white.opacity(0.11)
            : Color(red: 0.46, green: 0.28, blue: 0.10).opacity(0.14)
    }

    var pillBackground: Color {
        isDark
            ? Color.white.opacity(0.08)
            : Color.white.opacity(0.68)
    }

    var pillBorder: Color {
        isDark
            ? Color.white.opacity(0.14)
            : Color(red: 0.55, green: 0.34, blue: 0.12).opacity(0.18)
    }

    var steamColor: Color {
        isDark
            ? Color(red: 1.0, green: 0.95, blue: 0.86)
            : Color.white
    }

    var flourDustPrimary: Color {
        isDark
            ? Color(red: 1.0, green: 0.94, blue: 0.82)
            : Color.white
    }

    var flourDustAccent: Color {
        isDark
            ? Color(red: 0.96, green: 0.72, blue: 0.36)
            : Color(red: 0.76, green: 0.41, blue: 0.10)
    }

    var rulerLine: Color {
        isDark
            ? Color(red: 0.96, green: 0.78, blue: 0.48).opacity(0.14)
            : Color(red: 0.52, green: 0.30, blue: 0.10).opacity(0.13)
    }
}

// MARK: - Main About View

struct AboutBakerCalcView: View {
    @Bindable var state: AboutScreenState
    @Bindable var recipeViewModel: RecipeViewModel
    @Bindable var bakeLogViewModel: BakeLogViewModel
    @Bindable var updateViewModel: AppUpdateViewModel
    @Environment(\.colorScheme) private var colorScheme

    private var palette: AboutPalette {
        AboutPalette(isDark: colorScheme == .dark)
    }

    private var catalogSummary: CatalogOriginSummary {
        CatalogOriginSummary.compute(from: BuiltInFlourCatalog.allFlours)
    }

    var body: some View {
        VStack(spacing: 0) {
            heroHeader
            tabSwitcher
                .padding(.horizontal, 20)
                .padding(.top, 12)
                .padding(.bottom, 10)

            ScrollView(.vertical, showsIndicators: false) {
                Group {
                    switch state.selectedTab {
                    case .formula:
                        formulaTabContent
                    case .craft:
                        craftTabContent
                    case .shortcuts:
                        shortcutsTabContent
                    }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 14)
                .animation(.easeInOut(duration: 0.18), value: state.selectedTab)
            }

            Divider()
            footerBar
        }
        .frame(width: 512, height: 678)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Hero Header (Living Hearth + Interactive Artisan Boule)

    private var heroHeader: some View {
        ZStack(alignment: .top) {
            // Animated Hearth, Steam, Flour Dust & Precision Baker's Ruler Backdrop
            HearthAtmosphereCanvas(
                isDark: colorScheme == .dark,
                isHoveringBoule: state.isBouleHovered,
                lastScoreDate: state.lastScoreDate,
                scoreCount: state.scoreCount
            )
            .ignoresSafeArea(.all, edges: .top)

            VStack(spacing: 8) {
                // Interactive Artisan Boule Emblem
                ZStack(alignment: .bottom) {
                    Button {
                        state.scoreLoaf()
                    } label: {
                        ArtisanBouleEmblem(
                            pattern: state.activePattern,
                            isDark: colorScheme == .dark,
                            isHovered: state.isBouleHovered,
                            isPressed: state.isBoulePressed,
                            lastScoreDate: state.lastScoreDate
                        )
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        withAnimation(.easeOut(duration: 0.16)) {
                            state.isBouleHovered = hovering
                        }
                    }
                    .help("Click the loaf to score it with a different baker's lame pattern")
                }
                .padding(.top, 22)

                // App Name + Subtle Score Badge (anchored trailing so BakerCalc stays dead-center)
                VStack(spacing: 4) {
                    Text(AppVersion.appName)
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .foregroundStyle(.primary)
                        .overlay(alignment: .trailing) {
                            Group {
                                if state.scoreCount > 0 {
                                    Text("\(state.activePattern.displayName) · \(state.scoreCount)×")
                                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                                        .foregroundStyle(palette.amber)
                                        .fixedSize()
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(palette.amber.opacity(colorScheme == .dark ? 0.20 : 0.13), in: Capsule())
                                        .overlay(Capsule().stroke(palette.amber.opacity(0.32), lineWidth: 0.8))
                                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                                } else if state.isBouleHovered {
                                    Text("Click loaf to score")
                                        .font(.system(size: 10, weight: .medium, design: .rounded))
                                        .foregroundStyle(.secondary)
                                        .fixedSize()
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2.5)
                                        .background(palette.pillBackground, in: Capsule())
                                        .overlay(Capsule().stroke(palette.pillBorder, lineWidth: 0.8))
                                        .transition(.opacity)
                                }
                            }
                            .alignmentGuide(.trailing) { d in d[.leading] - 9 }
                            .animation(.spring(response: 0.28, dampingFraction: 0.72), value: state.scoreCount)
                            .animation(.easeOut(duration: 0.15), value: state.isBouleHovered)
                        }

                    Text(state.activeTagline)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .lineLimit(2)
                        .frame(maxWidth: 420, minHeight: 17)
                        .id("tagline-\(state.scoreCount)")
                        .transition(.opacity.combined(with: .offset(y: 2)))
                        .animation(.easeInOut(duration: 0.22), value: state.scoreCount)
                }

                // Metadata Pill Strip (Version Copy + Live Update Status + Platform)
                HStack(spacing: 7) {
                    versionCopyPill
                    updateStatusPill
                    architecturePill
                }
                .padding(.top, 2)
                .padding(.bottom, 12)
            }
            .padding(.horizontal, 20)
        }
        .frame(height: 228)
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(palette.cardBorder)
                .frame(height: 1)
        }
    }

    private var versionCopyPill: some View {
        Button {
            state.copyDiagnostics(updateViewModel: updateViewModel)
        } label: {
            HStack(spacing: 5) {
                Image(systemName: state.copiedDiagnostics ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(state.copiedDiagnostics ? palette.teal : palette.amber)
                Text(
                    state.copiedDiagnostics
                        ? "Copied Diagnostics"
                        : "v\(updateViewModel.currentVersion) · Build \(updateViewModel.currentBuild)"
                )
                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                .foregroundStyle(.primary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                state.isVersionHovered
                    ? palette.amber.opacity(colorScheme == .dark ? 0.22 : 0.14)
                    : palette.pillBackground,
                in: Capsule()
            )
            .overlay(
                Capsule().stroke(
                    state.copiedDiagnostics ? palette.teal.opacity(0.55) : palette.pillBorder,
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            state.isVersionHovered = hovering
        }
        .help("Click to copy BakerCalc version & system diagnostics")
    }

    private var updateStatusPill: some View {
        let labelAndColor = updatePillPresentation
        return Button {
            handleUpdatePillTap()
        } label: {
            HStack(spacing: 5) {
                if labelAndColor.isBusy {
                    ProgressView()
                        .controlSize(.mini)
                        .scaleEffect(0.72)
                        .frame(width: 10, height: 10)
                } else {
                    Circle()
                        .fill(labelAndColor.dotColor)
                        .frame(width: 6.5, height: 6.5)
                }
                Text(labelAndColor.text)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(palette.pillBackground, in: Capsule())
            .overlay(
                Capsule().stroke(
                    labelAndColor.highlight ? labelAndColor.dotColor.opacity(0.5) : palette.pillBorder,
                    lineWidth: 1
                )
            )
        }
        .buttonStyle(.plain)
        .disabled(labelAndColor.isDisabled)
        .help("Check GitHub Releases for BakerCalc updates")
    }

    private var updatePillPresentation: (text: String, dotColor: Color, isBusy: Bool, highlight: Bool, isDisabled: Bool) {
        switch updateViewModel.uiState {
        case .idle:
            return ("Check Updates", palette.teal, false, false, false)
        case .checking:
            return ("Checking…", palette.amber, true, false, true)
        case .notFound:
            return ("Up to Date", .green, false, false, false)
        case .updateAvailable(let info):
            return ("Update \(info.version)", palette.amber, false, true, false)
        case .downloading(let info, let downloaded, let total, _):
            if total > 0 {
                let pct = Int((min(max(Double(downloaded) / Double(total), 0), 1) * 100).rounded())
                return ("Downloading \(pct)%", palette.amber, true, true, true)
            }
            return ("Downloading \(info.version)", palette.amber, true, true, true)
        case .preparing:
            return ("Preparing…", palette.amber, true, true, true)
        case .readyToInstall(let info, _):
            return ("Install \(info.version)", .green, false, true, false)
        case .installing:
            return ("Installing…", .green, true, true, true)
        case .error:
            return ("Retry Check", .orange, false, false, false)
        }
    }

    private func handleUpdatePillTap() {
        switch updateViewModel.uiState {
        case .updateAvailable, .readyToInstall:
            updateViewModel.startInstall()
        case .checking, .downloading, .preparing, .installing:
            break
        default:
            updateViewModel.checkForUpdatesNow()
        }
    }

    private var architecturePill: some View {
        let archLabel = UpdateArchitecture.current == .arm64 ? "Apple Silicon" : "Intel"
        return HStack(spacing: 4) {
            Image(systemName: "cpu")
                .font(.system(size: 9.5, weight: .semibold))
                .foregroundStyle(.secondary)
            Text(archLabel)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4.5)
        .background(palette.pillBackground, in: Capsule())
        .overlay(Capsule().stroke(palette.pillBorder, lineWidth: 1))
    }

    // MARK: - Segmented Tab Switcher

    private var tabSwitcher: some View {
        HStack(spacing: 6) {
            ForEach(AboutTab.allCases) { tab in
                let isSelected = state.selectedTab == tab
                Button {
                    withAnimation(.easeInOut(duration: 0.18)) {
                        state.selectedTab = tab
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 11, weight: .semibold))
                        Text(tab.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                    }
                    .foregroundStyle(isSelected ? palette.amber : .secondary)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6.5)
                    .background(
                        isSelected
                            ? palette.amber.opacity(colorScheme == .dark ? 0.18 : 0.12)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 8)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                isSelected ? palette.amber.opacity(0.45) : Color.clear,
                                lineWidth: 1
                            )
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.cardBorder, lineWidth: 1))
    }

    // MARK: - Tab 1: Master Formula of BakerCalc

    private var formulaTabContent: some View {
        let summary = catalogSummary
        return VStack(spacing: 12) {
            // The Artisan Baker's Formula Card
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center) {
                    HStack(spacing: 5) {
                        Image(systemName: "scalemass.fill")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(palette.amber)
                        Text("MASTER FORMULA · BAKERCALC")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("TOTAL FLOUR = 100%")
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.amber)
                        .padding(.horizontal, 6.5)
                        .padding(.vertical, 2)
                        .background(palette.amber.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                }

                Divider()
                    .opacity(0.6)

                VStack(spacing: 8.5) {
                    formulaRow(
                        percent: "100.0%",
                        barFraction: 1.0,
                        barColor: palette.wheat,
                        ingredient: "Native macOS Craft",
                        detail: "SwiftUI · AppKit · CoreGraphics 2× A5 Vector Print"
                    )
                    formulaRow(
                        percent: "75.0%",
                        barFraction: 0.75,
                        barColor: palette.teal,
                        ingredient: "Artisan Bakery Math",
                        detail: "SFBI & Hamelman Solver · Dual Hydration · Pan Scalers"
                    )
                    formulaRow(
                        percent: "20.0%",
                        barFraction: 0.32,
                        barColor: palette.amber,
                        ingredient: "Artisan Mill Heritage",
                        detail: "\(summary.totalFlours) flours · \(summary.millCount) renowned mills · \(summary.countryCount) nations"
                    )
                    formulaRow(
                        percent: "2.0%",
                        barFraction: 0.14,
                        barColor: Color.purple.opacity(colorScheme == .dark ? 0.85 : 0.72),
                        ingredient: "Gemini AI Craft",
                        detail: "Recipe Check · Baker Consultant · Multimodal Bake Coach"
                    )
                }

                Divider()
                    .opacity(0.6)

                HStack(alignment: .center, spacing: 6) {
                    Text("Total Dough Mass")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                    Text("(levain folded into flour)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("177.0%")
                        .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                        .foregroundStyle(palette.teal)
                    Text("Zero Double-Counting")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.teal)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(palette.teal.opacity(colorScheme == .dark ? 0.18 : 0.11), in: Capsule())
                }
            }
            .padding(14)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.cardBorder, lineWidth: 1))

            // Live Bakery Bench Telemetry Strip
            VStack(alignment: .leading, spacing: 7) {
                Text("YOUR BAKERY BENCH")
                    .font(.system(size: 9.5, weight: .bold))
                    .tracking(0.8)
                    .foregroundStyle(.secondary)
                    .padding(.leading, 2)

                HStack(spacing: 8) {
                    benchStatTile(
                        value: "\(BreadStyleRegistry.allTemplates.count)",
                        label: "Bread Styles",
                        icon: "square.grid.2x2",
                        tint: palette.amber
                    )
                    benchStatTile(
                        value: "\(recipeViewModel.flourDatabase.count)",
                        label: "Flours in DB",
                        icon: "leaf",
                        tint: palette.teal
                    )
                    benchStatTile(
                        value: "\(recipeViewModel.savedRecipes.count)",
                        label: "Saved Recipes",
                        icon: "book.pages",
                        tint: palette.wheat
                    )
                    benchStatTile(
                        value: "\(bakeLogViewModel.logs.count)",
                        label: "Logged Bakes",
                        icon: "flame",
                        tint: Color.orange
                    )
                }
            }
        }
    }

    private func formulaRow(
        percent: String,
        barFraction: CGFloat,
        barColor: Color,
        ingredient: String,
        detail: String
    ) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(percent)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(.primary)
                .frame(width: 50, alignment: .trailing)

            Capsule()
                .fill(barColor.opacity(0.22))
                .frame(width: 40, height: 6)
                .overlay(alignment: .leading) {
                    Capsule()
                        .fill(barColor)
                        .frame(width: max(6, 40 * barFraction), height: 6)
                }

            VStack(alignment: .leading, spacing: 1) {
                Text(ingredient)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.primary)
                Text(detail)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private func benchStatTile(value: String, label: String, icon: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(tint)
                Spacer()
                Text(value)
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
            }
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(palette.cardBorder, lineWidth: 1))
    }

    // MARK: - Tab 2: Craft & Mill Heritage

    private var craftTabContent: some View {
        let summary = catalogSummary
        return VStack(spacing: 11) {
            // Bakery Standards & Lineage
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "book.closed.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(palette.amber)
                    Text("ARTISAN BAKERY MATH LINEAGE")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                }

                Text("Engineered around professional artisan bakery math standards so home bakers and micro-bakeries share one exact vocabulary — from true hydration and pre-fermented flour to rheology-aware flour blends.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    lineageChip("SFBI Standards")
                    lineageChip("Jeffrey Hamelman")
                    lineageChip("King Arthur")
                    lineageChip("Tartine")
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.cardBorder, lineWidth: 1))

            // Built-in Mill Provenance Grid
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    HStack(spacing: 6) {
                        Image(systemName: "globe")
                            .font(.system(size: 11))
                            .foregroundStyle(palette.teal)
                        Text("BUILT-IN MILL PROVENANCE")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.8)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(summary.millCount) mills · \(summary.totalFlours) flours")
                        .font(.system(size: 10, weight: .semibold, design: .monospaced))
                        .foregroundStyle(palette.teal)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 6),
                        GridItem(.flexible(), spacing: 6),
                        GridItem(.flexible(), spacing: 6)
                    ],
                    spacing: 6
                ) {
                    ForEach(summary.countries) { entry in
                        HStack(spacing: 5) {
                            Text(entry.flag)
                                .font(.system(size: 12))
                            Text(entry.name)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 2)
                            Text("\(entry.flourCount)")
                                .font(.system(size: 10, weight: .bold, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            Color(nsColor: .windowBackgroundColor).opacity(colorScheme == .dark ? 0.55 : 0.75),
                            in: RoundedRectangle(cornerRadius: 7)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .stroke(palette.cardBorder, lineWidth: 0.75)
                        )
                    }
                }
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.cardBorder, lineWidth: 1))

            // Engineering Craft Badges
            HStack(spacing: 6) {
                techBadge(icon: "swift", title: "Swift 6")
                techBadge(icon: "key.fill", title: "Keychain")
                techBadge(icon: "checkmark.shield.fill", title: "SHA-256")
                techBadge(icon: "sparkles", title: "Gemini API")
            }
        }
    }

    private func lineageChip(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(palette.amber)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(palette.amber.opacity(colorScheme == .dark ? 0.16 : 0.10), in: Capsule())
            .overlay(Capsule().stroke(palette.amber.opacity(0.26), lineWidth: 0.8))
    }

    private func techBadge(icon: String, title: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(palette.teal)
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .frame(maxWidth: .infinity)
        .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(palette.cardBorder, lineWidth: 1))
    }

    // MARK: - Tab 3: Bench Keys & Bakery Math Reference

    private var shortcutsTabContent: some View {
        let shortcuts: [(key: String, label: String)] = [
            ("⌘N", "New Bread-Style Template"),
            ("⌘S", "Save / Update Recipe"),
            ("⌘P", "Print 2× A5 Sheet"),
            ("⇧⌘E", "Export Vector PDF"),
            ("⇧⌘F", "Flour Database"),
            ("⌥⌘F", "AI Flour Web Search"),
            ("⇧⌘L", "Baker's Log"),
            ("⇧⌘A", "AI Recipe Check"),
            ("⇧⌘K", "AI Baker Consultant"),
            ("⌘,", "Settings & Updates")
        ]

        return VStack(spacing: 11) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "command")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.amber)
                    Text("WORKBENCH KEYBOARD SHORTCUTS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                }

                LazyVGrid(
                    columns: [
                        GridItem(.flexible(), spacing: 8),
                        GridItem(.flexible(), spacing: 8)
                    ],
                    spacing: 6.5
                ) {
                    ForEach(shortcuts, id: \.key) { item in
                        HStack(spacing: 7) {
                            Text(item.key)
                                .font(.system(size: 10.5, weight: .bold, design: .monospaced))
                                .foregroundStyle(palette.amber)
                                .frame(minWidth: 36)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 3)
                                .background(
                                    palette.amber.opacity(colorScheme == .dark ? 0.16 : 0.10),
                                    in: RoundedRectangle(cornerRadius: 5)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 5)
                                        .stroke(palette.amber.opacity(0.28), lineWidth: 0.8)
                                )
                            Text(item.label)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Spacer(minLength: 0)
                        }
                    }
                }
            }
            .padding(13)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.cardBorder, lineWidth: 1))

            // Pocket Baker's Math Reference Card
            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Image(systemName: "function")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(palette.teal)
                    Text("POCKET BAKER'S MATH CONSTANTS")
                        .font(.system(size: 10, weight: .bold))
                        .tracking(0.8)
                        .foregroundStyle(.secondary)
                }

                mathReferenceRow(
                    label: "Yeast Ratio",
                    equation: "1.0 Instant  :  1.25 Active Dry  :  3.0 Fresh"
                )
                mathReferenceRow(
                    label: "Preferment Split",
                    equation: "Flour = W ÷ (1 + H)   ·   Water = W − Flour"
                )
                mathReferenceRow(
                    label: "True Hydration",
                    equation: "(Net Water + Preferment Water) ÷ Total Flour"
                )
                mathReferenceRow(
                    label: "DDT Water °C",
                    equation: "(3 × Target FDT) − Room − Flour − Friction"
                )
            }
            .padding(13)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.cardBackground, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(palette.cardBorder, lineWidth: 1))
        }
    }

    private func mathReferenceRow(label: String, equation: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(.secondary)
                .frame(width: 96, alignment: .leading)
            Text(equation)
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
    }

    // MARK: - Footer Bar

    private var footerBar: some View {
        HStack(spacing: 10) {
            Text("© 2026 Remco Kortekaas · kaalabs")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)

            Spacer()

            footerLinkButton(
                id: "github",
                title: "GitHub",
                systemImage: "chevron.left.forwardslash.chevron.right"
            ) {
                if let url = URL(string: AppVersion.githubRepoURL) {
                    NSWorkspace.shared.open(url)
                }
            }

            footerLinkButton(
                id: "releases",
                title: "Releases",
                systemImage: "shippingbox"
            ) {
                if let url = URL(string: AppVersion.githubReleasesBaseURL) {
                    NSWorkspace.shared.open(url)
                }
            }

            footerLinkButton(
                id: "copy",
                title: state.copiedDiagnostics ? "Copied" : "Copy Info",
                systemImage: state.copiedDiagnostics ? "checkmark" : "doc.on.doc"
            ) {
                state.copyDiagnostics(updateViewModel: updateViewModel)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private func footerLinkButton(
        id: String,
        title: String,
        systemImage: String,
        action: @escaping () -> Void
    ) -> some View {
        let isHovered = state.hoveredFooterID == id
        return Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: .medium))
            }
            .foregroundStyle(isHovered ? palette.amber : .secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(
                isHovered ? palette.amber.opacity(colorScheme == .dark ? 0.16 : 0.10) : Color.clear,
                in: RoundedRectangle(cornerRadius: 6)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            state.hoveredFooterID = hovering ? id : (state.hoveredFooterID == id ? nil : state.hoveredFooterID)
        }
    }
}

// MARK: - Living Hearth Atmosphere Canvas (Steam, Flour Dust & Precision Ruler)

private struct HearthAtmosphereCanvas: View {
    let isDark: Bool
    let isHoveringBoule: Bool
    let lastScoreDate: Date?
    let scoreCount: Int

    private struct DustMote {
        let baseX: Double
        let baseY: Double
        let radius: Double
        let speedY: Double
        let driftAmp: Double
        let driftFreq: Double
        let phase: Double
        let isAccent: Bool
    }

    private static let motes: [DustMote] = (0..<26).map { i in
        // Deterministic pseudo-random distribution so motes never jump between redraws
        let f = Double(i)
        let x = (sin(f * 12.9898 + 1.3) * 43758.5453).truncatingRemainder(dividingBy: 1.0)
        let y = (sin(f * 78.233 + 4.7) * 24634.6345).truncatingRemainder(dividingBy: 1.0)
        let r = (sin(f * 39.425 + 2.1) * 19532.1234).truncatingRemainder(dividingBy: 1.0)
        return DustMote(
            baseX: abs(x),
            baseY: abs(y),
            radius: 1.1 + abs(r) * 1.9,
            speedY: 0.018 + abs(r) * 0.028,
            driftAmp: 6.0 + abs(x) * 14.0,
            driftFreq: 0.45 + abs(y) * 0.55,
            phase: f * 0.73,
            isAccent: i % 3 == 0
        )
    }

    var body: some View {
        let palette = AboutPalette(isDark: isDark)

        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let now = timeline.date
            let t = now.timeIntervalSinceReferenceDate

            Canvas { ctx, size in
                let fullRect = CGRect(origin: .zero, size: size)

                // 1. Warm Hearth Base Gradient
                ctx.fill(
                    Path(fullRect),
                    with: .linearGradient(
                        Gradient(colors: [palette.heroTop, palette.heroMid, palette.heroBottom]),
                        startPoint: CGPoint(x: size.width * 0.5, y: 0),
                        endPoint: CGPoint(x: size.width * 0.5, y: size.height)
                    )
                )

                // 2. Radial Oven Glow Behind the Boule
                let glowCenter = CGPoint(x: size.width * 0.5, y: 74)
                let pulse = 0.94 + 0.06 * sin(t * 1.2)
                let hoverBoost: Double = isHoveringBoule ? 1.16 : 1.0
                let glowRadius = 158.0 * pulse * hoverBoost
                ctx.fill(
                    Path(fullRect),
                    with: .radialGradient(
                        Gradient(colors: [
                            palette.hearthGlow.opacity(isHoveringBoule ? 1.0 : 0.85),
                            palette.hearthGlow.opacity(0.28),
                            Color.clear
                        ]),
                        center: glowCenter,
                        startRadius: 12,
                        endRadius: glowRadius
                    )
                )

                // 3. Subtle Baker's Ruler / Percentage Scale Along Bottom Edge
                let tickSpacing: CGFloat = 12
                let tickCount = Int(size.width / tickSpacing)
                var rulerPath = Path()
                for idx in 0...tickCount {
                    let x = CGFloat(idx) * tickSpacing
                    let isMajor = idx % 5 == 0
                    let tickH: CGFloat = isMajor ? 9 : 4.5
                    rulerPath.move(to: CGPoint(x: x, y: size.height))
                    rulerPath.addLine(to: CGPoint(x: x, y: size.height - tickH))
                }
                ctx.stroke(rulerPath, with: .color(palette.rulerLine), lineWidth: 1)

                // 4. Gently Rising Artisan Steam Wisps Above the Boule
                let steamOffsets: [(dx: CGFloat, phase: Double, height: CGFloat, amp: CGFloat)] = [
                    (-22, 0.0, 44, 5.5),
                    (0, 1.9, 52, 6.5),
                    (22, 3.6, 42, 5.0)
                ]
                for wisp in steamOffsets {
                    var path = Path()
                    let baseX = size.width * 0.5 + wisp.dx
                    let startY: CGFloat = 42
                    let steps = 14
                    for s in 0...steps {
                        let progress = CGFloat(s) / CGFloat(steps)
                        let y = startY - progress * wisp.height
                        let wave = sin(t * 1.45 + wisp.phase + Double(progress) * 4.2) * Double(wisp.amp) * Double(progress)
                        let pt = CGPoint(x: baseX + CGFloat(wave), y: y)
                        if s == 0 {
                            path.move(to: pt)
                        } else {
                            path.addLine(to: pt)
                        }
                    }
                    let breath = 0.65 + 0.35 * sin(t * 1.1 + wisp.phase)
                    let baseOpacity = isDark ? 0.22 : 0.58
                    ctx.stroke(
                        path,
                        with: .linearGradient(
                            Gradient(colors: [
                                palette.steamColor.opacity(0.0),
                                palette.steamColor.opacity(baseOpacity * breath),
                                palette.steamColor.opacity(0.0)
                            ]),
                            startPoint: CGPoint(x: baseX, y: startY),
                            endPoint: CGPoint(x: baseX, y: startY - wisp.height)
                        ),
                        style: StrokeStyle(lineWidth: 2.2, lineCap: .round)
                    )
                }

                // 5. Ambient Drifting Flour-Dust Motes
                for mote in Self.motes {
                    let yProgress = (mote.baseY - t * mote.speedY).truncatingRemainder(dividingBy: 1.0)
                    let wrappedY = yProgress < 0 ? yProgress + 1.0 : yProgress
                    let py = wrappedY * size.height
                    let px = mote.baseX * size.width + sin(t * mote.driftFreq + mote.phase) * mote.driftAmp
                    let edgeFade = min(wrappedY * 5.0, (1.0 - wrappedY) * 5.0, 1.0)
                    let twinkle = 0.55 + 0.45 * sin(t * 1.8 + mote.phase * 2.0)
                    let alpha = edgeFade * twinkle * (mote.isAccent ? (isDark ? 0.42 : 0.26) : (isDark ? 0.36 : 0.68))

                    let dotRect = CGRect(
                        x: px - mote.radius,
                        y: py - mote.radius,
                        width: mote.radius * 2,
                        height: mote.radius * 2
                    )
                    ctx.fill(
                        Path(ellipseIn: dotRect),
                        with: .color((mote.isAccent ? palette.flourDustAccent : palette.flourDustPrimary).opacity(alpha))
                    )
                }

                // 6. Interactive Flour-Dust Burst on Loaf Score!
                if let scoreDate = lastScoreDate {
                    let elapsed = now.timeIntervalSince(scoreDate)
                    let duration = 0.95
                    if elapsed >= 0 && elapsed < duration {
                        let p = elapsed / duration
                        let eased = 1.0 - pow(1.0 - p, 2.6)
                        let fade = pow(1.0 - p, 1.4)
                        let origin = CGPoint(x: size.width * 0.5, y: 74)
                        let particleCount = 18

                        for idx in 0..<particleCount {
                            let seed = Double(idx + scoreCount * 7)
                            let angle = (Double(idx) / Double(particleCount)) * (.pi * 2.0) + sin(seed) * 0.25
                            let dist = (38.0 + abs(sin(seed * 3.7)) * 48.0) * eased
                            let gravity = 18.0 * p * p
                            let px = origin.x + cos(angle) * dist
                            let py = origin.y + sin(angle) * dist * 0.72 + gravity
                            let radius = (1.6 + abs(cos(seed * 2.3)) * 2.0) * (1.0 - p * 0.45)

                            let rect = CGRect(x: px - radius, y: py - radius, width: radius * 2, height: radius * 2)
                            ctx.fill(
                                Path(ellipseIn: rect),
                                with: .color(palette.flourDustPrimary.opacity((isDark ? 0.85 : 0.95) * fade))
                            )
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Interactive Vector Artisan Boule Emblem

private struct ArtisanBouleEmblem: View {
    let pattern: BouleScoringPattern
    let isDark: Bool
    let isHovered: Bool
    let isPressed: Bool
    let lastScoreDate: Date?

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let gleamProgress: Double = {
                guard let scoreDate = lastScoreDate else { return -1 }
                let dt = timeline.date.timeIntervalSince(scoreDate)
                guard dt >= 0 && dt <= 0.45 else { return -1 }
                return dt / 0.45
            }()

            Canvas { ctx, size in
                let s = min(size.width, size.height)
                let cardRect = CGRect(x: 2, y: 2, width: s - 4, height: s - 4)
                let cornerRadius = cardRect.width * 0.23
                let cardPath = Path(roundedRect: cardRect, cornerRadius: cornerRadius)

                // Golden-crust to rich terracotta squircle gradient (matches AppIcon.icns)
                ctx.fill(
                    cardPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 0.95, green: 0.73, blue: 0.37),
                            Color(red: 0.74, green: 0.39, blue: 0.11)
                        ]),
                        startPoint: CGPoint(x: cardRect.midX, y: cardRect.minY),
                        endPoint: CGPoint(x: cardRect.midX, y: cardRect.maxY)
                    )
                )

                // Subtle top specular highlight for glass craft depth
                ctx.fill(
                    cardPath,
                    with: .radialGradient(
                        Gradient(colors: [
                            Color.white.opacity(0.28),
                            Color.white.opacity(0.0)
                        ]),
                        center: CGPoint(x: cardRect.midX, y: cardRect.minY + cardRect.height * 0.12),
                        startRadius: 2,
                        endRadius: cardRect.width * 0.65
                    )
                )

                // Inner rim highlight
                ctx.stroke(
                    cardPath,
                    with: .color(Color.white.opacity(isHovered ? 0.48 : 0.30)),
                    lineWidth: 1.25
                )

                // Crisp "100%" baker's math badge
                let badge = Text("100%")
                    .font(.system(size: s * 0.22, weight: .heavy, design: .rounded))
                    .foregroundColor(Color(red: 1.0, green: 0.98, blue: 0.93).opacity(0.96))
                ctx.draw(
                    ctx.resolve(badge),
                    at: CGPoint(x: cardRect.midX, y: cardRect.minY + cardRect.height * 0.24),
                    anchor: .center
                )

                // Sculpted Artisan Boule Dome
                let loafW = cardRect.width * 0.68
                let loafH = cardRect.height * 0.39
                let loafLeft = cardRect.midX - loafW * 0.5
                let loafBottom = cardRect.maxY - cardRect.height * 0.19
                let loafTop = loafBottom - loafH

                var loafPath = Path()
                loafPath.move(to: CGPoint(x: loafLeft + loafW * 0.08, y: loafBottom))
                loafPath.addLine(to: CGPoint(x: loafLeft + loafW * 0.92, y: loafBottom))
                loafPath.addQuadCurve(
                    to: CGPoint(x: loafLeft + loafW, y: loafBottom - loafH * 0.28),
                    control: CGPoint(x: loafLeft + loafW, y: loafBottom)
                )
                loafPath.addCurve(
                    to: CGPoint(x: loafLeft, y: loafBottom - loafH * 0.28),
                    control1: CGPoint(x: loafLeft + loafW * 0.94, y: loafTop - loafH * 0.15),
                    control2: CGPoint(x: loafLeft + loafW * 0.06, y: loafTop - loafH * 0.15)
                )
                loafPath.addQuadCurve(
                    to: CGPoint(x: loafLeft + loafW * 0.08, y: loafBottom),
                    control: CGPoint(x: loafLeft, y: loafBottom)
                )
                loafPath.closeSubpath()

                ctx.fill(
                    loafPath,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color(red: 1.0, green: 0.975, blue: 0.92),
                            Color(red: 0.96, green: 0.89, blue: 0.77)
                        ]),
                        startPoint: CGPoint(x: cardRect.midX, y: loafTop),
                        endPoint: CGPoint(x: cardRect.midX, y: loafBottom)
                    )
                )

                // Dynamic Baker's Lame Scoring Pattern
                let slashColor = Color(red: 0.70, green: 0.35, blue: 0.09)
                let slashWidth = max(2.2, s * 0.032)
                var scorePath = Path()

                switch pattern {
                case .classicTriple:
                    for offset in [-0.19, 0.0, 0.19] {
                        let cx = cardRect.midX + loafW * offset
                        let cy = loafBottom - loafH * 0.54
                        let dx = loafW * 0.075
                        let dy = loafH * 0.24
                        scorePath.move(to: CGPoint(x: cx - dx, y: cy + dy))
                        scorePath.addLine(to: CGPoint(x: cx + dx, y: cy - dy))
                    }

                case .artisanEar:
                    let start = CGPoint(x: loafLeft + loafW * 0.22, y: loafBottom - loafH * 0.36)
                    let end = CGPoint(x: loafLeft + loafW * 0.78, y: loafBottom - loafH * 0.68)
                    let ctrl = CGPoint(x: cardRect.midX - loafW * 0.04, y: loafBottom - loafH * 0.84)
                    scorePath.move(to: start)
                    scorePath.addQuadCurve(to: end, control: ctrl)

                case .wheatEpi:
                    // Delicate central spine + chevron leaf cuts
                    let leftPt = CGPoint(x: loafLeft + loafW * 0.22, y: loafBottom - loafH * 0.48)
                    let rightPt = CGPoint(x: loafLeft + loafW * 0.78, y: loafBottom - loafH * 0.58)
                    scorePath.move(to: leftPt)
                    scorePath.addLine(to: rightPt)
                    for step in [0.34, 0.50, 0.66] {
                        let sx = loafLeft + loafW * step
                        let sy = loafBottom - loafH * (0.48 + (step - 0.22) * 0.18)
                        scorePath.move(to: CGPoint(x: sx, y: sy))
                        scorePath.addLine(to: CGPoint(x: sx - loafW * 0.07, y: sy - loafH * 0.20))
                        scorePath.move(to: CGPoint(x: sx, y: sy))
                        scorePath.addLine(to: CGPoint(x: sx - loafW * 0.06, y: sy + loafH * 0.18))
                    }

                case .polkaCross:
                    let cx = cardRect.midX
                    let cy = loafBottom - loafH * 0.54
                    let rx = loafW * 0.19
                    let ry = loafH * 0.24
                    scorePath.move(to: CGPoint(x: cx - rx, y: cy - ry))
                    scorePath.addLine(to: CGPoint(x: cx + rx, y: cy + ry))
                    scorePath.move(to: CGPoint(x: cx + rx, y: cy - ry))
                    scorePath.addLine(to: CGPoint(x: cx - rx, y: cy + ry))
                }

                ctx.stroke(
                    scorePath,
                    with: .color(slashColor),
                    style: StrokeStyle(
                        lineWidth: pattern == .wheatEpi ? slashWidth * 0.80 : slashWidth,
                        lineCap: .round,
                        lineJoin: .round
                    )
                )

                // Metallic golden gleam sweep right after scoring
                if gleamProgress >= 0 {
                    let opacity = sin(gleamProgress * .pi) * 0.75
                    ctx.stroke(
                        scorePath,
                        with: .color(Color(red: 1.0, green: 0.94, blue: 0.70).opacity(opacity)),
                        style: StrokeStyle(lineWidth: slashWidth * 0.55, lineCap: .round)
                    )
                }
            }
            .frame(width: 88, height: 88)
            .shadow(
                color: Color(red: 0.62, green: 0.28, blue: 0.04).opacity(isDark ? 0.55 : (isHovered ? 0.36 : 0.24)),
                radius: isHovered ? 16 : 10,
                x: 0,
                y: isHovered ? 7 : 5
            )
            .scaleEffect(isPressed ? 1.09 : (isHovered ? 1.04 : 1.0))
            .rotation3DEffect(
                .degrees(isHovered ? 5 : 0),
                axis: (x: 1, y: -0.6, z: 0),
                perspective: 0.5
            )
            .animation(.spring(response: 0.32, dampingFraction: 0.56), value: isPressed)
            .animation(.easeOut(duration: 0.18), value: isHovered)
        }
    }
}

// MARK: - Dynamic Built-in Flour Catalog Summary

private struct CatalogOriginSummary {
    struct CountryEntry: Identifiable {
        let name: String
        let flag: String
        let flourCount: Int
        var id: String { name }
    }

    let totalFlours: Int
    let millCount: Int
    let countryCount: Int
    let countries: [CountryEntry]

    static func compute(from flours: [FlourProfile]) -> CatalogOriginSummary {
        let brands = Set(flours.map(\.brand))
        var byCountry: [String: Int] = [:]
        for flour in flours {
            let trimmedCountry = flour.country.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedCountry.isEmpty {
                byCountry[trimmedCountry, default: 0] += 1
            }
        }
        let sortedCountries = byCountry
            .map { CountryEntry(name: $0.key, flag: flagEmoji(for: $0.key), flourCount: $0.value) }
            .sorted { lhs, rhs in
                if lhs.flourCount != rhs.flourCount {
                    return lhs.flourCount > rhs.flourCount
                }
                return lhs.name < rhs.name
            }

        return CatalogOriginSummary(
            totalFlours: flours.count,
            millCount: brands.count,
            countryCount: sortedCountries.count,
            countries: sortedCountries
        )
    }

    private static func flagEmoji(for country: String) -> String {
        switch country.lowercased() {
        case "italy": return "🇮🇹"
        case "france": return "🇫🇷"
        case "germany": return "🇩🇪"
        case "united kingdom", "uk": return "🇬🇧"
        case "netherlands": return "🇳🇱"
        case "switzerland": return "🇨🇭"
        case "austria": return "🇦🇹"
        case "sweden": return "🇸🇪"
        case "denmark": return "🇩🇰"
        case "spain": return "🇪🇸"
        default: return "🌾"
        }
    }
}
