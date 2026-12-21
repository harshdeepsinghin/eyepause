import Foundation

public struct BreakConfig: Equatable {
    public var interval: TimeInterval
    public var restDuration: TimeInterval
    public var headsUp: TimeInterval
    public var snooze: TimeInterval
    /// Away/locked for this long counts as a natural break and resets the cycle (when no
    /// audio is playing, since watching a video is still screen time, not an eye rest).
    public var idleReset: TimeInterval
    /// Number of regular cycles before a longer break; 0 disables long breaks.
    public var longBreakEvery: Int
    public var longBreakDuration: TimeInterval

    public init(
        interval: TimeInterval = 20 * 60,
        restDuration: TimeInterval = 20,
        headsUp: TimeInterval = 10,
        snooze: TimeInterval = 2 * 60,
        idleReset: TimeInterval = 5 * 60,
        longBreakEvery: Int = 0,
        longBreakDuration: TimeInterval = 5 * 60
    ) {
        self.interval = interval
        self.restDuration = restDuration
        self.headsUp = headsUp
        self.snooze = snooze
        self.idleReset = idleReset
        self.longBreakEvery = longBreakEvery
        self.longBreakDuration = longBreakDuration
    }
}

public enum BreakPhase: Equatable {
    case counting
    case headsUp
    case queued
    case inBreak
}

public enum BreakEvent: Equatable {
    case headsUpStarted
    case headsUpEnded
    case queued
    case breakStarted
    case breakCompleted
    case breakSkipped
    case naturalBreak
    case snoozed
}

public struct TickContext: Equatable {
    public var idleSeconds: TimeInterval
    public var isLocked: Bool
    public var isSuppressed: Bool
    public var isPaused: Bool
    /// Audio is playing on the Mac (video, music, a call). Long stretches without input while
    /// audio plays are watching/listening, not an away-from-the-screen break, so don't reset.
    public var isAudioPlaying: Bool

    public init(
        idleSeconds: TimeInterval = 0,
        isLocked: Bool = false,
        isSuppressed: Bool = false,
        isPaused: Bool = false,
        isAudioPlaying: Bool = false
    ) {
        self.idleSeconds = idleSeconds
        self.isLocked = isLocked
        self.isSuppressed = isSuppressed
        self.isPaused = isPaused
        self.isAudioPlaying = isAudioPlaying
    }
}

/// Pure break state machine. Time is injected via `tick(now:context:)` so it can be unit-tested
/// without timers or AppKit.
public final class BreakEngine {
    public var config: BreakConfig {
        didSet {
            if phase != .inBreak {
                elapsed = min(elapsed, config.interval)
            }
        }
    }

    public private(set) var phase: BreakPhase = .counting
    public private(set) var elapsed: TimeInterval = 0
    public private(set) var restRemaining: TimeInterval = 0
    public private(set) var snoozeUsed = false
    public private(set) var cyclesSinceLongBreak = 0
    public private(set) var currentBreakIsLong = false
    public private(set) var currentBreakDuration: TimeInterval = 0

    private var breakEndsAt: Date?
    private var lastTick: Date?
    private let maxTickDelta: TimeInterval
    private var lockedSeconds: TimeInterval = 0
    private var lockedResetReported = false

    public init(config: BreakConfig = BreakConfig(), maxTickDelta: TimeInterval = 2.0) {
        self.config = config
        self.maxTickDelta = maxTickDelta
    }

    /// Seconds until the next break; zero while resting or when the break is already due/queued.
    public var remainingToBreak: TimeInterval {
        if phase == .inBreak || phase == .queued { return 0 }
        return max(0, config.interval - elapsed)
    }

    public var isSnoozeAvailable: Bool { !snoozeUsed }

    /// Whether the next break (or the break now showing) is a long break.
    public var upcomingBreakIsLong: Bool {
        if phase == .inBreak { return currentBreakIsLong }
        return config.longBreakEvery > 0 && cyclesSinceLongBreak + 1 >= config.longBreakEvery
    }

    /// Length of the next break (or the one currently showing).
    public var upcomingBreakDuration: TimeInterval {
        if phase == .inBreak { return currentBreakDuration }
        return upcomingBreakIsLong ? config.longBreakDuration : config.restDuration
    }

