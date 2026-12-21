import Foundation

/// Central product metadata. Keeping the display name and identifiers here makes a future
/// rename (and version bumps) a one-place change for UI copy and settings.
enum AppInfo {
    static let displayName = "EyePause"
    static let bundleID = "com.eyepause.app"

    // Fallbacks keep `swift run EyePause --version` informative when there is no app bundle.
    // Keep these in sync with Support/Info.plist.
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.1.0"
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "2"
    }

    static var versionString: String {
        "Version \(version) (\(build))"
    }
}
