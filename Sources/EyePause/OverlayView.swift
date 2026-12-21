import Combine
import SwiftUI

final class OverlayModel: ObservableObject {
    enum Mode {
        case resting
        case completed
    }

    @Published var mode: Mode = .resting
    @Published var isStrict: Bool
    let total: TimeInterval
    let startedAt: Date
    let snoozeAvailable: Bool
    let snoozeLabel: String
    let tip: String
    let isLongBreak: Bool
    let onSkip: () -> Void
    let onSnooze: () -> Void

    init(
        total: TimeInterval,
        startedAt: Date,
        isStrict: Bool,
        snoozeAvailable: Bool,
        snoozeLabel: String,
        tip: String,
        isLongBreak: Bool = false,
        onSkip: @escaping () -> Void,
        onSnooze: @escaping () -> Void
    ) {
        self.total = total
        self.startedAt = startedAt
        self.isStrict = isStrict
        self.snoozeAvailable = snoozeAvailable
        self.snoozeLabel = snoozeLabel
        self.tip = tip
        self.isLongBreak = isLongBreak
        self.onSkip = onSkip
        self.onSnooze = onSnooze
    }
}

struct BreakOverlayView: View {
    @ObservedObject var model: OverlayModel

    private let mint = Color(red: 0.55, green: 0.91, blue: 0.80)
    private let cream = Color(red: 0.96, green: 0.95, blue: 0.91)

    var body: some View {
        TimelineView(.periodic(from: model.startedAt, by: 1.0 / 15.0)) { context in
            card(now: context.date)
        }
    }

    private func remaining(_ now: Date) -> TimeInterval {
        if model.mode == .completed { return 0 }
        return max(0, model.startedAt.addingTimeInterval(model.total).timeIntervalSince(now))
    }

    private func ringProgress(_ now: Date) -> CGFloat {
        if model.mode == .completed { return 1 }
        return CGFloat(max(0, min(1, remaining(now) / model.total)))
    }

    private func secondsLeft(_ now: Date) -> Int {
        Int(ceil(remaining(now)))
    }

    private func card(now: Date) -> some View {
        ZStack {
            background

            VStack(spacing: 0) {
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.09), lineWidth: 7)
                    Circle()
                        .trim(from: 0, to: ringProgress(now))
                        .stroke(
                            LinearGradient(
                                colors: [mint, Color(red: 0.45, green: 0.78, blue: 0.95)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            ),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.easeInOut(duration: 0.25), value: ringProgress(now))

                    if model.mode == .completed {
                        Image(systemName: "checkmark")
                            .font(.system(size: 40, weight: .semibold, design: .rounded))
                            .foregroundStyle(mint)
                            .transition(.scale(scale: 0.7).combined(with: .opacity))
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 2) {
                            Text("\(secondsLeft(now))")
                                .font(.system(size: 46, weight: .medium, design: .rounded))
                                .monospacedDigit()
                            Text("s")
                                .font(.system(size: 17, weight: .medium, design: .rounded))
                                .opacity(0.55)
                        }
                        .foregroundStyle(cream)
                    }
                }
                .frame(width: 122, height: 122)
                .padding(.top, 2)

                Text(titleText)
                    .font(.system(size: model.isLongBreak ? 24 : 26, weight: .semibold, design: .rounded))
                    .foregroundStyle(cream)
                    .padding(.top, 16)

                Text(subtitleText)
                    .font(.system(size: 13.5, weight: .regular, design: .rounded))
                    .foregroundStyle(cream.opacity(0.68))
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .frame(width: 340, height: 38, alignment: .top)
                    .padding(.top, 6)

                Spacer(minLength: 0)

                controls
                    .padding(.bottom, 22)
            }
            .padding(.top, 26)
        }
        .frame(width: 440, height: 320)
    }

    private var titleText: String {
        if model.mode == .completed { return "Eyes rested" }
        return model.isLongBreak ? "Long break — step away" : "Look 20 feet away"
    }

    private var subtitleText: String {
        if model.mode == .completed {
            return model.isLongBreak ? "Break's over — welcome back." : "Nice work — back to it."
        }
        return model.tip
    }

    private var background: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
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
            Circle()
                .fill(
                    RadialGradient(
                        colors: [mint.opacity(0.20), .clear],
                        center: .center,
                        startRadius: 0,
                        endRadius: 170
                    )
                )
                .frame(width: 340, height: 340)
                .blur(radius: 26)
                .offset(y: -75)
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
        }
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    @ViewBuilder
    private var controls: some View {
        if model.mode == .resting {
            if model.isStrict {
                Label("Strict mode — no skipping", systemImage: "lock.fill")
                    .font(.system(size: 12.5, weight: .medium, design: .rounded))
                    .foregroundStyle(cream.opacity(0.62))
            } else {
                HStack(spacing: 10) {
                    if model.snoozeAvailable {
                        Button(action: model.onSnooze) {
                            Text("Snooze \(model.snoozeLabel)")
                                .font(.system(size: 13, weight: .medium, design: .rounded))
                                .foregroundStyle(cream.opacity(0.9))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(Color.white.opacity(0.08)))
                                .overlay(
                                    Capsule().strokeBorder(Color.white.opacity(0.09), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("Snooze used this cycle")
                            .font(.system(size: 12.5, weight: .medium, design: .rounded))
                            .foregroundStyle(cream.opacity(0.58))
                            .padding(.horizontal, 6)
                    }

                    Button(action: model.onSkip) {
                        Text("Skip")
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(cream.opacity(0.8))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 8)
                            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 1))
                    }
                    .buttonStyle(.plain)
                    .help("Skip this break (click the card, then Esc also works)")
                }
            }
        } else {
            Color.clear.frame(height: 34)
        }
    }
}
