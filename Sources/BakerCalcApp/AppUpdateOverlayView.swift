import AppKit
import Combine
import SwiftUI
import BakerCalcCore

// MARK: - Rex-Style Liquid Glass Palette & Constants

private enum UpdatePillLayout {
    static let pillHeight: CGFloat = 38
    static let innerHeight: CGFloat = 24
    static let textMinWidth: CGFloat = 84
    static let textMaxWidth: CGFloat = 180
    static let fadeWidth: CGFloat = 16
    static let edgeInset: CGFloat = 16
    static let popoverWidth: CGFloat = 308
    static let popoverGap: CGFloat = 8
}

private struct UpdatePillPalette {
    let isDark: Bool

    var pillBackground: Color {
        isDark
            ? Color(red: 34 / 255, green: 34 / 255, blue: 36 / 255, opacity: 0.94)
            : Color(red: 1, green: 1, blue: 1, opacity: 0.92)
    }

    var pillFadeBackground: Color {
        isDark
            ? Color(red: 34 / 255, green: 34 / 255, blue: 36 / 255)
            : Color.white
    }

    var pillRim: Color {
        isDark
            ? Color.white.opacity(0.16)
            : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255, opacity: 0.18)
    }

    var readyForeground: Color {
        isDark
            ? Color(red: 74 / 255, green: 222 / 255, blue: 128 / 255)
            : Color(red: 21 / 255, green: 128 / 255, blue: 61 / 255)
    }

    var readyButtonBackground: Color {
        isDark
            ? Color(red: 43 / 255, green: 63 / 255, blue: 48 / 255)
            : Color(red: 22 / 255, green: 163 / 255, blue: 74 / 255, opacity: 0.14)
    }

    var accentForeground: Color {
        isDark
            ? Color(red: 96 / 255, green: 165 / 255, blue: 250 / 255)
            : Color(red: 26 / 255, green: 107 / 255, blue: 224 / 255)
    }

    var accentButtonBackground: Color {
        isDark
            ? Color(red: 37 / 255, green: 54 / 255, blue: 78 / 255)
            : Color(red: 26 / 255, green: 107 / 255, blue: 224 / 255, opacity: 0.13)
    }

    var warnForeground: Color {
        isDark
            ? Color(red: 251 / 255, green: 191 / 255, blue: 36 / 255)
            : Color(red: 180 / 255, green: 83 / 255, blue: 9 / 255)
    }

    var warnButtonBackground: Color {
        isDark
            ? Color(red: 68 / 255, green: 54 / 255, blue: 30 / 255)
            : Color(red: 217 / 255, green: 119 / 255, blue: 6 / 255, opacity: 0.14)
    }

    var closeBackground: Color {
        isDark
            ? Color(red: 49 / 255, green: 49 / 255, blue: 49 / 255)
            : Color(red: 15 / 255, green: 23 / 255, blue: 42 / 255, opacity: 0.08)
    }

    var closeForeground: Color {
        isDark
            ? Color(red: 237 / 255, green: 237 / 255, blue: 237 / 255)
            : Color(red: 60 / 255, green: 64 / 255, blue: 74 / 255)
    }

    var popoverFooterBackground: Color {
        isDark
            ? Color(red: 34 / 255, green: 34 / 255, blue: 42 / 255)
            : Color(red: 243 / 255, green: 245 / 255, blue: 249 / 255)
    }

    var popoverFooterHoverBackground: Color {
        isDark
            ? Color(red: 46 / 255, green: 46 / 255, blue: 56 / 255)
            : Color(red: 232 / 255, green: 236 / 255, blue: 244 / 255)
    }

    func stateColors(for state: UpdateUIState) -> (fg: Color, btnBg: Color) {
        switch state {
        case .readyToInstall:
            return (readyForeground, readyButtonBackground)
        case .updateAvailable, .notFound:
            return (accentForeground, accentButtonBackground)
        case .error:
            return (warnForeground, warnButtonBackground)
        default:
            return (.primary, accentButtonBackground)
        }
    }
}

// MARK: - Circular Progress Ring

private struct UpdateProgressRing: View {
    let progress: Double
    let color: Color

