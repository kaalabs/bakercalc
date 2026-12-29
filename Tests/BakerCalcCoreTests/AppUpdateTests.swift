import CryptoKit
import Darwin
import Foundation
import Testing
@testable import BakerCalcCore

@Suite("Auto App Update Core, Download & macOS Staging Tests")
struct AppUpdateTests {

    // MARK: - SemVer

    @Test("SemVer parsing and strict precedence with stable, prerelease, and build metadata")
    func semVerParsingAndOrdering() throws {
        let v070 = try #require(SemVer.parse("v0.7.0"))
        let v070Plain = try #require(SemVer.parse("0.7.0"))
        let v071 = try #require(SemVer.parse("v0.7.1"))
        let v080Beta = try #require(SemVer.parse("v0.8.0-beta.1"))
        let v080RC1 = try #require(SemVer.parse("v0.8.0-rc.1"))
        let v080RC2 = try #require(SemVer.parse("v0.8.0-rc.2"))
        let v080RC10 = try #require(SemVer.parse("v0.8.0-rc.10"))
        let v080 = try #require(SemVer.parse("v0.8.0+build.9"))
        let v20 = try #require(SemVer.parse("2.0"))

        #expect(v070 == v070Plain)
        #expect(v071.isNewerThan(v070))
        #expect(!v070.isNewerThan(v071))
        #expect(v080Beta.isNewerThan(v071))
        #expect(v080RC1.isNewerThan(v080Beta))
        #expect(v080RC2.isNewerThan(v080RC1))
        #expect(v080RC10.isNewerThan(v080RC2))
        #expect(v080.isNewerThan(v080RC10))
        #expect(!v080RC10.isNewerThan(v080))
        #expect(v20 == SemVer(major: 2, minor: 0, patch: 0))

        #expect(v080.display == "0.8.0")
        #expect(v080RC1.display == "0.8.0-rc.1")
        #expect(SemVer.parse("") == nil)
        #expect(SemVer.parse("not-a-version") == nil)
        #expect(SemVer.parse("v0.8.0-") == nil)
        #expect(SemVer.parse(AppVersion.current) != nil)
        #expect(AppVersion.build >= 1)
    }

    // MARK: - GitHub Releases Selection

    @Test("GitHub releases selection filters channel, architecture assets, drafts, and digests")
    func githubReleaseSelection() throws {
        let sampleJSON = """
        [
          {
            "tag_name": "v0.9.0-rc.1",
            "name": "BakerCalc v0.9.0-rc.1",
            "draft": false,
            "prerelease": true,
            "html_url": "https://github.com/kaalabs/bakercalc/releases/tag/v0.9.0-rc.1",
            "published_at": "2026-12-29T10:00:00Z",
            "assets": [
              {
                "name": "BakerCalc-v0.9.0-rc.1-macOS-arm64.dmg",
                "size": 5200000,
                "digest": "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                "browser_download_url": "https://github.com/kaalabs/bakercalc/releases/download/v0.9.0-rc.1/BakerCalc-v0.9.0-rc.1-macOS-arm64.dmg"
              }
            ]
          },
          {
            "tag_name": "v0.8.0",
            "name": "BakerCalc v0.8.0 (2)",
            "draft": false,
            "prerelease": false,
            "html_url": "https://github.com/kaalabs/bakercalc/releases/tag/v0.8.0",
            "published_at": "2026-12-27T09:56:55Z",
            "assets": [
              {
                "name": "BakerCalc-v0.8.0-macOS-x86_64.dmg",
                "size": 4910000,
                "digest": "sha256:1111111111111111111111111111111111111111111111111111111111111111",
                "browser_download_url": "https://github.com/kaalabs/bakercalc/releases/download/v0.8.0/BakerCalc-v0.8.0-macOS-x86_64.dmg"
              },
              {
                "name": "BakerCalc-v0.8.0-macOS-arm64.dmg",
                "size": 4794887,
                "digest": "sha256:57f3ac65c1ceb02ba38569bbe5444a929cd70b2f61e1938db671ddb6c73117a7",
                "browser_download_url": "https://github.com/kaalabs/bakercalc/releases/download/v0.8.0/BakerCalc-v0.8.0-macOS-arm64.dmg"
              },
              {
                "name": "SHA256SUMS.txt",
                "size": 256,
                "browser_download_url": "https://github.com/kaalabs/bakercalc/releases/download/v0.8.0/SHA256SUMS.txt"
              }
            ]
          },
          {
            "tag_name": "v1.0.0",
            "name": "Draft Release",
            "draft": true,
            "prerelease": false,
            "assets": [
              {
                "name": "BakerCalc-v1.0.0-macOS-arm64.dmg",
                "size": 5000000,
                "digest": "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
                "browser_download_url": "https://github.com/kaalabs/bakercalc/releases/download/v1.0.0/BakerCalc-v1.0.0-macOS-arm64.dmg"
              }
            ]
          }
        ]
        """.data(using: .utf8)!

        // Stable channel on arm64 selects v0.8.0 arm64 DMG, skips draft v1.0.0 & prerelease v0.9.0-rc.1
        let armStable = try #require(
            AppUpdateParser.selectBestGitHubRelease(
                jsonData: sampleJSON,
                currentVersion: "0.7.0",
                channel: .stable,
                architecture: .arm64
            )
        )
        #expect(armStable.version == "0.8.0")
        #expect(armStable.asset.name == "BakerCalc-v0.8.0-macOS-arm64.dmg")
        #expect(armStable.asset.sizeBytes == 4_794_887)
        #expect(armStable.asset.sha256Hex == "57f3ac65c1ceb02ba38569bbe5444a929cd70b2f61e1938db671ddb6c73117a7")
        #expect(armStable.checksumsURL == "https://github.com/kaalabs/bakercalc/releases/download/v0.8.0/SHA256SUMS.txt")
        #expect(armStable.publishedDate == "Dec 27, 2026")
        #expect(!armStable.isPrerelease)

