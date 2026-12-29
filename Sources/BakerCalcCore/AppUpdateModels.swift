import Foundation

// MARK: - Copy Constants

public enum AppUpdateCopy {
    public static let checkFailed = "Could not check GitHub Releases for updates."
    public static let rateLimited = "GitHub API rate limit reached. Try checking again later."
    public static let digestMissing = "Release artifact is missing a SHA-256 digest and cannot be verified."
    public static let digestMismatch = "Downloaded update failed SHA-256 integrity verification."
    public static let authCancelled = "Administrator authentication was cancelled."
    public static let readOnlyVolume = "Move BakerCalc.app to your Applications folder to enable self-updating."
    public static let devBinary = "Self-updating is only available in packaged BakerCalc installations."
}

// MARK: - Update Channel & Automation

public enum UpdateChannel: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case stable = "stable"
    case preRelease = "prerelease"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .stable: return "Stable"
        case .preRelease: return "Pre-release"
        }
    }

    public var descriptionText: String {
        switch self {
        case .stable:
            return "Official stable releases published on GitHub."
        case .preRelease:
            return "Includes preview and release-candidate builds marked as pre-release on GitHub."
        }
    }

    public static func fromPreferenceString(_ raw: String) -> UpdateChannel {
        let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low == "prerelease" || low == "pre-release" || low == "preview" {
            return .preRelease
        }
        return .stable
    }
}

public enum UpdateAutomation: String, CaseIterable, Codable, Equatable, Identifiable, Sendable {
    case off = "off"
    case notify = "notify"
    case download = "download"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .off: return "Off"
        case .notify: return "Notify"
        case .download: return "Download"
        }
    }

    public var descriptionText: String {
        switch self {
        case .off:
            return "Only checks GitHub Releases when you click Check for Updates."
        case .notify:
            return "Checks GitHub Releases in the background and shows a floating pill when an update is available."
        case .download:
            return "Automatically downloads and SHA-256 verifies updates in the background so they are ready to install and relaunch."
        }
    }

    public static func fromPreferenceString(_ raw: String) -> UpdateAutomation {
        let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if low == "off" || low == "manual" {
            return .off
        }
        if low == "notify" {
            return .notify
        }
        return .download
    }
}

public enum UpdateArchitecture: String, Equatable, Sendable {
    case arm64
    case x86_64

    public static var current: UpdateArchitecture {
        #if arch(x86_64)
        return .x86_64
        #else
        return .arm64
        #endif
    }
}

// MARK: - SemVer

public struct SemVer: Equatable, Comparable, Hashable, Sendable {
    public let major: UInt64
    public let minor: UInt64
    public let patch: UInt64
    public let prerelease: String

    public init(major: UInt64, minor: UInt64, patch: UInt64, prerelease: String = "") {
        self.major = major
        self.minor = minor
        self.patch = patch
        self.prerelease = prerelease
    }

    public var display: String {
        if prerelease.isEmpty {
            return "\(major).\(minor).\(patch)"
        }
        return "\(major).\(minor).\(patch)-\(prerelease)"
    }

    public static func parse(_ raw: String) -> SemVer? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        if let plusIdx = s.firstIndex(of: "+") {
            s = String(s[..<plusIdx])
        }
        guard !s.isEmpty else { return nil }

        let corePart: String
        let prePart: String
        if let dashIdx = s.firstIndex(of: "-") {
            corePart = String(s[..<dashIdx])
            prePart = String(s[s.index(after: dashIdx)...])
            if prePart.isEmpty { return nil }
        } else {
            corePart = s
            prePart = ""
        }

        let parts = corePart.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        guard let major = parseStrictUInt64(parts[0]),
              let minor = parseStrictUInt64(parts[1]) else {
            return nil
        }
        let patch: UInt64
        if parts.count == 3 {
            guard let p = parseStrictUInt64(parts[2]) else { return nil }
            patch = p
        } else {
            patch = 0
        }

