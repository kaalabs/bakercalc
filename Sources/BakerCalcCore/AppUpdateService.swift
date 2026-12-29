import CryptoKit
import Darwin
import Foundation

// MARK: - Service Constants & Outcomes

public enum AppUpdateConstants {
    public static let checkIntervalSeconds: Int64 = 300 // 5 minutes
    public static let initialBackgroundDelaySeconds: TimeInterval = 10
    public static let backgroundPollTickSeconds: TimeInterval = 60
    public static let notFoundAutoDismissSeconds: TimeInterval = 5
    public static let maxArtifactBytes: UInt64 = 268_435_456 // 256 MiB safety cap
    public static let maxRedirectHops: Int = 10
}

public enum AppUpdateDownloadOutcome: Equatable, Sendable {
    case ready(path: String)
    case cancelled
    case failed(error: String)
}

public enum AppUpdateInstallOutcome: Equatable, Sendable {
    case relaunchScheduled
    case cancelled(message: String)
    case failed(error: String)
}

public enum AppUpdateServiceError: Error, LocalizedError, Equatable, Sendable {
    case message(String)

    public var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}

// MARK: - Environment & Path Helpers

public enum AppUpdateEnvironment {
    public static func cacheDirectory(environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let custom = environment["BAKERCALC_UPDATE_CACHE_DIR"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return URL(fileURLWithPath: custom, isDirectory: true)
        }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return caches
            .appendingPathComponent("BakerCalc", isDirectory: true)
            .appendingPathComponent("updates", isDirectory: true)
    }

    public static func resolveAPIURL(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let custom = environment["BAKERCALC_UPDATE_API_URL"]?.trimmingCharacters(in: .whitespacesAndNewlines),
           !custom.isEmpty {
            return custom
        }
        return AppVersion.githubReleasesAPIURL
    }

    public static func isLoopbackHTTPURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "http" else { return false }
        let host = url.host?.lowercased() ?? ""
        return host == "127.0.0.1" || host == "localhost" || host == "::1" || host == "[::1]"
    }
}

// MARK: - Secure Redirect & Streaming HTTP Client

private final class UpdateRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let allowLoopbackHTTP: Bool
    private let lock = NSLock()
    private var hopCount = 0
    private var refusalReason: String?

    init(allowLoopbackHTTP: Bool) {
        self.allowLoopbackHTTP = allowLoopbackHTTP
    }

    var redirectRefusalError: String? {
        lock.lock()
        defer { lock.unlock() }
        return refusalReason
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        lock.lock()
        hopCount += 1
        let currentHops = hopCount
        lock.unlock()

        if currentHops > AppUpdateConstants.maxRedirectHops {
            setRefusal("Too many redirects while downloading update.")
            completionHandler(nil)
            return
        }

        guard let nextURL = request.url, let scheme = nextURL.scheme?.lowercased() else {
            setRefusal("Update server returned an invalid redirect URL.")
            completionHandler(nil)
            return
        }

        let prevScheme = task.currentRequest?.url?.scheme?.lowercased()
        if prevScheme == "https" && scheme == "http" {
            setRefusal("Refused HTTPS to HTTP downgrade during update.")
            completionHandler(nil)
            return
        }
        if scheme == "http" && !(allowLoopbackHTTP && AppUpdateEnvironment.isLoopbackHTTPURL(nextURL)) {
            setRefusal("Refused insecure HTTP redirect during update.")
            completionHandler(nil)
            return
        }
        if scheme != "https" && scheme != "http" {
            setRefusal("Refused unsupported URL scheme during update.")
            completionHandler(nil)
            return
        }

        // Strip GitHub API headers on redirect hops (e.g. GitHub -> CDN signed URLs)
        var sanitized = request
        sanitized.setValue("BakerCalc/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        sanitized.setValue(nil, forHTTPHeaderField: "Accept")
        sanitized.setValue(nil, forHTTPHeaderField: "X-GitHub-Api-Version")
        completionHandler(sanitized)
    }

    private func setRefusal(_ reason: String) {
        lock.lock()
        if refusalReason == nil {
            refusalReason = reason
        }
        lock.unlock()
    }
}