        // Stable channel on x86_64 selects x86_64 DMG
        let x86Stable = try #require(
            AppUpdateParser.selectBestGitHubRelease(
                jsonData: sampleJSON,
                currentVersion: "0.7.0",
                channel: .stable,
                architecture: .x86_64
            )
        )
        #expect(x86Stable.asset.name == "BakerCalc-v0.8.0-macOS-x86_64.dmg")

        // PreRelease channel on arm64 selects v0.9.0-rc.1
        let armPre = try #require(
            AppUpdateParser.selectBestGitHubRelease(
                jsonData: sampleJSON,
                currentVersion: "0.8.0",
                channel: .preRelease,
                architecture: .arm64
            )
        )
        #expect(armPre.version == "0.9.0-rc.1")
        #expect(armPre.isPrerelease)

        // PreRelease channel on x86_64 falls back to v0.8.0 because v0.9.0-rc.1 only has arm64
        let x86Pre = try #require(
            AppUpdateParser.selectBestGitHubRelease(
                jsonData: sampleJSON,
                currentVersion: "0.7.0",
                channel: .preRelease,
                architecture: .x86_64
            )
        )
        #expect(x86Pre.version == "0.8.0")

        // Already on 0.8.0 on stable -> nil
        let none = AppUpdateParser.selectBestGitHubRelease(
            jsonData: sampleJSON,
            currentVersion: "0.8.0",
            channel: .stable,
            architecture: .arm64
        )
        #expect(none == nil)

        // Single JSON release object with semver prerelease tag (even if prerelease flag is false)
        let singleTaggedPre = """
        {
          "tag_name": "v0.8.1-beta.2",
          "name": "BakerCalc v0.8.1-beta.2",
          "draft": false,
          "prerelease": false,
          "html_url": "https://github.com/kaalabs/bakercalc/releases/tag/v0.8.1-beta.2",
          "published_at": "2026-12-29T12:00:00Z",
          "assets": [
            {
              "name": "BakerCalc-0.8.1-beta.2.dmg",
              "size": 4800000,
              "digest": "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
              "browser_download_url": "https://github.com/kaalabs/bakercalc/releases/download/v0.8.1-beta.2/BakerCalc-0.8.1-beta.2.dmg"
            }
          ]
        }
        """.data(using: .utf8)!

        #expect(
            AppUpdateParser.selectBestGitHubRelease(
                jsonData: singleTaggedPre,
                currentVersion: "0.8.0",
                channel: .stable,
                architecture: .arm64
            ) == nil
        )
        let singlePreMatch = try #require(
            AppUpdateParser.selectBestGitHubRelease(
                jsonData: singleTaggedPre,
                currentVersion: "0.8.0",
                channel: .preRelease,
                architecture: .arm64
            )
        )
        #expect(singlePreMatch.version == "0.8.1-beta.2")
        #expect(singlePreMatch.isPrerelease)
        #expect(singlePreMatch.asset.name == "BakerCalc-0.8.1-beta.2.dmg")
    }

    @Test("SHA256SUMS parser, asset priority, byte size, date, and relative time formatters")
    func parsersAndFormatters() {
        let sums = """
        57f3ac65c1ceb02ba38569bbe5444a929cd70b2f61e1938db671ddb6c73117a7  BakerCalc-v0.7.0-macOS-arm64.dmg
        404671d3bb0673854104c43206c580dda4b150ffa17dcd64eec3af2f880815eb *./BakerCalc-0.8.0.dmg
        """
        #expect(
            AppUpdateParser.parseSHA256Sums(sums, forAsset: "BakerCalc-v0.7.0-macOS-arm64.dmg")
                == "57f3ac65c1ceb02ba38569bbe5444a929cd70b2f61e1938db671ddb6c73117a7"
        )
        #expect(
            AppUpdateParser.parseSHA256Sums(sums, forAsset: "BakerCalc-0.8.0.dmg")
                == "404671d3bb0673854104c43206c580dda4b150ffa17dcd64eec3af2f880815eb"
        )
        #expect(AppUpdateParser.parseSHA256Sums(sums, forAsset: "other.dmg") == nil)

        #expect(AppUpdateParser.macOSAssetMatchPriority(name: "BakerCalc-0.8.0.dmg", architecture: .arm64) == 1)
        #expect(AppUpdateParser.macOSAssetMatchPriority(name: "BakerCalc-0.8.0-universal.dmg", architecture: .arm64) == 2)
        #expect(AppUpdateParser.macOSAssetMatchPriority(name: "BakerCalc-v0.8.0-macOS-arm64.dmg", architecture: .arm64) == 3)
        #expect(AppUpdateParser.macOSAssetMatchPriority(name: "BakerCalc-v0.8.0-macOS-x86_64.dmg", architecture: .arm64) == nil)
        #expect(AppUpdateParser.macOSAssetMatchPriority(name: "OtherApp-0.8.0.dmg", architecture: .arm64) == nil)

        #expect(AppUpdateParser.formatByteSize(512) == "512 B")
        #expect(AppUpdateParser.formatByteSize(4_794_887) == "4.8 MB")
        #expect(AppUpdateParser.formatByteSize(14_066_177) == "14.1 MB")
        #expect(AppUpdateParser.formatISO8601ShortDate("2026-12-27T09:56:55Z") == "Dec 27, 2026")
        #expect(AppUpdateParser.formatISO8601ShortDate("2026-01-05T00:00:00Z") == "Jan 5, 2026")
        #expect(AppUpdateParser.formatRelativeCheckTime(lastCheckUnixSeconds: 0, nowUnixSeconds: 1000) == "Never checked")
        #expect(AppUpdateParser.formatRelativeCheckTime(lastCheckUnixSeconds: 980, nowUnixSeconds: 1000) == "Just now")
        #expect(AppUpdateParser.formatRelativeCheckTime(lastCheckUnixSeconds: 700, nowUnixSeconds: 1000) == "5m ago")
        #expect(AppUpdateParser.formatRelativeCheckTime(lastCheckUnixSeconds: 1000, nowUnixSeconds: 8200) == "2h ago")
        #expect(AppUpdateParser.formatRelativeCheckTime(lastCheckUnixSeconds: 1000, nowUnixSeconds: 200_000) == "2d ago")
    }

    // MARK: - Preferences Store & UI State Helpers

    @Test("UpdatePreferences roundtrip, defaults, and legacy JSON fallback")
    func updatePreferencesRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-upd-prefs-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = UpdatePreferencesStore(fileURL: dir.appendingPathComponent("update-preferences.json"))

        // Missing file defaults to Download + Stable
        let initial = store.load()
        #expect(initial.automation == .download)
        #expect(initial.channel == .stable)
        #expect(initial.skippedVersion.isEmpty)
        #expect(initial.lastCheckUnixSeconds == 0)

        let custom = UpdatePreferences(
            automation: .notify,
            channel: .preRelease,
            skippedVersion: "0.9.0-rc.1",
            lastCheckUnixSeconds: 1_798_360_000
        )
        store.save(custom)
        #expect(store.load() == custom)

        // Legacy empty JSON object falls back cleanly
        try "{}".write(to: store.fileURL, atomically: true, encoding: .utf8)
        let legacy = store.load()
        #expect(legacy.automation == .download)
        #expect(legacy.channel == .stable)

        #expect(UpdateAutomation.fromPreferenceString("off") == .off)
        #expect(UpdateAutomation.fromPreferenceString("manual") == .off)
        #expect(UpdateAutomation.fromPreferenceString("NOTIFY") == .notify)
        #expect(UpdateAutomation.fromPreferenceString("unknown") == .download)
        #expect(UpdateChannel.fromPreferenceString("pre-release") == .preRelease)
        #expect(UpdateChannel.fromPreferenceString("stable") == .stable)
    }

    @Test("UpdateUIState pill text, zero-jitter reserved text, scroll keys, and CTA labels")
    func uiStatePresentationHelpers() {
        let fakeAsset = ReleaseAssetInfo(
            name: "BakerCalc-v0.8.0-macOS-arm64.dmg",
            downloadURL: "https://github.com/kaalabs/bakercalc/releases/download/v0.8.0/BakerCalc-v0.8.0-macOS-arm64.dmg",
            sizeBytes: 5_000_000,
            sha256Hex: String(repeating: "a", count: 64)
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

        let dl1 = UpdateUIState.downloading(update: fakeUpdate, downloadedBytes: 250_000, totalBytes: 5_000_000, autoInstall: false)
        let dl2 = UpdateUIState.downloading(update: fakeUpdate, downloadedBytes: 5_000_000, totalBytes: 5_000_000, autoInstall: false)
        #expect(dl1.pillText == "Downloading 0.8.0 (5%)…")
        #expect(dl2.pillText == "Downloading 0.8.0 (100%)…")
        #expect(dl1.pillScrollKey == dl2.pillScrollKey)
        #expect(dl1.pillReservedText == "Downloading 0.8.0 (100%)…")
        #expect(dl1.pillReservedText == dl2.pillReservedText)

        let avail = UpdateUIState.updateAvailable(fakeUpdate)
        #expect(avail.canTriggerInstall)
        #expect(avail.pillCTALabel(canSelfUpdate: true) == "Update Now")
        #expect(avail.pillCTALabel(canSelfUpdate: false) == "Download…")
        #expect(avail.pillHasClose)

        let ready = UpdateUIState.readyToInstall(update: fakeUpdate, cachedPath: "/tmp/test.dmg")
        #expect(ready.canTriggerInstall)
        #expect(ready.pillText == "Update installed.")
        #expect(ready.pillCTALabel(canSelfUpdate: true) == "Relaunch Now")
        #expect(ready.pillCTALabel(canSelfUpdate: false) == "Download…")
        #expect(ready.menuItemTitle == "Restart to Update (0.8.0)…")

        let prep = UpdateUIState.preparing(update: fakeUpdate, detail: "Verifying…")
        #expect(!prep.pillHasClose)
        let inst = UpdateUIState.installing(update: fakeUpdate, detail: "Installing…")
        #expect(!inst.pillHasClose)
    }

    // MARK: - Local HTTP Integration Test (Redirects, SHA-256 Verification, Cache Reuse & Bad Digest Rejection)

    @Test("Updater fetches releases, follows 302 redirect, verifies SHA-256, reuses cache, supports SHA256SUMS fallback, and rejects bad digest")
    func endToEndDownloadAndVerification() async throws {
        let payload = Data((0..<131_072).map { UInt8($0 % 251) })
        let payloadSHA = SHA256.hash(data: payload).map { String(format: "%02x", $0) }.joined()

        let server = try LocalMockUpdateHTTPServer(payload: payload, payloadSHA: payloadSHA)
        defer { server.stop() }

        let cacheDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-upd-cache-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: cacheDir) }

        // Seed an old cached DMG to ensure pruning works after successful download
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let staleDMG = cacheDir.appendingPathComponent("BakerCalc-v0.6.0-macOS-arm64.dmg")
        try Data("old".utf8).write(to: staleDMG)

        let service = AppUpdateService(
            apiURL: "http://127.0.0.1:\(server.port)/releases",
            cacheDirectory: cacheDir
        )

        // 1. Fetch releases from mock GitHub API
        let fetched = try await service.fetchGitHubReleaseUpdate(
            currentVersion: "0.7.0",
            channel: .stable,
            architecture: .arm64
        )
        let update = try #require(fetched)
        #expect(update.version == "0.8.0")
        #expect(update.asset.sha256Hex == payloadSHA)

        // 2. Download via 302 redirect + stream SHA-256 verify
        let progressSeen = ProgressRecorder()
        let outcome1 = await service.streamDownloadVerified(update: update) { downloaded, total in
            progressSeen.record(downloaded: downloaded, total: total)
        }
        guard case .ready(let cachedPath) = outcome1 else {
            Issue.record("Expected ready outcome, got \(outcome1)")
            return
        }
        #expect(FileManager.default.fileExists(atPath: cachedPath))
        #expect(!FileManager.default.fileExists(atPath: staleDMG.path))
        #expect(progressSeen.lastDownloaded == UInt64(payload.count))
        #expect(server.downloadHitCount == 1)

        // 3. Re-running download reuses verified cache without re-fetching from server
        let outcome2 = await service.streamDownloadVerified(update: update) { _, _ in }
        #expect(outcome2 == .ready(path: cachedPath))
        #expect(server.downloadHitCount == 1)

        // 4. SHA256SUMS.txt fallback when asset.sha256Hex is nil
        try FileManager.default.removeItem(atPath: cachedPath)
        let sumsUpdate = AvailableUpdate(
            tagName: update.tagName,
            version: update.version,
            title: update.title,
            htmlURL: update.htmlURL,
            publishedDate: update.publishedDate,
            isPrerelease: false,
            asset: ReleaseAssetInfo(
                name: update.asset.name,
                downloadURL: update.asset.downloadURL,
                sizeBytes: update.asset.sizeBytes,
                sha256Hex: nil
            ),
            checksumsURL: "http://127.0.0.1:\(server.port)/SHA256SUMS.txt"
        )
        let outcomeSums = await service.streamDownloadVerified(update: sumsUpdate) { _, _ in }
        #expect(outcomeSums == .ready(path: cachedPath))
        #expect(server.downloadHitCount == 2)

        // 5. Missing digest (neither asset.sha256Hex nor checksumsURL) is refused
        try FileManager.default.removeItem(atPath: cachedPath)
        let noDigestUpdate = AvailableUpdate(
            tagName: update.tagName,
            version: update.version,
            title: update.title,
            htmlURL: update.htmlURL,
            publishedDate: update.publishedDate,
            isPrerelease: false,
            asset: ReleaseAssetInfo(
                name: update.asset.name,
                downloadURL: update.asset.downloadURL,
                sizeBytes: update.asset.sizeBytes,
                sha256Hex: nil
            ),
            checksumsURL: nil
        )
        let outcomeMissing = await service.streamDownloadVerified(update: noDigestUpdate) { _, _ in }
        #expect(outcomeMissing == .failed(error: AppUpdateCopy.digestMissing))

        // 6. Wrong SHA-256 digest is rejected and .part file is cleaned up
        let badDigestUpdate = AvailableUpdate(
            tagName: update.tagName,
            version: update.version,
            title: update.title,
            htmlURL: update.htmlURL,
            publishedDate: update.publishedDate,
            isPrerelease: false,
            asset: ReleaseAssetInfo(
                name: update.asset.name,
                downloadURL: update.asset.downloadURL,
                sizeBytes: update.asset.sizeBytes,
                sha256Hex: String(repeating: "0", count: 64)
            ),
            checksumsURL: nil
        )
        let outcomeBad = await service.streamDownloadVerified(update: badDigestUpdate) { _, _ in }
        #expect(outcomeBad == .failed(error: AppUpdateCopy.digestMismatch))
        #expect(!FileManager.default.fileExists(atPath: cachedPath))
        #expect(!FileManager.default.fileExists(atPath: "\(cachedPath).part"))

        // 7. Insecure non-loopback HTTP URL is refused
        let insecureService = AppUpdateService(apiURL: "http://example.com/releases", cacheDirectory: cacheDir)
        do {
            _ = try await insecureService.fetchGitHubReleaseUpdate(currentVersion: "0.7.0", channel: .stable)
            Issue.record("Expected insecure HTTP URL to be refused")
        } catch {
            #expect(error.localizedDescription.lowercased().contains("insecure"))
        }
    }

    // MARK: - macOS Target Inspection & Real DMG Staging

    @Test("macOS target inspection enforces packaged app, Applications/writable path, and dev override")
    func macOSTargetInspection() {
        let devStatus = MacOSAppUpdateInstaller.checkTarget(
            bundlePath: "/tmp/.build/debug/BakerCalc",
            bundleVersion: "0.7.0",
            environment: [:]
        )
        #expect(!devStatus.canSelfUpdate)
        #expect(devStatus.reason == AppUpdateCopy.devBinary)

        let devAllowed = MacOSAppUpdateInstaller.checkTarget(
            bundlePath: "/tmp/.build/debug/BakerCalc",
            bundleVersion: "0.7.0",
            environment: ["BAKERCALC_ALLOW_DEV_SELF_UPDATE": "1"]
        )
        #expect(devAllowed.canSelfUpdate)

        let dmgVolStatus = MacOSAppUpdateInstaller.checkTarget(
            bundlePath: "/Volumes/BakerCalc 0.7.0/BakerCalc.app",
            bundleVersion: "0.7.0",
            environment: [:]
        )
        #expect(!dmgVolStatus.canSelfUpdate)
        #expect(dmgVolStatus.reason == AppUpdateCopy.readOnlyVolume)

        let translocated = MacOSAppUpdateInstaller.checkTarget(
            bundlePath: "/private/var/folders/xx/AppTranslocation/ABC/d/BakerCalc.app",
            bundleVersion: "0.7.0",
            environment: [:]
        )
        #expect(!translocated.canSelfUpdate)

        let installed = MacOSAppUpdateInstaller.checkTarget(
            bundlePath: "/Applications/BakerCalc.app",
            bundleVersion: "0.7.0",
            environment: [:]
        )
        #expect(installed.canSelfUpdate)
        #expect(installed.reason.isEmpty)
    }

    @Test("macOS DMG staging mounts, extracts, verifies bundle ID, version, and codesign")
    func macOSDMGStagingVerification() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("bakercalc-dmg-stage-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let dmgSrc = root.appendingPathComponent("dmg-src", isDirectory: true)
        let fakeApp = dmgSrc.appendingPathComponent("BakerCalc.app", isDirectory: true)
        let macOSDir = fakeApp.appendingPathComponent("Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)

        // Minimal valid executable script inside the test bundle
        let execURL = macOSDir.appendingPathComponent("BakerCalc")
        try "#!/bin/sh\nexit 0\n".write(to: execURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: execURL.path)

        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>CFBundleExecutable</key>
            <string>BakerCalc</string>
            <key>CFBundleIdentifier</key>
            <string>com.bakercalc.mac</string>
            <key>CFBundleShortVersionString</key>
            <string>0.8.0</string>
            <key>CFBundleVersion</key>
            <string>2</string>
            <key>CFBundlePackageType</key>
            <string>APPL</string>
        </dict>
        </plist>
        """
        try plistXML.write(
            to: fakeApp.appendingPathComponent("Contents/Info.plist"),
            atomically: true,
            encoding: .utf8
        )

        // Ad-hoc sign fakeApp
        let signProc = Process()
        signProc.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        signProc.arguments = ["--force", "--deep", "--sign", "-", fakeApp.path]
        try signProc.run()
        signProc.waitUntilExit()
        #expect(signProc.terminationStatus == 0)

        // Pack into a real UDZO DMG
        let dmgURL = root.appendingPathComponent("BakerCalc-v0.8.0-macOS-arm64.dmg")
        let hdi = Process()
        hdi.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        hdi.arguments = ["create", "-volname", "BakerCalc 0.8.0", "-srcfolder", dmgSrc.path, "-ov", "-format", "UDZO", dmgURL.path]
        hdi.standardOutput = FileHandle.nullDevice
        hdi.standardError = FileHandle.nullDevice
        try hdi.run()
        hdi.waitUntilExit()
        #expect(hdi.terminationStatus == 0)

        // 1. Happy path: matching version & bundle ID succeeds
        let stageOK = root.appendingPathComponent("stage-ok", isDirectory: true)
        let okRes = MacOSAppUpdateInstaller.prepareArtifact(
            dmgPath: dmgURL.path,
            expectedVersion: "0.8.0",
            stageDirectory: stageOK.path,
            runningBundlePath: "/tmp/not-an-app-binary"
        )
        switch okRes {
        case .success(let stagedPath):
            #expect(stagedPath == stageOK.appendingPathComponent("BakerCalc.app").path)
            #expect(FileManager.default.fileExists(atPath: stagedPath))
            #expect(!FileManager.default.fileExists(atPath: stageOK.appendingPathComponent("mnt").path))
        case .failure(let err):
            Issue.record("Expected prepareArtifact success, got error: \(err.localizedDescription)")
        }

        // 2. Version mismatch fails and removes stage dir
        let stageBadVer = root.appendingPathComponent("stage-bad-ver", isDirectory: true)
        let badVerRes = MacOSAppUpdateInstaller.prepareArtifact(
            dmgPath: dmgURL.path,
            expectedVersion: "0.9.0",
            stageDirectory: stageBadVer.path,
            runningBundlePath: "/tmp/not-an-app-binary"
        )
        if case .success = badVerRes {
            Issue.record("Expected version mismatch to fail")
        }
        #expect(!FileManager.default.fileExists(atPath: stageBadVer.path))

        // 3. Bundle ID mismatch fails and removes stage dir
        let stageBadID = root.appendingPathComponent("stage-bad-id", isDirectory: true)
        let badIDRes = MacOSAppUpdateInstaller.prepareArtifact(
            dmgPath: dmgURL.path,
            expectedVersion: "0.8.0",
            stageDirectory: stageBadID.path,
            runningBundlePath: "/tmp/not-an-app-binary",
            expectedBundleIdentifier: "com.different.app"
        )
        if case .success = badIDRes {
            Issue.record("Expected bundle ID mismatch to fail")
        }
        #expect(!FileManager.default.fileExists(atPath: stageBadID.path))
    }
}

// MARK: - Test Helpers

private final class ProgressRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var _lastDownloaded: UInt64 = 0
    private var _lastTotal: UInt64 = 0

    var lastDownloaded: UInt64 {
        lock.lock()
        defer { lock.unlock() }
        return _lastDownloaded
    }

    func record(downloaded: UInt64, total: UInt64) {
        lock.lock()
        _lastDownloaded = downloaded
        _lastTotal = total
        lock.unlock()
    }
}

private final class LocalMockUpdateHTTPServer: @unchecked Sendable {
    let port: UInt16
    private let listenFD: Int32
    private let payload: Data
    private let payloadSHA: String
    private let lock = NSLock()
    private var stopped = false
    private var _downloadHits = 0
    private var thread: Thread?

    var downloadHitCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return _downloadHits
    }

    init(payload: Data, payloadSHA: String) throws {
        self.payload = payload
        self.payloadSHA = payloadSHA

        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw NSError(domain: "MockHTTP", code: 1, userInfo: [NSLocalizedDescriptionKey: "socket() failed"])
        }
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = 0
        addr.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))

        let bindRC = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRC == 0 else {
            Darwin.close(fd)
            throw NSError(domain: "MockHTTP", code: 2, userInfo: [NSLocalizedDescriptionKey: "bind() failed"])
        }
        guard Darwin.listen(fd, 16) == 0 else {
            Darwin.close(fd)
            throw NSError(domain: "MockHTTP", code: 3, userInfo: [NSLocalizedDescriptionKey: "listen() failed"])
        }

        var boundAddr = sockaddr_in()
        var boundLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &boundAddr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.getsockname(fd, $0, &boundLen)
            }
        }
        self.port = UInt16(bigEndian: boundAddr.sin_port)
        self.listenFD = fd

        let t = Thread { [weak self] in
            self?.acceptLoop()
        }
        self.thread = t
        t.start()
    }

    func stop() {
        lock.lock()
        let alreadyStopped = stopped
        stopped = true
        lock.unlock()
        if !alreadyStopped {
            Darwin.shutdown(listenFD, SHUT_RDWR)
            Darwin.close(listenFD)
        }
    }

    private func isStopped() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return stopped
    }

    private func acceptLoop() {
        while !isStopped() {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.accept(listenFD, $0, &clientLen)
                }
            }
            if clientFD < 0 {
                if isStopped() { break }
                continue
            }
            handleClient(clientFD)
            Darwin.close(clientFD)
        }
    }

    private func handleClient(_ fd: Int32) {
        var buf = [UInt8](repeating: 0, count: 4096)
        let n = Darwin.recv(fd, &buf, buf.count, 0)
        guard n > 0 else { return }
        let reqText = String(decoding: buf[0..<n], as: UTF8.self)
        let firstLine = reqText.split(separator: "\r\n", maxSplits: 1).first ?? ""
        let parts = firstLine.split(separator: " ")
        let path = parts.count >= 2 ? String(parts[1]) : "/"

        let assetName = "BakerCalc-v0.8.0-macOS-arm64.dmg"

        if path == "/releases" {
            let body = """
            [
              {
                "tag_name": "v0.8.0",
                "name": "BakerCalc v0.8.0",
                "draft": false,
                "prerelease": false,
                "html_url": "https://github.com/kaalabs/bakercalc/releases/tag/v0.8.0",
                "published_at": "2026-12-29T12:00:00Z",
                "assets": [
                  {
                    "name": "\(assetName)",
                    "size": \(payload.count),
                    "digest": "sha256:\(payloadSHA)",
                    "browser_download_url": "http://127.0.0.1:\(port)/download"
                  },
                  {
                    "name": "SHA256SUMS.txt",
                    "size": 120,
                    "browser_download_url": "http://127.0.0.1:\(port)/SHA256SUMS.txt"
                  }
                ]
              }
            ]
            """
            sendResponse(fd: fd, status: "200 OK", contentType: "application/json", extraHeaders: [], body: Data(body.utf8))
        } else if path == "/download" {
            let location = "http://127.0.0.1:\(port)/cdn/\(assetName)"
            sendResponse(
                fd: fd,
                status: "302 Found",
                contentType: "text/plain",
                extraHeaders: ["Location: \(location)"],
                body: Data()
            )
        } else if path == "/cdn/\(assetName)" {
            lock.lock()
            _downloadHits += 1
            lock.unlock()
            sendResponse(fd: fd, status: "200 OK", contentType: "application/octet-stream", extraHeaders: [], body: payload)
        } else if path == "/SHA256SUMS.txt" {
            let body = "\(payloadSHA)  \(assetName)\n"
            sendResponse(fd: fd, status: "200 OK", contentType: "text/plain", extraHeaders: [], body: Data(body.utf8))
        } else {
            sendResponse(fd: fd, status: "404 Not Found", contentType: "text/plain", extraHeaders: [], body: Data("not found".utf8))
        }
    }

    private func sendResponse(fd: Int32, status: String, contentType: String, extraHeaders: [String], body: Data) {
        var headers = [
            "HTTP/1.1 \(status)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Connection: close"
        ]
        headers.append(contentsOf: extraHeaders)
        let headerStr = headers.joined(separator: "\r\n") + "\r\n\r\n"
        var full = Data(headerStr.utf8)
        full.append(body)
        full.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            var sent = 0
            while sent < rawBuf.count {
                let w = Darwin.send(fd, base.advanced(by: sent), rawBuf.count - sent, 0)
                if w <= 0 { break }
                sent += w
            }
        }
    }
}
