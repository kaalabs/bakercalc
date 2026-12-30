import Foundation

/// Canonical version and GitHub release metadata for BakerCalc.
/// Updated automatically by `scripts/bump-version.sh`.
public enum AppVersion {
    public static let current: String = "1.0.2"
    public static let build: Int = 10
    public static let bundleIdentifier: String = "com.bakercalc.mac"
    public static let appName: String = "BakerCalc"

    public static let githubRepo: String = "kaalabs/bakercalc"
    public static let githubRepoURL: String = "https://github.com/kaalabs/bakercalc"
    public static let githubReleasesAPIURL: String = "https://api.github.com/repos/kaalabs/bakercalc/releases?per_page=15"
    public static let githubReleasesBaseURL: String = "https://github.com/kaalabs/bakercalc/releases"

    /// Reads the live version from the running app bundle when packaged, falling back to the compiled constant.
    public static func runtimeVersion(bundle: Bundle = .main) -> String {
        if let shortVer = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
            let trimmed = shortVer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return current
    }

    /// Reads the live build number from the running app bundle when packaged, falling back to the compiled constant.
    public static func runtimeBuild(bundle: Bundle = .main) -> String {
        if let buildStr = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
            let trimmed = buildStr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                return trimmed
            }
        }
        return "\(build)"
    }

    public static func displayString(bundle: Bundle = .main) -> String {
        "\(runtimeVersion(bundle: bundle)) (Build \(runtimeBuild(bundle: bundle)))"
    }
}