private final class StreamingFileDownloadDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let redirectGuard: UpdateRedirectGuard
    private let partURL: URL
    private let fallbackTotalBytes: UInt64
    private let maxBytes: UInt64
    private let onProgress: @Sendable (UInt64, UInt64) -> Void

    private let lock = NSLock()
    private var fileHandle: FileHandle?
    private var hasher = SHA256()
    private var downloadedBytes: UInt64 = 0
    private var totalBytes: UInt64
    private var lastEmitTime: ContinuousClock.Instant?
    private var httpStatusCode: Int = 0
    private var failureMessage: String?
    private var continuation: CheckedContinuation<Result<String, AppUpdateServiceError>, Never>?
    private var finished = false

    init(
        allowLoopbackHTTP: Bool,
        partURL: URL,
        fallbackTotalBytes: UInt64,
        maxBytes: UInt64,
        onProgress: @escaping @Sendable (UInt64, UInt64) -> Void
    ) {
        self.redirectGuard = UpdateRedirectGuard(allowLoopbackHTTP: allowLoopbackHTTP)
        self.partURL = partURL
        self.fallbackTotalBytes = fallbackTotalBytes
        self.totalBytes = fallbackTotalBytes
        self.maxBytes = maxBytes
        self.onProgress = onProgress
    }

    func setContinuation(_ cont: CheckedContinuation<Result<String, AppUpdateServiceError>, Never>) {
        lock.lock()
        self.continuation = cont
        lock.unlock()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        redirectGuard.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: request,
            completionHandler: completionHandler
        )
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            fail("Invalid HTTP response from update server.")
            completionHandler(.cancel)
            return
        }

        lock.lock()
        httpStatusCode = http.statusCode
        if http.expectedContentLength > 0 {
            totalBytes = UInt64(http.expectedContentLength)
        } else {
            totalBytes = fallbackTotalBytes
        }
        lock.unlock()

        if http.statusCode < 200 || http.statusCode >= 300 {
            if http.statusCode == 403 || http.statusCode == 429 {
                fail(AppUpdateCopy.rateLimited)
            } else {
                fail("Download failed with HTTP \(http.statusCode).")
            }
            completionHandler(.cancel)
            return
        }

        if totalBytes > maxBytes {
            fail("Update artifact exceeds maximum allowed size.")
            completionHandler(.cancel)
            return
        }

        do {
            FileManager.default.createFile(atPath: partURL.path, contents: nil)
            let handle = try FileHandle(forWritingTo: partURL)
            lock.lock()
            self.fileHandle = handle
            lock.unlock()
            completionHandler(.allow)
        } catch {
            fail("Could not create temporary update file in cache directory.")
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        if failureMessage != nil {
            lock.unlock()
            dataTask.cancel()
            return
        }
        let nextTotal = downloadedBytes + UInt64(data.count)
        if nextTotal > maxBytes {
            failureMessage = "Update artifact exceeds maximum allowed size."
            lock.unlock()
            dataTask.cancel()
            return
        }
        guard let handle = fileHandle else {
            failureMessage = "Could not write downloaded update data to disk."
            lock.unlock()
            dataTask.cancel()
            return
        }
        do {
            try handle.write(contentsOf: data)
        } catch {
            failureMessage = "Could not write downloaded update data to disk."
            lock.unlock()
            dataTask.cancel()
            return
        }
        hasher.update(data: data)
        downloadedBytes = nextTotal
        let curDownloaded = downloadedBytes
        let curTotal = totalBytes
        let now = ContinuousClock.now
        let shouldEmit: Bool
        if let prev = lastEmitTime {
            shouldEmit = (now - prev) >= .milliseconds(80)
        } else {
            shouldEmit = true
        }
        if shouldEmit {
            lastEmitTime = now
        }
        lock.unlock()

        if shouldEmit {
            onProgress(curDownloaded, curTotal)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let handle = fileHandle
        fileHandle = nil
        let curDownloaded = downloadedBytes
        let curTotal = totalBytes
        let existingFailure = failureMessage
        let refusal = redirectGuard.redirectRefusalError
        let digest = hasher.finalize()
        lock.unlock()

        try? handle?.close()

        if let refusal {
            complete(.failure(.message(refusal)))
            return
        }
        if let existingFailure {
            complete(.failure(.message(existingFailure)))
            return
        }
        if let error {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
                complete(.failure(.message("__CANCELLED__")))
            } else {
                complete(.failure(.message(AppUpdateService.describeURLError(error))))
            }
            return
        }

        onProgress(curDownloaded, curTotal)
        let shaHex = digest.map { String(format: "%02x", $0) }.joined()
        complete(.success(shaHex))
    }

    private func fail(_ message: String) {
        lock.lock()
        if failureMessage == nil {
            failureMessage = message
        }
        lock.unlock()
    }

    private func complete(_ result: Result<String, AppUpdateServiceError>) {
        lock.lock()
        guard !finished else {
            lock.unlock()
            return
        }
        finished = true
        let cont = continuation
        continuation = nil
        lock.unlock()
        cont?.resume(returning: result)
    }
}

