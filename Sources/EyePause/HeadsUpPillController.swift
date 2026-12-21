import AppKit
import Combine
import SwiftUI

final class HeadsUpModel: ObservableObject {
    @Published var seconds: Int
    @Published var snoozeAvailable: Bool
    @Published var snoozeLabel: String
    @Published var restSeconds: Int
    let onStartNow: () -> Void
    let onSnooze: () -> Void

    init(
        seconds: Int,
        snoozeAvailable: Bool,
        snoozeLabel: String,
        restSeconds: Int,
        onStartNow: @escaping () -> Void,
        onSnooze: @escaping () -> Void
    ) {
        self.seconds = seconds
        self.snoozeAvailable = snoozeAvailable
        self.snoozeLabel = snoozeLabel
        self.restSeconds = restSeconds
        self.onStartNow = onStartNow
        self.onSnooze = onSnooze
    }
}

struct HeadsUpPillView: View {
    @ObservedObject var model: HeadsUpModel

    private let mint = Color(red: 0.55, green: 0.91, blue: 0.80)
    private let cream = Color(red: 0.96, green: 0.95, blue: 0.91)

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                Circle()
                    .fill(mint.opacity(0.16))
                    .frame(width: 34, height: 34)
                Image(systemName: "eye")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(mint)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Break in \(max(0, model.seconds))s")
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(cream)
                    .monospacedDigit()
                Text(model.restSeconds >= 60
                     ? "Long break: look far for \(durationText(model.restSeconds))"
                     : "Look 20 feet away for \(durationText(model.restSeconds))")
                    .font(.system(size: 11.5, weight: .regular, design: .rounded))
                    .foregroundStyle(cream.opacity(0.6))
            }

            Spacer(minLength: 6)

            Button(action: model.onStartNow) {
                Text("Now")
                    .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color(red: 0.04, green: 0.12, blue: 0.12))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 7)
                    .background(Capsule().fill(mint))
            }
            .buttonStyle(.plain)

            if model.snoozeAvailable {
                Button(action: model.onSnooze) {
                    Text("Snooze \(model.snoozeLabel)")
                        .font(.system(size: 12.5, weight: .medium, design: .rounded))
                        .foregroundStyle(cream.opacity(0.82))
                        .padding(.horizontal, 11)
                        .padding(.vertical, 7)
                        .background(Capsule().fill(Color.white.opacity(0.07)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 14)
        .frame(width: 430, height: 62)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(red: 0.07, green: 0.14, blue: 0.155).opacity(0.97))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
        )
    }

    private func durationText(_ seconds: Int) -> String {
        if seconds >= 60, seconds % 60 == 0 {
            return "\(seconds / 60) min"
        }
        return "\(seconds)s"
    }
}

final class HeadsUpPillController {
    private var panel: FloatingPanel?
    private var model: HeadsUpModel?
    private(set) var isVisible = false

    func show(
        seconds: Int,
        snoozeAvailable: Bool,
        snoozeLabel: String,
        restSeconds: Int,
        onStartNow: @escaping () -> Void,
        onSnooze: @escaping () -> Void
    ) {
        guard let screen = PanelSupport.activeScreen() else { return }
        if let model, let panel {
            model.seconds = seconds
            model.snoozeAvailable = snoozeAvailable
            model.snoozeLabel = snoozeLabel
            model.restSeconds = restSeconds
            PanelSupport.placeTopRight(panel, width: 430, height: 62, on: screen)
            panel.orderFrontRegardless()
            isVisible = true
            return
        }

        let model = HeadsUpModel(
            seconds: seconds,
            snoozeAvailable: snoozeAvailable,
            snoozeLabel: snoozeLabel,
            restSeconds: restSeconds,
            onStartNow: onStartNow,
            onSnooze: onSnooze
        )
        self.model = model

        let size = NSSize(width: 430, height: 62)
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
            rootView: HeadsUpPillView(model: model).environment(\.colorScheme, .dark)
        )
        hosting.frame = NSRect(origin: .zero, size: size)
        panel.contentView = hosting
        PanelSupport.placeTopRight(panel, width: 430, height: 62, on: screen)
        self.panel = panel
        // Don't activate or steal keyboard focus; the pill's buttons accept first mouse.
        panel.orderFrontRegardless()
        isVisible = true
    }

    func update(seconds: Int, snoozeAvailable: Bool, restSeconds: Int, snoozeLabel: String) {
        model?.seconds = seconds
        model?.snoozeAvailable = snoozeAvailable
        model?.restSeconds = restSeconds
        model?.snoozeLabel = snoozeLabel
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        model = nil
        isVisible = false
    }
}
