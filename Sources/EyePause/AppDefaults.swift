import Foundation

/// Single defaults domain (`com.eyepause.app`) whether the app runs from its bundle or as a
/// raw SwiftPM binary. Using the app's own bundle ID as a *suite* name is invalid inside the
/// bundle, so use `.standard` there and the named suite for the raw binary.
enum AppDefaults {
    static let bundleID = AppInfo.bundleID

    static let shared: UserDefaults = {
        if Bundle.main.bundleIdentifier == bundleID {
            return .standard
        }
        if let suite = UserDefaults(suiteName: bundleID) {
            return suite
        }
        return .standard
    }()
}