// MARK: - AppUpdateService

public struct AppUpdateService: Sendable {
    public let apiURL: String
    public let cacheDirectory: URL

    public init(
        apiURL: String = AppUpdateEnvironment.resolveAPIURL(),
        cacheDirectory: URL = AppUpdateEnvironment.cacheDirectory()
    ) {
        self.apiURL = apiURL
        self.cacheDirectory = cacheDirectory
    }

    public static func describeURLError(_ error: Error) -> String {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain {
            switch nsErr.code {
            case NSURLErrorTimedOut:
                return "Timed out connecting to GitHub."
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                return "Could not resolve GitHub hostname. Check your internet connection."
            case NSURLErrorNotConnectedToInternet, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost:
                return "Could not connect to GitHub. Check your internet connection."
            case NSURLErrorSecureConnectionFailed,
                 NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted,
                 NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid:
                return "Secure TLS connection to GitHub failed."
            case NSURLErrorCancelled:
                return "Update operation cancelled."
            default:
                return AppUpdateCopy.checkFailed
            }
        }
        return error.localizedDescription
    }

    private static func readSmallData(
        urlString: String,
        acceptHeader: String,
        timeoutSeconds: TimeInterval
    ) async throws -> (Int, Data) {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && AppUpdateEnvironment.isLoopbackHTTPURL(url)) else {
            throw AppUpdateServiceError.message("Refused insecure or invalid update URL.")
        }

        let allowLoopback = AppUpdateEnvironment.isLoopbackHTTPURL(url)
        let redirectGuard = UpdateRedirectGuard(allowLoopbackHTTP: allowLoopback)
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = timeoutSeconds
        config.timeoutIntervalForResource = timeoutSeconds
        config.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: config, delegate: redirectGuard, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = timeoutSeconds
        request.setValue("BakerCalc/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        if !acceptHeader.isEmpty {
            request.setValue(acceptHeader, forHTTPHeaderField: "Accept")
            if acceptHeader.contains("github") {
                request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
            }
        }