        return SemVer(major: major, minor: minor, patch: patch, prerelease: prePart)
    }

    public static func < (lhs: SemVer, rhs: SemVer) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        let aPre = lhs.prerelease
        let bPre = rhs.prerelease
        if aPre.isEmpty && bPre.isEmpty { return false }
        if aPre.isEmpty { return false } // release > prerelease
        if bPre.isEmpty { return true }  // prerelease < release

        let aIds = aPre.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let bIds = bPre.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let n = min(aIds.count, bIds.count)
        for i in 0..<n {
            let ai = aIds[i]
            let bi = bIds[i]
            if ai == bi { continue }
            let aNum = parseStrictUInt64(ai)
            let bNum = parseStrictUInt64(bi)
            switch (aNum, bNum) {
            case let (.some(an), .some(bn)):
                return an < bn
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            case (.none, .none):
                return ai.utf8.lexicographicallyPrecedes(bi.utf8)
            }
        }
        return aIds.count < bIds.count
    }

    public func isNewerThan(_ other: SemVer) -> Bool {
        self > other
    }

    private static func parseStrictUInt64(_ s: String) -> UInt64? {
        guard !s.isEmpty else { return nil }
        for b in s.utf8 {
            if b < UInt8(ascii: "0") || b > UInt8(ascii: "9") {
                return nil
            }
        }
        return UInt64(s)
    }
}

// MARK: - Release Models

public struct ReleaseAssetInfo: Equatable, Codable, Sendable {
    public let name: String
    public let downloadURL: String
    public let sizeBytes: UInt64
    public let sha256Hex: String?

    public init(name: String, downloadURL: String, sizeBytes: UInt64, sha256Hex: String?) {
        self.name = name
        self.downloadURL = downloadURL
        self.sizeBytes = sizeBytes
        self.sha256Hex = sha256Hex
    }
}

public struct AvailableUpdate: Equatable, Codable, Sendable {
    public let tagName: String
    public let version: String
    public let title: String
    public let htmlURL: String
    public let publishedDate: String
    public let isPrerelease: Bool
    public let asset: ReleaseAssetInfo
    public let checksumsURL: String?

    public init(
        tagName: String,
        version: String,
        title: String,
        htmlURL: String,
        publishedDate: String,
        isPrerelease: Bool,
        asset: ReleaseAssetInfo,
        checksumsURL: String?
    ) {
        self.tagName = tagName
        self.version = version
        self.title = title
        self.htmlURL = htmlURL
        self.publishedDate = publishedDate
        self.isPrerelease = isPrerelease
        self.asset = asset
        self.checksumsURL = checksumsURL
    }
}

public struct UpdateTargetStatus: Equatable, Sendable {
    public let canSelfUpdate: Bool
    public let targetPath: String
    public let bundleVersion: String
    public let reason: String

    public init(
        canSelfUpdate: Bool = false,
        targetPath: String = "",
        bundleVersion: String = "",
        reason: String = ""
    ) {
        self.canSelfUpdate = canSelfUpdate
        self.targetPath = targetPath
        self.bundleVersion = bundleVersion
        self.reason = reason
    }
}

// MARK: - Update UI State

public enum UpdateUIState: Equatable, Sendable {
    case idle
    case checking(manual: Bool)
    case updateAvailable(AvailableUpdate)
    case downloading(update: AvailableUpdate, downloadedBytes: UInt64, totalBytes: UInt64, autoInstall: Bool)
    case preparing(update: AvailableUpdate, detail: String)
    case readyToInstall(update: AvailableUpdate, cachedPath: String)
    case installing(update: AvailableUpdate, detail: String)
    case notFound(checkedAt: Date)
    case error(message: String, retryUpdate: AvailableUpdate?, retryCachedPath: String?)

    public var activeUpdate: AvailableUpdate? {
        switch self {
        case .updateAvailable(let update): return update
        case .downloading(let update, _, _, _): return update
        case .preparing(let update, _): return update
        case .readyToInstall(let update, _): return update
        case .installing(let update, _): return update
        case .error(_, let retryUpdate, _): return retryUpdate
        case .idle, .checking, .notFound: return nil
        }
    }

    public var canTriggerInstall: Bool {
        switch self {
        case .updateAvailable, .readyToInstall:
            return true
        default:
            return false
        }
    }

    public var downloadProgressRatio: Double? {
        guard case let .downloading(_, downloaded, total, _) = self, total > 0 else {
            return nil
        }
        return min(max(Double(downloaded) / Double(total), 0.0), 1.0)
    }

