import Foundation
import ServiceManagement

/// Wrapper around SMAppService.mainApp so launch-at-login state and errors are handled the
/// same way from the menu bar and the Settings window.
enum LoginItem {
    struct Status: Equatable {
        var isOn: Bool
        var needsApproval: Bool
    }

    static var status: Status {
        guard #available(macOS 13.0, *) else { return Status(isOn: false, needsApproval: false) }
        switch SMAppService.mainApp.status {
        case .enabled:
            return Status(isOn: true, needsApproval: false)
        case .requiresApproval:
            return Status(isOn: true, needsApproval: true)
        default:
            return Status(isOn: false, needsApproval: false)
        }
    }

    /// Enables or disables launch at login. Returns true when macOS still needs the user to
    /// approve the login item in System Settings.
    @discardableResult
    static func setEnabled(_ enabled: Bool) throws -> Bool {
        guard #available(macOS 13.0, *) else { return false }
        let service = SMAppService.mainApp

        if enabled {
            switch service.status {
            case .enabled:
                return false
            case .requiresApproval:
                SMAppService.openSystemSettingsLoginItems()
                return true
            default:
                try service.register()
                return SMAppService.mainApp.status == .requiresApproval
            }
        } else {
            switch service.status {
            case .enabled, .requiresApproval:
                try service.unregister()
            default:
                break
            }
            return false
        }
    }

    static func openSystemSettings() {
        guard #available(macOS 13.0, *) else { return }
        SMAppService.openSystemSettingsLoginItems()
    }
}