    var body: some View {
        let clamped = min(max(progress, 0.0), 1.0)
        ZStack {
            Circle()
                .stroke(color.opacity(0.24), lineWidth: 2.0)
            if clamped > 0.01 {
                Circle()
                    .trim(from: 0, to: clamped)
                    .stroke(color, style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: 16, height: 16)
    }
}

// MARK: - Floating Update Pill & Popover Modifier

struct AppUpdateOverlayModifier: ViewModifier {
    @Bindable var updateVM: AppUpdateViewModel
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content
            .overlay {
                if updateVM.popoverOpen && updateVM.uiState != .idle {
                    UpdatePopoverBackdrop(updateVM: updateVM)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if updateVM.isPillVisible {
                    FloatingUpdatePillView(updateVM: updateVM)
                        .padding(UpdatePillLayout.edgeInset)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .animation(.easeOut(duration: 0.18), value: updateVM.isPillVisible)
            .animation(.easeOut(duration: 0.16), value: updateVM.popoverOpen)
    }
}

extension View {
    func appUpdateOverlay(updateVM: AppUpdateViewModel) -> some View {
        modifier(AppUpdateOverlayModifier(updateVM: updateVM))
    }
}

// MARK: - Floating Liquid Glass Update Pill

private struct FloatingUpdatePillView: View {
    @Bindable var updateVM: AppUpdateViewModel
    @Environment(\.colorScheme) private var colorScheme

    private static let pillNSFont = NSFont.systemFont(ofSize: 13, weight: .medium)

    private func measureTextWidth(_ text: String) -> CGFloat {
        let attrs: [NSAttributedString.Key: Any] = [.font: Self.pillNSFont]
        return ceil((text as NSString).size(withAttributes: attrs).width) + 2
    }

    var body: some View {
        let palette = UpdatePillPalette(isDark: colorScheme == .dark)
        let st = updateVM.uiState
        let label = st.pillText
        let reserved = st.pillReservedText
        let ctaLabel = st.pillCTALabel(canSelfUpdate: updateVM.targetStatus.canSelfUpdate)
        let hasCTA = ctaLabel != nil
        let hasClose = st.pillHasClose
        let colors = palette.stateColors(for: st)

        let fullTextWidth = measureTextWidth(label)
        let reservedWidth = measureTextWidth(reserved)
        let targetWidth = max(fullTextWidth, reservedWidth)
        let viewportWidth = min(targetWidth, UpdatePillLayout.textMaxWidth)
        let overflow = max(0, fullTextWidth - viewportWidth)
        let sameKey = updateVM.pillScrollKey == st.pillScrollKey || updateVM.pillScrollKey.isEmpty
        let rawScroll = sameKey ? updateVM.pillScrollOffset : 0
        let effectiveScroll = overflow <= 0.5 ? 0 : min(max(rawScroll, 0), overflow)

        HStack(spacing: 0) {
            // Leading icon + scrollable label hit area
            HStack(spacing: 11) {
                leadingIcon(state: st, color: colors.fg, accent: palette.accentForeground)

                ZStack(alignment: .leading) {
                    Text(label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(colors.fg)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .offset(x: -effectiveScroll)
                }
                .frame(width: viewportWidth, height: UpdatePillLayout.innerHeight, alignment: .leading)
                .clipped()
                .overlay(alignment: .leading) {
                    if effectiveScroll > 0.5 {
                        let fadeW = min(UpdatePillLayout.fadeWidth, viewportWidth * 0.25)
                        let fadeAlpha = min(max(effectiveScroll / 8.0, 0), 1)
                        LinearGradient(
                            colors: [
                                palette.pillFadeBackground.opacity(fadeAlpha),
                                palette.pillFadeBackground.opacity(0)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: fadeW)
                        .allowsHitTesting(false)
                    }
                }
                .overlay(alignment: .trailing) {
                    let remRight = overflow - effectiveScroll
                    if remRight > 0.5 {
                        let fadeW = min(UpdatePillLayout.fadeWidth, viewportWidth * 0.25)
                        let fadeAlpha = min(max(remRight / 8.0, 0), 1)
                        LinearGradient(
                            colors: [
                                palette.pillFadeBackground.opacity(0),
                                palette.pillFadeBackground.opacity(fadeAlpha)
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                        .frame(width: fadeW)
                        .allowsHitTesting(false)
                    }
                }
            }
            .padding(.leading, 13)
            .padding(.trailing, hasCTA ? 14 : (hasClose ? 10 : 14))
            .frame(height: UpdatePillLayout.pillHeight)
            .contentShape(Rectangle())
            .onHover { hovering in
                updateVM.pillHovered = hovering
                if hovering {
                    updateVM.installPillScrollMonitor(maxScroll: overflow)
                } else {
                    updateVM.removePillScrollMonitor()
                }
            }
            .onDisappear {
                updateVM.removePillScrollMonitor()
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !updateVM.pillDragging {
                            updateVM.pillDragging = true
                            updateVM.pillDragStartOffset = updateVM.pillScrollOffset
                            updateVM.pillDragMoved = false
                        }
                        if abs(value.translation.width) > 3 && overflow > 0.5 {
                            updateVM.pillDragMoved = true
                            updateVM.pillScrollOffset = min(max(updateVM.pillDragStartOffset - value.translation.width, 0), overflow)
                            updateVM.pillPauseRemainingMs = 2400
                        }
                    }
                    .onEnded { _ in
                        let wasDrag = updateVM.pillDragMoved
                        updateVM.pillDragging = false
                        updateVM.pillDragMoved = false
                        if !wasDrag {
                            updateVM.togglePopover()
                        }
                    }
            )
            .help(label)

            // Action CTA pill button
            if let ctaLabel {
                Button {
                    if case .error = st {
                        updateVM.retry()
                    } else {
                        updateVM.startInstall()
                    }
                } label: {
                    Text(ctaLabel)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(colors.fg)
                        .padding(.horizontal, 12)
                        .frame(height: UpdatePillLayout.innerHeight)
                        .background(
                            Capsule()
                                .fill(colors.btnBg)
                                .overlay(
                                    Capsule()
                                        .fill(colors.fg.opacity(updateVM.pillCTAHovered ? 0.12 : 0))
                                )
                        )
                }
                .buttonStyle(.plain)
                .onHover { updateVM.pillCTAHovered = $0 }
            }

            if hasCTA && hasClose {
                Spacer().frame(width: 6)
            }

            // Close / Cancel circular button
            if hasClose {
                let isCancel: Bool = {
                    switch st {
                    case .checking, .downloading: return true
                    default: return false
                    }
                }()
                Button {
                    if isCancel {
                        updateVM.cancelActive()
                    } else {
                        updateVM.dismissNotice()
                    }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(palette.closeForeground)
                        .frame(width: UpdatePillLayout.innerHeight, height: UpdatePillLayout.innerHeight)
                        .background(
                            Circle()
                                .fill(palette.closeBackground)
                                .overlay(
                                    Circle()
                                        .fill((colorScheme == .dark ? Color.white : Color.black).opacity(updateVM.pillCloseHovered ? 0.10 : 0))
                                )
                        )
                }
                .buttonStyle(.plain)
                .onHover { updateVM.pillCloseHovered = $0 }
                .help(isCancel ? "Cancel Update" : "Dismiss Update Notice")
                .accessibilityLabel(isCancel ? "Cancel Update" : "Dismiss Update Notice")
            }
        }
        .padding(.trailing, hasClose ? 7 : 0)
        .frame(height: UpdatePillLayout.pillHeight)
        .background {
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(Capsule().fill(palette.pillBackground))
                .overlay(
                    Capsule()
                        .strokeBorder(
                            LinearGradient(
                                colors: [
                                    Color.white.opacity(colorScheme == .dark ? 0.24 : 0.65),
                                    palette.pillRim
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 1
                        )
                )
        }
        .shadow(
            color: Color.black.opacity(colorScheme == .dark ? 0.28 : 0.12),
            radius: 10,
            x: 0,
            y: 2
        )
        .onChange(of: st.pillScrollKey) { _, newKey in
            updateVM.syncPillScrollKey(newKey)
        }
        .onChange(of: overflow) { _, newOverflow in
            if updateVM.pillHovered {
                updateVM.installPillScrollMonitor(maxScroll: newOverflow)
            }
        }
        .background {
            if overflow > 0.5 && !updateVM.pillHovered && !updateVM.pillDragging && !updateVM.popoverOpen {
                MarqueeTickerView {
                    updateVM.stepPillMarquee(overflow: overflow)
                }
            }
        }
    }

    @ViewBuilder
    private func leadingIcon(state: UpdateUIState, color: Color, accent: Color) -> some View {
        switch state {
        case .checking, .preparing, .installing:
            ProgressView()
                .controlSize(.small)
                .scaleEffect(0.8)
                .frame(width: 17, height: 17)
        case .updateAvailable:
            Image(systemName: "arrow.down.circle.fill")
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 17, height: 17)
        case .downloading(_, let downloaded, let total, _):
            if total > 0 {
                let ratio = Double(downloaded) / Double(total)
                UpdateProgressRing(progress: ratio, color: accent)
                    .frame(width: 17, height: 17)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .scaleEffect(0.8)
                    .frame(width: 17, height: 17)
            }
        case .readyToInstall:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 16.5, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 17, height: 17)
        case .notFound:
            Image(systemName: "info.circle.fill")
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(color)
                .frame(width: 17, height: 17)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 14.5, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 17, height: 17)
        case .idle:
            EmptyView()
        }
    }
}

/// Zero-size ticker view that only subscribes to a 60Hz timer while marquee scrolling is actively needed.
private struct MarqueeTickerView: View {
    let onTick: () -> Void
    private let timer = Timer.publish(every: 1.0 / 60.0, on: .main, in: .common).autoconnect()

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .onReceive(timer) { _ in
                onTick()
            }
    }
}

// MARK: - Anchored 308pt Update Popover Overlay

private struct UpdatePopoverBackdrop: View {
    @Bindable var updateVM: AppUpdateViewModel
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let palette = UpdatePillPalette(isDark: colorScheme == .dark)

        ZStack(alignment: .bottomTrailing) {
            // Transparent click-outside backdrop
            Color.clear
                .contentShape(Rectangle())
                .onTapGesture {
                    updateVM.closePopover()
                }

            // 308pt popover anchored directly above the bottom-right floating pill
            popoverPanel(palette: palette)
                .frame(width: UpdatePillLayout.popoverWidth)
                .background(Color(nsColor: .windowBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.8), lineWidth: 1)
                )
                .shadow(color: Color.black.opacity(0.28), radius: 24, x: 0, y: 8)
                .padding(.trailing, UpdatePillLayout.edgeInset)
                .padding(.bottom, UpdatePillLayout.edgeInset + UpdatePillLayout.pillHeight + UpdatePillLayout.popoverGap)
                .transition(.scale(scale: 0.96, anchor: .bottomTrailing).combined(with: .opacity))
        }
        .onKeyPress(.escape) {
            updateVM.closePopover()
            return .handled
        }
    }

    @ViewBuilder
    private func popoverPanel(palette: UpdatePillPalette) -> some View {
        switch updateVM.uiState {
        case .checking:
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text("Checking for updates…")
                        .font(.headline)
                }
                HStack {
                    Spacer()
                    Button("Cancel") {
                        updateVM.cancelActive()
                    }
                    .controlSize(.small)
                }
            }
            .padding(16)

        case .updateAvailable(let update):
            let canSelf = updateVM.targetStatus.canSelfUpdate
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("Update Available")
                            .font(.headline)
                        Spacer()
                        if update.isPrerelease {
                            Text("Pre-release")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(palette.warnButtonBackground, in: Capsule())
                                .foregroundStyle(palette.warnForeground)
                        }
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        metaRow(label: "Version:", value: "\(update.version) (current \(updateVM.currentVersion))")
                        if update.asset.sizeBytes > 0 {
                            metaRow(label: "Size:", value: AppUpdateParser.formatByteSize(update.asset.sizeBytes))
                        }
                        if !update.publishedDate.isEmpty {
                            metaRow(label: "Released:", value: update.publishedDate)
                        }
                    }

                    if !canSelf && !updateVM.targetStatus.reason.isEmpty {
                        Text(updateVM.targetStatus.reason)
                            .font(.caption)
                            .foregroundStyle(palette.warnForeground)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    HStack(spacing: 6) {
                        Button("Skip") {
                            updateVM.skipCurrentVersion()
                        }
                        .controlSize(.small)

                        Button("Later") {
                            updateVM.dismissNotice()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)

                        Spacer()

                        Button(canSelf ? "Install and Relaunch" : "Download…") {
                            updateVM.startInstall()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(16)

                releaseNotesFooter(palette: palette)
            }

        case .readyToInstall(let update, _):
            let canSelf = updateVM.targetStatus.canSelfUpdate
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(spacing: 8) {
                        Text("Update Installed")
                            .font(.headline)
                        Spacer()
                        Text("Verified")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 2)
                            .background(palette.readyButtonBackground, in: Capsule())
                            .foregroundStyle(palette.readyForeground)
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        metaRow(label: "Version:", value: "\(update.version) (current \(updateVM.currentVersion))")
                        if update.asset.sizeBytes > 0 {
                            metaRow(label: "Size:", value: AppUpdateParser.formatByteSize(update.asset.sizeBytes))
                        }
                        if !update.publishedDate.isEmpty {
                            metaRow(label: "Released:", value: update.publishedDate)
                        }
                    }

                    HStack(spacing: 6) {
                        Button("Skip") {
                            updateVM.skipCurrentVersion()
                        }
                        .controlSize(.small)

                        Button("Later") {
                            updateVM.dismissNotice()
                        }
                        .buttonStyle(.borderless)
                        .controlSize(.small)

                        Spacer()

                        Button(canSelf ? "Relaunch Now" : "Download…") {
                            updateVM.startInstall()
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(16)

                releaseNotesFooter(palette: palette)
            }

        case .downloading(let update, let downloaded, let total, _):
            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Downloading BakerCalc \(update.version)")
                        .font(.headline)

                    if total > 0 {
                        let ratio = min(max(Double(downloaded) / Double(total), 0.0), 1.0)
                        let pct = Int((ratio * 100.0).rounded())
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: ratio)
                                .progressViewStyle(.linear)
                            Text("\(AppUpdateParser.formatByteSize(downloaded)) of \(AppUpdateParser.formatByteSize(total)) (\(pct)%)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    } else {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text("\(AppUpdateParser.formatByteSize(downloaded)) downloaded…")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                    }

                    HStack {
                        Spacer()
                        Button("Cancel") {
                            updateVM.cancelActive()
                        }
                        .controlSize(.small)
                    }
                }
                .padding(16)

                releaseNotesFooter(palette: palette)
            }

        case .preparing(let update, let detail):
            VStack(alignment: .leading, spacing: 10) {
                Text("Preparing BakerCalc \(update.version)")
                    .font(.headline)
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)

        case .installing(let update, let detail):
            VStack(alignment: .leading, spacing: 10) {
                Text("Installing BakerCalc \(update.version)")
                    .font(.headline)
                HStack(spacing: 10) {
                    ProgressView()
                        .controlSize(.small)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16)

        case .notFound:
            VStack(alignment: .leading, spacing: 12) {
                Text("No Updates Found")
                    .font(.headline)
                Text("You're already running the latest version (\(updateVM.currentVersion)).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("OK") {
                        updateVM.dismissNotice()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(16)

        case .error(let message, _, _):
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(palette.warnForeground)
                    Text("Update Failed")
                        .font(.headline)
                }
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Button("OK") {
                        updateVM.dismissNotice()
                    }
                    .controlSize(.small)

                    Spacer()

                    Button("Retry") {
                        updateVM.retry()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
            }
            .padding(16)

        case .idle:
            EmptyView()
        }
    }

    private func metaRow(label: String, value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .frame(width: 64, alignment: .trailing)
            Text(value)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
    }

    private func releaseNotesFooter(palette: UpdatePillPalette) -> some View {
        VStack(spacing: 0) {
            Divider()
            Button {
                updateVM.openReleaseNotes()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.text")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text("View Release Notes")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 16)
                .frame(height: 36)
                .background(updateVM.popoverFooterHovered ? palette.popoverFooterHoverBackground : palette.popoverFooterBackground)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { updateVM.popoverFooterHovered = $0 }
        }
    }
}