        do {
            let (data, response) = try await session.data(for: request)
            if let refusal = redirectGuard.redirectRefusalError {
                throw AppUpdateServiceError.message(refusal)
            }
            guard let http = response as? HTTPURLResponse else {
                throw AppUpdateServiceError.message(AppUpdateCopy.checkFailed)
            }
            if data.count > 4_194_304 {
                throw AppUpdateServiceError.message("Update metadata response exceeded maximum size.")
            }
            return (http.statusCode, data)
        } catch let serviceErr as AppUpdateServiceError {
            throw serviceErr
        } catch {
            if let refusal = redirectGuard.redirectRefusalError {
                throw AppUpdateServiceError.message(refusal)
            }
            if error is CancellationError {
                throw CancellationError()
            }
            throw AppUpdateServiceError.message(Self.describeURLError(error))
        }
    }

    public func fetchGitHubReleaseUpdate(
        currentVersion: String = AppVersion.runtimeVersion(),
        channel: UpdateChannel,
        architecture: UpdateArchitecture = .current
    ) async throws -> AvailableUpdate? {
        let (status, data) = try await Self.readSmallData(
            urlString: apiURL,
            acceptHeader: "application/vnd.github+json",
            timeoutSeconds: 20
        )
        if status == 403 || status == 429 {
            throw AppUpdateServiceError.message(AppUpdateCopy.rateLimited)
        }
        if status < 200 || status >= 300 {
            throw AppUpdateServiceError.message("GitHub Releases returned HTTP \(status).")
        }
        return AppUpdateParser.selectBestGitHubRelease(
            jsonData: data,
            currentVersion: currentVersion,
            channel: channel,
            architecture: architecture
        )
    }

    public static func fileSHA256Hex(at url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = (try? handle.read(upToCount: 65_536)) ?? Data()
            if chunk.isEmpty { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    public static func pruneOldCachedUpdates(in cacheDir: URL, keepingFileName keepName: String) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: cacheDir,
            includingPropertiesForKeys: nil
        ) else { return }
        for entry in entries {
            let name = entry.lastPathComponent
            if name == keepName { continue }
            if name.hasSuffix(".dmg") || name.hasSuffix(".part") {
                try? FileManager.default.removeItem(at: entry)
            }
        }
    }

    public func streamDownloadVerified(
        update: AvailableUpdate,
        onProgress: @escaping @Sendable (UInt64, UInt64) -> Void
    ) async -> AppUpdateDownloadOutcome {
        if Task.isCancelled { return .cancelled }

        var expectedSHA = update.asset.sha256Hex
        if expectedSHA == nil, let sumsURL = update.checksumsURL {
            if let (st, sumsData) = try? await Self.readSmallData(
                urlString: sumsURL,
                acceptHeader: "text/plain",
                timeoutSeconds: 15
            ), st >= 200 && st < 300, let text = String(data: sumsData, encoding: .utf8) {
                expectedSHA = AppUpdateParser.parseSHA256Sums(text, forAsset: update.asset.name)
            }
        }

        guard let wantSHA = expectedSHA else {
            return .failed(error: AppUpdateCopy.digestMissing)
        }

        if Task.isCancelled { return .cancelled }

        let fm = FileManager.default
        try? fm.createDirectory(at: cacheDirectory, withIntermediateDirectories: true)
        let finalURL = cacheDirectory.appendingPathComponent(update.asset.name, isDirectory: false)
        let partURL = cacheDirectory.appendingPathComponent("\(update.asset.name).part", isDirectory: false)

        // Reuse an already-downloaded and verified cached artifact
        if fm.fileExists(atPath: finalURL.path) {
            if Self.fileSHA256Hex(at: finalURL) == wantSHA {
                return .ready(path: finalURL.path)
            }
            try? fm.removeItem(at: finalURL)
        }
        try? fm.removeItem(at: partURL)

        guard let downloadURL = URL(string: update.asset.downloadURL),
              let scheme = downloadURL.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && AppUpdateEnvironment.isLoopbackHTTPURL(downloadURL)) else {
            return .failed(error: "Invalid update download URL.")
        }

        let allowLoopback = AppUpdateEnvironment.isLoopbackHTTPURL(downloadURL)
        let delegate = StreamingFileDownloadDelegate(
            allowLoopbackHTTP: allowLoopback,
            partURL: partURL,
            fallbackTotalBytes: update.asset.sizeBytes,
            maxBytes: AppUpdateConstants.maxArtifactBytes,
            onProgress: onProgress
        )

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 45
        config.timeoutIntervalForResource = 600
        config.requestCachePolicy = .reloadIgnoringLocalCacheData

        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        var request = URLRequest(url: downloadURL)
        request.httpMethod = "GET"
        request.setValue("BakerCalc/\(AppVersion.current)", forHTTPHeaderField: "User-Agent")
        request.setValue("application/octet-stream", forHTTPHeaderField: "Accept")

        let dataTask = session.dataTask(with: request)
        let result: Result<String, AppUpdateServiceError> = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                delegate.setContinuation(continuation)
                dataTask.resume()
            }
        } onCancel: {
            dataTask.cancel()
        }

        if Task.isCancelled {
            try? fm.removeItem(at: partURL)
            return .cancelled
        }

        switch result {
        case .failure(let err):
            try? fm.removeItem(at: partURL)
            let msg = err.localizedDescription
            if msg == "__CANCELLED__" {
                return .cancelled
            }
            return .failed(error: msg)

        case .success(let actualSHA):
            if actualSHA != wantSHA {
                try? fm.removeItem(at: partURL)
                return .failed(error: AppUpdateCopy.digestMismatch)
            }
            do {
                if fm.fileExists(atPath: finalURL.path) {
                    try fm.removeItem(at: finalURL)
                }
                try fm.moveItem(at: partURL, to: finalURL)
            } catch {
                try? fm.removeItem(at: partURL)
                return .failed(error: "Could not finalize cached update artifact.")
            }
            Self.pruneOldCachedUpdates(in: cacheDirectory, keepingFileName: update.asset.name)
            return .ready(path: finalURL.path)
        }
    }
}

