import AppKit
import SwiftUI

/// Borderless panel that can become key for keyboard interaction while staying non-activating.
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Hosting view that accepts the first click even when the app is inactive, so buttons on
/// non-activating panels work without stealing focus.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

enum PanelSupport {
    /// The screen the user is actually working on: the display containing the frontmost app's
    /// largest on-screen window, falling back to the display under the pointer.
    static func activeScreen() -> NSScreen? {
        if let app = NSWorkspace.shared.frontmostApplication,
           app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
           let windows = CGWindowListCopyWindowInfo(
               [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
           ) as? [[String: Any]] {
            var bestRect: CGRect?
            var bestArea: CGFloat = 0
            for info in windows {
                guard let owner = info[kCGWindowOwnerPID as String] as? pid_t,
                      owner == app.processIdentifier else { continue }
                let layer = info[kCGWindowLayer as String] as? Int ?? 0
                guard layer == 0 else { continue }
                guard let bounds = info[kCGWindowBounds as String] as? [String: Any],
                      let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary) else { continue }
                let area = rect.width * rect.height
                if area > bestArea {
                    bestArea = area
                    bestRect = rect
                }
            }
            if let rect = bestRect, let main = NSScreen.screens.first {
                let point = CGPoint(x: rect.midX, y: main.frame.height - rect.midY)
                if let screen = NSScreen.screens.first(where: { NSMouseInRect(point, $0.frame, false) }) {
                    return screen
                }
            }
        }

        let mouse = NSEvent.mouseLocation
        if let underMouse = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) {
            return underMouse
        }
        return NSScreen.main ?? NSScreen.screens.first
    }

    @discardableResult
    static func placeTopRight(
        _ panel: NSPanel,
        width: CGFloat,
        height: CGFloat,
        on screen: NSScreen? = nil,
        margin: CGFloat = 16
    ) -> Bool {
        guard let screen = screen ?? activeScreen() else { return false }
        let frame = screen.visibleFrame
        let origin = NSPoint(
            x: frame.maxX - width - margin,
            y: frame.maxY - height - 12
        )
        panel.setFrameOrigin(origin)
        return true
    }
}
