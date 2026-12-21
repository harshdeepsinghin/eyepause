import AppKit
import SwiftUI

final class BreakOverlayController {
    private var panel: FloatingPanel?
    private var model: OverlayModel?
    private var keyMonitor: Any?
    private var hideWorkItem: DispatchWorkItem?
    private var isResting = false
    private var isStrict = false
    private var shownAt = Date.distantPast

    private(set) var isVisible = false

    var onSkip: (() -> Void)?
    var onSnooze: (() -> Void)?

    private static let longTips: [String] = [
        "Stand up, stretch, and let your eyes focus far away.",
        "Walk to a window and give your body a minute to reset.",
        "Roll your shoulders, blink slowly, and breathe out.",
    ]

    private static let tips: [String] = [
        "Find something far away and let your focus soften.",
        "Blink slowly and take an easy breath.",
        "Let your jaw and shoulders drop.",
        "Look out a window if you have one nearby.",
    ]

    func show(
        restDuration: TimeInterval,
        isStrict: Bool,
        snoozeAvailable: Bool,
        snoozeLabel: String,
        isLongBreak: Bool = false,
        onSkip: @escaping () -> Void,
        onSnooze: @escaping () -> Void
    ) {
        closePanel()
        self.isStrict = isStrict
        self.isResting = true
        self.onSkip = onSkip
        self.onSnooze = onSnooze

        let total = max(1, restDuration)
        let tip: String
        if isLongBreak {
            tip = Self.longTips.randomElement() ?? Self.longTips[0]
        } else {
            tip = Self.tips.randomElement() ?? Self.tips[0]
        }
        let model = OverlayModel(
            total: total,
            startedAt: Date(),
            isStrict: isStrict,
            snoozeAvailable: snoozeAvailable,
            snoozeLabel: snoozeLabel,
            tip: tip,
            isLongBreak: isLongBreak,
            onSkip: { [weak self] in self?.onSkip?() },
            onSnooze: { [weak self] in self?.onSnooze?() }
        )
        self.model = model

        let size = NSSize(width: 440, height: 320)
        guard let screen = PanelSupport.activeScreen() else { return }
        let origin = NSPoint(
            x: screen.frame.midX - size.width / 2,
            y: screen.frame.midY - size.height / 2 + 24
        )
        let panel = FloatingPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.animationBehavior = .none
        // Best-effort exclusion from captures. Recent ScreenCaptureKit-based capture can ignore
        // this, so call/screen-share suppression remains the primary safeguard.
        panel.sharingType = .none

        let hosting = FirstMouseHostingView(
            rootView: BreakOverlayView(model: model).environment(\.colorScheme, .dark)
        )
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting
        self.panel = panel
        isVisible = true
        shownAt = Date()

        // Deliberately do NOT activate the app or make the panel key: typing keeps going to
        // whatever the user was doing. Buttons use acceptsFirstMouse, so clicks work directly.
        panel.orderFrontRegardless()
        installKeyMonitor()
    }

    /// Briefly show a compliment after a completed rest, then close automatically.
    func showCompleted() {
        guard isVisible, isResting else { return }
        isResting = false
        removeKeyMonitor()
        withAnimation(.easeOut(duration: 0.2)) {
            model?.mode = .completed
        }
        let work = DispatchWorkItem { [weak self] in
            self?.hide()
        }
        hideWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2, execute: work)
    }

    func updateStrict(_ strict: Bool) {
        isStrict = strict
        model?.isStrict = strict
    }

    func hide() {
        closePanel()
    }

    // MARK: - Private

    private func closePanel() {
        hideWorkItem?.cancel()
        hideWorkItem = nil
        removeKeyMonitor()
        panel?.orderOut(nil)
        panel = nil
        model = nil
        isVisible = false
        isResting = false
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, event.keyCode == 53 else { return event }
            // Only consume Esc when this card has keyboard focus (the user clicked it), and
            // ignore it for the first 1.5 s so a reflexive Esc can't instantly skip a break.
            // A non-activating panel becomes key without NSApp becoming active, so don't test that.
            guard panel.isKeyWindow else { return event }
            if Date().timeIntervalSince(self.shownAt) < 1.5 { return nil }
            if self.isStrict || !self.isResting { return nil }
            self.onSkip?()
            return nil
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}