    @discardableResult
    public func tick(now: Date, context: TickContext) -> [BreakEvent] {
        var events: [BreakEvent] = []
        let previousTick = lastTick
        // Never let a backwards wall-clock step rewind the delta baseline; otherwise time
        // counted before the step gets counted a second time.
        if let previousTick, now > previousTick {
            lastTick = now
        } else if previousTick == nil {
            lastTick = now
        }

        var delta: TimeInterval = 0
        if let previousTick, now > previousTick {
            delta = min(now.timeIntervalSince(previousTick), maxTickDelta)
        }

        if phase == .inBreak {
            // Losing the display (lock/sleep) during the card cancels the break without
            // recording a completion; the card must not sit over the lock screen.
            if context.isLocked {
                resetAsNaturalBreak(events: &events)
                lockedSeconds = 0
                lockedResetReported = false
                return events
            }
            // Otherwise a break in progress is driven only by its own clock. Idle input while
            // the user silently looks away is expected and must not abort or finish it early.
            guard let end = breakEndsAt else {
                finishBreak(events: &events)
                return events
            }
            restRemaining = max(0, end.timeIntervalSince(now))
            if now >= end {
                finishBreak(events: &events)
            }
            return events
        }

        // Manually paused: freeze remaining time. lastTick was still advanced so resuming
        // never produces a time jump.
        if context.isPaused {
            return events
        }

        // Screen locked: pause the countdown; only a genuinely long absence resets the cycle.
        if context.isLocked {
            lockedSeconds += delta
            if phase == .headsUp {
                setPhase(.counting, events: &events)
            }
            if lockedSeconds >= config.idleReset, !lockedResetReported {
                resetAsNaturalBreak(events: &events)
                lockedResetReported = true
            }
            return events
        } else {
            lockedSeconds = 0
            lockedResetReported = false
        }

        // Away/long idle counts as a natural break: the user already rested their eyes.
        // While audio plays, the Mac is likely being watched/listened to, so keep counting
        // and let the normal reminder interrupt instead of silently wiping progress.
        if context.idleSeconds >= config.idleReset, !context.isAudioPlaying {
            resetAsNaturalBreak(events: &events)
            return events
        }

        // Reading, thinking or watching with no input is still screen time: keep counting.
        elapsed = min(config.interval, elapsed + delta)

        // In a call / fullscreen media: hold the timer at the heads-up threshold. Once the
        // context clears, the normal 10-second heads-up runs and then the break fires.
        if context.isSuppressed {
            let threshold = max(0, config.interval - config.headsUp)
            if elapsed > threshold { elapsed = threshold }
            if elapsed >= threshold {
                if phase != .queued {
                    setPhase(.queued, events: &events)
                    events.append(.queued)
                }
            } else if phase != .counting {
                setPhase(.counting, events: &events)
            }
            return events
        }

        if elapsed >= config.interval {
            beginBreak(now: now, events: &events)
        } else if elapsed >= config.interval - config.headsUp {
            if phase != .headsUp {
                setPhase(.headsUp, events: &events)
                events.append(.headsUpStarted)
            }
        } else if phase != .counting {
            setPhase(.counting, events: &events)
        }

        return events
    }

    @discardableResult
    public func startBreakNow(now: Date) -> [BreakEvent] {
        guard phase != .inBreak else { return [] }
        var events: [BreakEvent] = []
        elapsed = config.interval
        beginBreak(now: now, events: &events)
        lastTick = now
        return events
    }

    @discardableResult
    public func snooze(now: Date) -> [BreakEvent] {
        guard !snoozeUsed else { return [] }
        let dueOrUpcoming = phase == .headsUp || phase == .inBreak || phase == .queued
            || elapsed >= config.interval - config.headsUp
        guard dueOrUpcoming else { return [] }

        var events: [BreakEvent] = []
        breakEndsAt = nil
        restRemaining = 0
        currentBreakIsLong = false
        snoozeUsed = true
        elapsed = max(0, config.interval - max(0, config.snooze))
        setPhase(.counting, events: &events)
        lastTick = now
        events.append(.snoozed)
        return events
    }

    @discardableResult
    public func skip(now: Date) -> [BreakEvent] {
        guard phase == .inBreak else { return [] }
        var events: [BreakEvent] = []
        advanceLongBreakCadence()
        breakEndsAt = nil
        restRemaining = 0
        currentBreakIsLong = false
        elapsed = 0
        snoozeUsed = false
        setPhase(.counting, events: &events)
        lastTick = now
        events.append(.breakSkipped)
        return events
    }

    // MARK: - Private

    private func beginBreak(now: Date, events: inout [BreakEvent]) {
        elapsed = config.interval
        currentBreakIsLong = upcomingBreakIsLong
        currentBreakDuration = currentBreakIsLong ? config.longBreakDuration : config.restDuration
        breakEndsAt = now.addingTimeInterval(currentBreakDuration)
        restRemaining = currentBreakDuration
        setPhase(.inBreak, events: &events)
        events.append(.breakStarted)
    }

    private func finishBreak(events: inout [BreakEvent]) {
        advanceLongBreakCadence()
        breakEndsAt = nil
        restRemaining = 0
        currentBreakIsLong = false
        elapsed = 0
        snoozeUsed = false
        lockedSeconds = 0
        lockedResetReported = false
        setPhase(.counting, events: &events)
        events.append(.breakCompleted)
    }

    private func advanceLongBreakCadence() {
        if currentBreakIsLong {
            cyclesSinceLongBreak = 0
        } else {
            cyclesSinceLongBreak += 1
        }
    }

    private func resetAsNaturalBreak(events: inout [BreakEvent]) {
        let hadProgress = elapsed > 0 || snoozeUsed || phase != .counting
        breakEndsAt = nil
        restRemaining = 0
        elapsed = 0
        snoozeUsed = false
        setPhase(.counting, events: &events)
        if hadProgress {
            events.append(.naturalBreak)
        }
    }

    private func setPhase(_ newPhase: BreakPhase, events: inout [BreakEvent]) {
        guard phase != newPhase else { return }
        let old = phase
        phase = newPhase
        if old == .headsUp, newPhase != .headsUp {
            events.append(.headsUpEnded)
        }
    }
}