    public var pillText: String {
        switch self {
        case .idle:
            return ""
        case .checking:
            return "Checking for updates…"
        case .updateAvailable(let update):
            return "Update \(update.version) available."
        case .downloading(let update, let downloaded, let total, _):
            if total > 0 {
                let ratio = min(max(Double(downloaded) / Double(total), 0.0), 1.0)
                let pct = Int((ratio * 100.0).rounded())
                return "Downloading \(update.version) (\(pct)%)…"
            }
            return "Downloading \(update.version)…"
        case .preparing(_, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Preparing update…" : trimmed
        case .readyToInstall:
            return "Update installed."
        case .installing(_, let detail):
            let trimmed = detail.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Installing update…" : trimmed
        case .notFound:
            return "No updates available."
        case .error(let message, _, _):
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? "Update failed." : "Update failed: \(trimmed)"
        }
    }

    /// Stable scroll-identity key so downloading percentage ticks do not reset horizontal scroll position.
    public var pillScrollKey: String {
        switch self {
        case .idle: return ""
        case .checking: return "checking"
        case .updateAvailable(let update): return "avail:\(update.version)"
        case .downloading(let update, _, _, _): return "dl:\(update.version)"
        case .preparing(let update, let detail): return "prep:\(update.version):\(detail)"
        case .readyToInstall(let update, _): return "ready:\(update.version)"
        case .installing(let update, let detail): return "inst:\(update.version):\(detail)"
        case .notFound: return "not_found"
        case .error(let message, _, _): return "err:\(message)"
        }
    }

    public var pillReservedText: String {
        switch self {
        case .downloading(let update, _, _, _):
            return "Downloading \(update.version) (100%)…"
        default:
            return pillText
        }
    }

    public func pillCTALabel(canSelfUpdate: Bool) -> String? {
        switch self {
        case .readyToInstall:
            return canSelfUpdate ? "Relaunch Now" : "Download…"
        case .updateAvailable:
            return canSelfUpdate ? "Update Now" : "Download…"
        case .error:
            return "Retry"
        default:
            return nil
        }
    }

    public var pillHasClose: Bool {
        switch self {
        case .idle, .preparing, .installing:
            return false
        default:
            return true
        }
    }

    public var menuItemTitle: String {
        switch self {
        case .updateAvailable(let update):
            return "Install Update (\(update.version))…"
        case .readyToInstall(let update, _):
            return "Restart to Update (\(update.version))…"
        case .checking:
            return "Checking for Updates…"
        case .downloading:
            return "Downloading Update…"
        case .preparing:
            return "Preparing Update…"
        case .installing:
            return "Installing Update…"
        default:
            return "Check for Updates…"
        }
    }
}

// MARK: - Preferences Store

public struct UpdatePreferences: Equatable, Codable, Sendable {
    public var automation: UpdateAutomation
    public var channel: UpdateChannel
    public var skippedVersion: String
    public var lastCheckUnixSeconds: Int64

    public init(
        automation: UpdateAutomation = .download,
        channel: UpdateChannel = .stable,
        skippedVersion: String = "",
        lastCheckUnixSeconds: Int64 = 0
    ) {
        self.automation = automation
        self.channel = channel
        self.skippedVersion = skippedVersion
        self.lastCheckUnixSeconds = lastCheckUnixSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case automation = "updateAutomation"
        case channel = "updateChannel"
        case skippedVersion = "skippedUpdateVersion"
        case lastCheckUnixSeconds = "lastUpdateCheckUnixSecs"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        if let rawAuto = try container.decodeIfPresent(String.self, forKey: .automation) {
            self.automation = UpdateAutomation.fromPreferenceString(rawAuto)
        } else {
            self.automation = .download
        }
        if let rawChan = try container.decodeIfPresent(String.self, forKey: .channel) {
            self.channel = UpdateChannel.fromPreferenceString(rawChan)
        } else {
            self.channel = .stable
        }
        self.skippedVersion = (try container.decodeIfPresent(String.self, forKey: .skippedVersion) ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        self.lastCheckUnixSeconds = try container.decodeIfPresent(Int64.self, forKey: .lastCheckUnixSeconds) ?? 0
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(automation.rawValue, forKey: .automation)
        try container.encode(channel.rawValue, forKey: .channel)
        try container.encode(skippedVersion, forKey: .skippedVersion)
        try container.encode(lastCheckUnixSeconds, forKey: .lastCheckUnixSeconds)
    }
}

public struct UpdatePreferencesStore: Sendable {
    public let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public static var defaultFileURL: URL {
        if let customDir = ProcessInfo.processInfo.environment["BAKERCALC_DATA_DIR"]?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !customDir.isEmpty {
            return URL(fileURLWithPath: customDir, isDirectory: true)
                .appendingPathComponent("update-preferences.json", isDirectory: false)
        }
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("update-preferences.json", isDirectory: false)
    }

    public static let `default` = UpdatePreferencesStore(fileURL: defaultFileURL)

    public func load() -> UpdatePreferences {
        guard FileManager.default.fileExists(atPath: fileURL.path),
              let data = try? Data(contentsOf: fileURL),
              !data.isEmpty,
              let decoded = try? JSONDecoder().decode(UpdatePreferences.self, from: data) else {
            return UpdatePreferences()
        }
        return decoded
    }

