import AppKit
import SwiftUI

struct WelcomeView: View {
    let onTakeBreak: () -> Void
    let onDismiss: () -> Void

    private let mint = Color(red: 0.55, green: 0.91, blue: 0.80)
    private let cream = Color(red: 0.96, green: 0.95, blue: 0.91)

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 11) {
                ZStack {
                    Circle()
                        .fill(mint.opacity(0.16))
                        .frame(width: 38, height: 38)
                    Image(systemName: "eye")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(mint)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("\(AppInfo.displayName) is running")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                        .foregroundStyle(cream)
                    Text("20-20-20, without the nagging")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(cream.opacity(0.55))
                }
                Spacer(minLength: 0)
            }

            Text("Every 20 minutes of screen time, a small card asks you to look 20 feet away for 20 seconds. It holds during mic/camera calls and when fullscreen video or a presentation is playing. Sounds, timings and long breaks live in Settings. Sharing a screen without a call? Pause from the eye menu first.")
                .font(.system(size: 12.5, weight: .regular, design: .rounded))
                .foregroundStyle(cream.opacity(0.78))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            Spacer(minLength: 8)

            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(action: onDismiss) {
                    Text("Got it")
                        .font(.system(size: 13, weight: .medium, design: .rounded))
                        .foregroundStyle(cream.opacity(0.82))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 8)
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                }
                .buttonStyle(.plain)

                Button(action: onTakeBreak) {
                    Text("Take a 20s break")
                        .font(.system(size: 13, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color(red: 0.04, green: 0.12, blue: 0.12))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(mint))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(22)
        .frame(width: 420, height: 244, alignment: .topLeading)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.075, green: 0.155, blue: 0.17),
                            Color(red: 0.035, green: 0.075, blue: 0.09),
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        )
    }
}

final class WelcomeController {
    private var panel: FloatingPanel?

    var isVisible: Bool { panel != nil }

    func show(onTakeBreak: @escaping () -> Void, onDismiss: @escaping () -> Void) {
        hide()
        guard let screen = PanelSupport.activeScreen() else { return }
        let size = NSSize(width: 420, height: 244)
        let panel = FloatingPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .utilityWindow
        panel.sharingType = .none
        // Set last: NSPanel.isFloatingPanel resets the window level to .floating.
        panel.level = .screenSaver

        let hosting = FirstMouseHostingView(
            rootView: WelcomeView(onTakeBreak: onTakeBreak, onDismiss: onDismiss)
                .environment(\.colorScheme, .dark)
        )
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting
        PanelSupport.placeTopRight(panel, width: 420, height: 244, on: screen)
        self.panel = panel
        panel.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
    }
}