// MARK: - Native macOS DMG Staging, Signature Verification & Atomic Bundle Swap Installer

public enum MacOSAppUpdateInstaller {
    private static func runTool(_ executablePath: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let outStr = String(data: outData, encoding: .utf8) ?? ""
        let errStr = String(data: errData, encoding: .utf8) ?? ""
        return (process.terminationStatus, outStr, errStr)
    }

    private static func normalizeVersionString(_ raw: String) -> String {
        var t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.hasPrefix("v") || t.hasPrefix("V") {
            t.removeFirst()
        }
        return t
    }

    private static func codesignTeamIdentifier(bundlePath: String) -> String {
        let res = runTool("/usr/bin/codesign", arguments: ["-dv", bundlePath])
        guard res.exitCode == 0 else { return "" }
        let combined = res.stdout + "\n" + res.stderr
        for line in combined.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("TeamIdentifier=") {
                let val = line.dropFirst("TeamIdentifier=".count).trimmingCharacters(in: .whitespacesAndNewlines)
                if val == "not set" { return "" }
                return val
            }
        }
        return ""
    }

    private static func shellSingleQuote(_ s: String) -> String {
        "'\(s.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static func appleScriptQuote(_ s: String) -> String {
        let escaped = s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }

    /// Inspects the running application bundle to determine whether in-place self-updating is safe.
    public static func checkTarget(
        bundlePath: String = Bundle.main.bundlePath,
        bundleVersion: String = AppVersion.runtimeVersion(),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> UpdateTargetStatus {
        let forceAllow = environment["BAKERCALC_ALLOW_DEV_SELF_UPDATE"] == "1"

        if !bundlePath.hasSuffix(".app") {
            if forceAllow {
                return UpdateTargetStatus(
                    canSelfUpdate: true,
                    targetPath: bundlePath,
                    bundleVersion: bundleVersion,
                    reason: ""
                )
            }
            return UpdateTargetStatus(
                canSelfUpdate: false,
                targetPath: bundlePath,
                bundleVersion: bundleVersion,
                reason: AppUpdateCopy.devBinary
            )
        }

        if bundlePath.hasPrefix("/Volumes/") || bundlePath.contains("/AppTranslocation/") {
            return UpdateTargetStatus(
                canSelfUpdate: false,
                targetPath: bundlePath,
                bundleVersion: bundleVersion,
                reason: AppUpdateCopy.readOnlyVolume
            )
        }

        return UpdateTargetStatus(
            canSelfUpdate: true,
            targetPath: bundlePath,
            bundleVersion: bundleVersion,
            reason: ""
        )
    }

    /// Silently mounts the verified `.dmg`, extracts `BakerCalc.app` into `stageDirectory`, verifies bundle ID,
    /// marketing version, code signature, and signing team continuity.
    public static func prepareArtifact(
        dmgPath: String,
        expectedVersion: String,
        stageDirectory: String,
        runningBundlePath: String = Bundle.main.bundlePath,
        expectedBundleIdentifier: String = AppVersion.bundleIdentifier
    ) -> Result<String, AppUpdateServiceError> {
        let expVer = normalizeVersionString(expectedVersion)
        guard !dmgPath.isEmpty, !stageDirectory.isEmpty else {
            return .failure(.message("Invalid update staging paths."))
        }

        let fm = FileManager.default
        let stageURL = URL(fileURLWithPath: stageDirectory, isDirectory: true)
        let mntURL = stageURL.appendingPathComponent("mnt", isDirectory: true)

        try? fm.removeItem(at: stageURL)
        do {
            try fm.createDirectory(at: mntURL, withIntermediateDirectories: true)
        } catch {
            return .failure(.message(error.localizedDescription))
        }

        let attach = runTool(
            "/usr/bin/hdiutil",
            arguments: ["attach", "-nobrowse", "-readonly", "-noautoopen", "-mountpoint", mntURL.path, dmgPath]
        )
        if attach.exitCode != 0 {
            try? fm.removeItem(at: stageURL)
            let msg = attach.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(.message(msg.isEmpty ? "Could not mount downloaded disk image." : msg))
        }

        let stagedAppURL = stageURL.appendingPathComponent("BakerCalc.app", isDirectory: true)
        var copyError: String?

        do {
            defer {
                _ = runTool("/usr/bin/hdiutil", arguments: ["detach", mntURL.path, "-force"])
                try? fm.removeItem(at: mntURL)
            }

            var srcAppURL = mntURL.appendingPathComponent("BakerCalc.app", isDirectory: true)
            if !fm.fileExists(atPath: srcAppURL.path) {
                let entries = (try? fm.contentsOfDirectory(atPath: mntURL.path)) ?? []
                if let firstApp = entries.first(where: { $0.hasSuffix(".app") }) {
                    srcAppURL = mntURL.appendingPathComponent(firstApp, isDirectory: true)
                }
            }

            if !fm.fileExists(atPath: srcAppURL.path) {
                copyError = "Downloaded disk image does not contain BakerCalc.app."
            } else {
                let ditto = runTool("/usr/bin/ditto", arguments: [srcAppURL.path, stagedAppURL.path])
                if ditto.exitCode != 0 {
                    let msg = ditto.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    copyError = msg.isEmpty ? "Failed to extract BakerCalc.app from disk image." : msg
                }
            }
        }

        if let copyError {
            try? fm.removeItem(at: stageURL)
            return .failure(.message(copyError))
        }

        // Verify Info.plist bundle identifier and version
        let plistURL = stagedAppURL.appendingPathComponent("Contents/Info.plist")
        let info = NSDictionary(contentsOf: plistURL) as? [String: Any] ?? [:]
        let bundleID = (info["CFBundleIdentifier"] as? String) ?? ""
        let stagedVer = normalizeVersionString((info["CFBundleShortVersionString"] as? String) ?? "")

        if bundleID != expectedBundleIdentifier {
            try? fm.removeItem(at: stageURL)
            return .failure(.message("Downloaded app bundle identifier does not match BakerCalc."))
        }
        if !expVer.isEmpty && !stagedVer.isEmpty && stagedVer != expVer {
            try? fm.removeItem(at: stageURL)
            return .failure(.message("Downloaded app version (\(stagedVer)) does not match expected release (\(expVer))."))
        }

        // Clear quarantine attribute before signature verification and launch
        _ = runTool("/usr/bin/xattr", arguments: ["-dr", "com.apple.quarantine", stagedAppURL.path])

        // Verify code signature integrity
        let cs = runTool("/usr/bin/codesign", arguments: ["--verify", "--deep", "--strict", stagedAppURL.path])
        if cs.exitCode != 0 {
            try? fm.removeItem(at: stageURL)
            let detail = cs.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return .failure(.message(detail.isEmpty ? "Code signature verification failed for staged BakerCalc.app." : detail))
        }

        // Enforce TeamIdentifier continuity when the running bundle is signed by a real Apple Developer team
        if runningBundlePath.hasSuffix(".app") {
            let curTeam = codesignTeamIdentifier(bundlePath: runningBundlePath)
            if !curTeam.isEmpty {
                let newTeam = codesignTeamIdentifier(bundlePath: stagedAppURL.path)
                if curTeam != newTeam {
                    try? fm.removeItem(at: stageURL)
                    return .failure(.message("Downloaded app signing team does not match the installed BakerCalc app."))
                }
            }
        }

        return .success(stagedAppURL.path)
    }

    private static func spawnDetachedHelper(script: String, args: [String]) -> Bool {
        // Launch a short-lived /bin/sh wrapper that starts a detached background /bin/sh via nohup.
        // This avoids fork() in a multi-threaded Swift process while ensuring the helper survives app exit.
        let wrapper = "nohup /bin/sh -c \"$1\" bakercalc-updater \"$2\" \"$3\" \"$4\" \"$5\" </dev/null >/dev/null 2>&1 &"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        var padded = args
        while padded.count < 4 { padded.append("") }
        process.arguments = ["-c", wrapper, "bakercalc-launcher", script, padded[0], padded[1], padded[2], padded[3]]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice

        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }

    /// Replaces `targetAppPath` with `stagedAppPath` and schedules an automatic relaunch after the current process exits.
    public static func installAndScheduleRelaunch(
        stagedAppPath: String,
        targetAppPath: String
    ) -> AppUpdateInstallOutcome {
        guard !stagedAppPath.isEmpty, !targetAppPath.isEmpty else {
            return .failed(error: "Missing update bundle path.")
        }

        let targetURL = URL(fileURLWithPath: targetAppPath)
        let stagedURL = URL(fileURLWithPath: stagedAppPath)
        let parentDir = targetURL.deletingLastPathComponent().path
        let stageParent = stagedURL.deletingLastPathComponent().path
        let pidStr = "\(getpid())"

        let userWritable = (access(parentDir, W_OK) == 0) && (access(targetAppPath, W_OK) == 0)

        if !userWritable {
            // Prompt for administrator privileges BEFORE quitting so cancelling keeps BakerCalc open cleanly.
            let backupPath = "\(targetAppPath).old-\(pidStr)"
            let shellCmd =
                "mv \(shellSingleQuote(targetAppPath)) \(shellSingleQuote(backupPath)) " +
                "&& (mv \(shellSingleQuote(stagedAppPath)) \(shellSingleQuote(targetAppPath)) " +
                "|| (mv \(shellSingleQuote(backupPath)) \(shellSingleQuote(targetAppPath)); exit 1)) " +
                "&& rm -rf \(shellSingleQuote(backupPath)) \(shellSingleQuote(stageParent))"

            let appleScript = "do shell script \(appleScriptQuote(shellCmd)) with administrator privileges"
            let res = runTool("/usr/bin/osascript", arguments: ["-e", appleScript])
            if res.exitCode != 0 {
                let errText = res.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                let cancelled = errText.contains("-128") || errText.lowercased().contains("cancel")
                if cancelled {
                    return .cancelled(message: AppUpdateCopy.authCancelled)
                }
                return .failed(error: errText.isEmpty ? "Could not replace BakerCalc.app." : errText)
            }

            let relaunchOnly = """
            i=0; while kill -0 "$3" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.1; i=$((i+1)); done;
            /usr/bin/open -n "$1"
            """
            guard spawnDetachedHelper(script: relaunchOnly, args: [targetAppPath, "", pidStr, ""]) else {
                return .failed(error: "Update installed, but automatic relaunch could not be scheduled.")
            }
            return .relaunchScheduled
        }

        // Standard user-writable atomic bundle swap after clean app exit
        let swapAndRelaunch = """
        TARGET="$1"; STAGED="$2"; OLDPID="$3"; STAGEDIR="$4";
        i=0; while kill -0 "$OLDPID" 2>/dev/null && [ $i -lt 150 ]; do sleep 0.1; i=$((i+1)); done;
        BACKUP="${TARGET}.old-${OLDPID}";
        if [ -e "$TARGET" ]; then mv "$TARGET" "$BACKUP" || exit 1; fi;
        if mv "$STAGED" "$TARGET"; then
          rm -rf "$BACKUP" "$STAGEDIR";
          /usr/bin/open -n "$TARGET";
        else
          if [ -e "$BACKUP" ]; then mv "$BACKUP" "$TARGET"; fi;
          exit 1;
        fi
        """

        guard spawnDetachedHelper(script: swapAndRelaunch, args: [targetAppPath, stagedAppPath, pidStr, stageParent]) else {
            return .failed(error: "Could not schedule bundle replacement helper.")
        }

        return .relaunchScheduled
    }
}