    public func save(_ preferences: UpdatePreferences) {
        let dir = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(preferences) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

// MARK: - Digest, Release Selection & Formatting Utilities

public enum AppUpdateParser {
    public static func parseGitHubDigestSHA256(_ raw: String) -> String? {
        let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hex: String
        if low.hasPrefix("sha256:") {
            hex = String(low.dropFirst(7))
        } else {
            hex = low
        }
        guard hex.utf8.count == 64 else { return nil }
        for b in hex.utf8 {
            let isDigit = b >= UInt8(ascii: "0") && b <= UInt8(ascii: "9")
            let isLowerHex = b >= UInt8(ascii: "a") && b <= UInt8(ascii: "f")
            if !isDigit && !isLowerHex { return nil }
        }
        return hex
    }

    public static func parseSHA256Sums(_ text: String, forAsset assetName: String) -> String? {
        let target = assetName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !target.isEmpty else { return nil }
        for line in text.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard trimmed.count >= 66 else { continue }
            let hashIdx = trimmed.index(trimmed.startIndex, offsetBy: 64)
            let hashStr = String(trimmed[..<hashIdx])
            guard let validHex = parseGitHubDigestSHA256(hashStr) else { continue }
            var rest = String(trimmed[hashIdx...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if rest.hasPrefix("*") {
                rest.removeFirst()
            }
            if rest.hasPrefix("./") {
                rest.removeFirst(2)
            }
            if rest == target {
                return validHex
            }
        }
        return nil
    }

    /// Returns a positive priority if `name` is a compatible macOS `.dmg` asset for `architecture`, or `nil` if not.
    /// Supports both BakerCalc's existing `BakerCalc-v0.7.0-macOS-arm64.dmg` naming and LoyaltyBase-style `BakerCalc-0.8.0.dmg`.
    public static func macOSAssetMatchPriority(
        name: String,
        architecture: UpdateArchitecture = .current
    ) -> Int? {
        let lower = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard lower.hasPrefix("bakercalc-"), lower.hasSuffix(".dmg") else {
            return nil
        }

        let hasArm64 = lower.contains("arm64") || lower.contains("aarch64") || lower.contains("apple-silicon")
        let hasX86 = lower.contains("x86_64") || lower.contains("amd64") || lower.contains("intel")
        let hasUniversal = lower.contains("universal")

        switch architecture {
        case .arm64:
            if hasX86 && !hasArm64 && !hasUniversal { return nil }
            if hasArm64 { return 3 }
            if hasUniversal { return 2 }
            return 1
        case .x86_64:
            if hasArm64 && !hasX86 && !hasUniversal { return nil }
            if hasX86 { return 3 }
            if hasUniversal { return 2 }
            return 1
        }
    }

    public static func formatByteSize(_ bytes: UInt64) -> String {
        if bytes < 1_000 {
            return "\(bytes) B"
        }
        if bytes < 1_000_000 {
            let tenths = (bytes * 10 + 500) / 1_000
            return "\(tenths / 10).\(tenths % 10) KB"
        }
        if bytes < 1_000_000_000 {
            let tenths = (bytes * 10 + 500_000) / 1_000_000
            return "\(tenths / 10).\(tenths % 10) MB"
        }
        let tenths = (bytes * 10 + 500_000_000) / 1_000_000_000
        return "\(tenths / 10).\(tenths % 10) GB"
    }

    public static func formatISO8601ShortDate(_ iso: String) -> String {
        let trimmed = iso.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 10 else { return trimmed }
        let chars = Array(trimmed)
        guard chars[4] == "-", chars[7] == "-" else { return trimmed }
        let yearStr = String(chars[0..<4])
        let monthStr = String(chars[5..<7])
        let dayStr = String(chars[8..<10])
        guard yearStr.allSatisfy(\.isASCII), yearStr.allSatisfy(\.isNumber),
              let month = Int(monthStr), let day = Int(dayStr),
              day >= 1, day <= 31 else {
            return trimmed
        }
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        guard month >= 1, month <= 12 else { return trimmed }
        return "\(months[month - 1]) \(day), \(yearStr)"
    }

    public static func formatRelativeCheckTime(lastCheckUnixSeconds: Int64, nowUnixSeconds: Int64) -> String {
        if lastCheckUnixSeconds <= 0 {
            return "Never checked"
        }
        let delta = nowUnixSeconds - lastCheckUnixSeconds
        if delta < 60 {
            return "Just now"
        }
        if delta < 3_600 {
            return "\(delta / 60)m ago"
        }
        if delta < 86_400 {
            return "\(delta / 3_600)h ago"
        }
        return "\(delta / 86_400)d ago"
    }

    private struct GitHubReleaseDTO: Decodable {
        struct AssetDTO: Decodable {
            let name: String?
            let browser_download_url: String?
            let size: UInt64?
            let digest: String?
        }

        let tag_name: String?
        let name: String?
        let draft: Bool?
        let prerelease: Bool?
        let html_url: String?
        let published_at: String?
        let assets: [AssetDTO]?
    }

    private static func parseReleaseObject(
        _ rel: GitHubReleaseDTO,
        channel: UpdateChannel,
        architecture: UpdateArchitecture
    ) -> (SemVer, AvailableUpdate)? {
        if rel.draft == true { return nil }
        let isPreFlag = rel.prerelease == true
        if isPreFlag && channel == .stable { return nil }

        guard let tagName = rel.tag_name, let ver = SemVer.parse(tagName) else {
            return nil
        }

        // Respect semver prerelease tags even if GitHub prerelease flag wasn't ticked
        if !ver.prerelease.isEmpty && channel == .stable {
            return nil
        }

        let rawTitle = rel.name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = rawTitle.isEmpty ? "\(AppVersion.appName) \(tagName)" : rawTitle

        let htmlURL: String
        if let rawHTML = rel.html_url,
           rawHTML.hasPrefix("https://") || rawHTML.hasPrefix("http://") {
            htmlURL = rawHTML
        } else {
            htmlURL = "\(AppVersion.githubReleasesBaseURL)/tag/\(tagName)"
        }

        let publishedDate = rel.published_at.map(formatISO8601ShortDate) ?? ""

        guard let assets = rel.assets else { return nil }

        var matchedAsset: (priority: Int, info: ReleaseAssetInfo)?
        var checksumsURL: String?

        for a in assets {
            guard let name = a.name,
                  let dlURL = a.browser_download_url,
                  dlURL.hasPrefix("https://") || dlURL.hasPrefix("http://") else {
                continue
            }

            let lower = name.lowercased()
            if lower == "sha256sums.txt" || lower == "sha256sums" {
                checksumsURL = dlURL
                continue
            }

            if let prio = macOSAssetMatchPriority(name: name, architecture: architecture) {
                let info = ReleaseAssetInfo(
                    name: name,
                    downloadURL: dlURL,
                    sizeBytes: a.size ?? 0,
                    sha256Hex: a.digest.flatMap(parseGitHubDigestSHA256)
                )
                if let existing = matchedAsset {
                    if prio > existing.priority {
                        matchedAsset = (prio, info)
                    }
                } else {
                    matchedAsset = (prio, info)
                }
            }
        }

        guard let asset = matchedAsset?.info else { return nil }

        let update = AvailableUpdate(
            tagName: tagName,
            version: ver.display,
            title: title,
            htmlURL: htmlURL,
            publishedDate: publishedDate,
            isPrerelease: isPreFlag || !ver.prerelease.isEmpty,
            asset: asset,
            checksumsURL: checksumsURL
        )
        return (ver, update)
    }

    public static func selectBestGitHubRelease(
        jsonData: Data,
        currentVersion: String,
        channel: UpdateChannel,
        architecture: UpdateArchitecture = .current
    ) -> AvailableUpdate? {
        guard let currentSemVer = SemVer.parse(currentVersion) else { return nil }
        guard let rawText = String(data: jsonData, encoding: .utf8) else { return nil }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let trimmedData = trimmed.data(using: .utf8) else { return nil }

        let decoder = JSONDecoder()
        if trimmed.hasPrefix("[") {
            guard let releases = try? decoder.decode([GitHubReleaseDTO].self, from: trimmedData) else {
                return nil
            }
            var bestVer: SemVer?
            var bestUpdate: AvailableUpdate?
            for rel in releases {
                guard let (ver, upd) = parseReleaseObject(rel, channel: channel, architecture: architecture) else {
                    continue
                }
                guard ver.isNewerThan(currentSemVer) else { continue }
                if let prev = bestVer {
                    if ver.isNewerThan(prev) {
                        bestVer = ver
                        bestUpdate = upd
                    }
                } else {
                    bestVer = ver
                    bestUpdate = upd
                }
            }
            return bestUpdate
        } else if trimmed.hasPrefix("{") {
            guard let rel = try? decoder.decode(GitHubReleaseDTO.self, from: trimmedData),
                  let (ver, upd) = parseReleaseObject(rel, channel: channel, architecture: architecture),
                  ver.isNewerThan(currentSemVer) else {
                return nil
            }
            return upd
        }

        return nil
    }
}
