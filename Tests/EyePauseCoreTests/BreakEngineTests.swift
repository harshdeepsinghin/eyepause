import Foundation
import Testing
@testable import EyePauseCore

@Suite struct BreakEngineTests {
    private let base = Date(timeIntervalSince1970: 1_000_000)
    private let active = TickContext(idleSeconds: 0, isLocked: false, isSuppressed: false, isPaused: false)

    private func makeEngine(
        interval: TimeInterval = 20,
        rest: TimeInterval = 3,
        headsUp: TimeInterval = 5,
        snooze: TimeInterval = 12,
        idleReset: TimeInterval = 300
    ) -> BreakEngine {
        BreakEngine(config: BreakConfig(
            interval: interval,
            restDuration: rest,
            headsUp: headsUp,
            snooze: snooze,
            idleReset: idleReset
        ))
    }

    /// Ticks once per second from `start` for `seconds` seconds, returning events.
    @discardableResult
    private func run(_ engine: BreakEngine, from start: TimeInterval, seconds: Int, context: TickContext? = nil) -> [BreakEvent] {
        var events: [BreakEvent] = []
        for i in 0...seconds {
            let t = base.addingTimeInterval(start + TimeInterval(i))
            events += engine.tick(now: t, context: context ?? active)
        }
        return events
    }

    private func approx(_ a: Double, _ b: Double, _ tolerance: Double = 0.01) -> Bool {
        abs(a - b) <= tolerance
    }

    @Test func countsActiveTimeThenHeadsUpThenBreak() {
        let engine = makeEngine()
        var events: [BreakEvent] = []
        for i in 0...15 {
            events += engine.tick(now: base.addingTimeInterval(TimeInterval(i)), context: active)
        }
        #expect(engine.phase == .headsUp)
        #expect(events.contains(.headsUpStarted))
        #expect(approx(engine.remainingToBreak, 5))

        events = []
        for i in 16...20 {
            events += engine.tick(now: base.addingTimeInterval(TimeInterval(i)), context: active)
        }
        #expect(engine.phase == .inBreak)
        #expect(events.contains(.breakStarted))
        #expect(approx(engine.restRemaining, 3))

        events = []
        for i in 21...23 {
            events += engine.tick(now: base.addingTimeInterval(TimeInterval(i)), context: active)
        }
        #expect(engine.phase == .counting)
        #expect(events.contains(.breakCompleted))
        #expect(approx(engine.elapsed, 0))
    }

    @Test func naturalIdleResetsWithoutCountingCompletedBreak() {
        let engine = makeEngine()
        run(engine, from: 0, seconds: 10)
        #expect(approx(engine.elapsed, 10, 0.1))
        let events = engine.tick(now: base.addingTimeInterval(11), context: TickContext(idleSeconds: 300))
        #expect(events.contains(.naturalBreak))
        #expect(engine.elapsed == 0)
        #expect(engine.phase == .counting)
    }

    @Test func briefIdleKeepsCountingAndDoesNotWipeProgress() {
        let engine = makeEngine()
        run(engine, from: 0, seconds: 10)
        #expect(approx(engine.elapsed, 10, 0.1))
        // A minute without input is reading/thinking, still screen time: keep counting, never reset.
        let reading = engine.tick(now: base.addingTimeInterval(11), context: TickContext(idleSeconds: 60))
        #expect(reading.isEmpty)
        #expect(approx(engine.elapsed, 11, 0.1))
        #expect(engine.phase == .counting)

        // Still under the away threshold at 2 minutes: still counting.
        let stillIdle = engine.tick(now: base.addingTimeInterval(12), context: TickContext(idleSeconds: 120))
        #expect(stillIdle.isEmpty)
        #expect(approx(engine.elapsed, 12, 0.1))
    }

    @Test func longIdleWithAudioPlayingDoesNotReset() {
        // Watching/listening keeps the countdown alive even with no keyboard or mouse input.
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        run(engine, from: 0, seconds: 5)
        var events: [BreakEvent] = []
        for i in 6...20 {
            events += engine.tick(
                now: base.addingTimeInterval(TimeInterval(i)),
                context: TickContext(idleSeconds: 300 + TimeInterval(i), isAudioPlaying: true)
            )
        }
        #expect(events.contains(.breakStarted))
        #expect(engine.phase == .inBreak)
        #expect(!events.contains(.naturalBreak))
    }

    @Test func headsUpContinuesThroughBriefIdle() {
        let engine = makeEngine(interval: 20, headsUp: 5, idleReset: 300)
        run(engine, from: 0, seconds: 15)
        #expect(engine.phase == .headsUp)
        var events: [BreakEvent] = []
        for i in 16...20 {
            let idle = TimeInterval(60 + (i - 16))
            events += engine.tick(now: base.addingTimeInterval(TimeInterval(i)), context: TickContext(idleSeconds: idle))
        }
        #expect(events.contains(.breakStarted))
        #expect(engine.phase == .inBreak)
    }

    @Test func longIdleDuringHeadsUpCancelsAndResets() {
        let engine = makeEngine(interval: 20, headsUp: 5, idleReset: 300)
        run(engine, from: 0, seconds: 15)
        #expect(engine.phase == .headsUp)
        let events = engine.tick(now: base.addingTimeInterval(16), context: TickContext(idleSeconds: 300))
        #expect(events.contains(.headsUpEnded))
        #expect(events.contains(.naturalBreak))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    @Test func shortLockPausesAndLongLockResetsOnce() {
        let engine = makeEngine()
        run(engine, from: 0, seconds: 10)
        let locked = TickContext(idleSeconds: 0, isLocked: true)
        // A short lock freezes progress instead of resetting it.
        let short = engine.tick(now: base.addingTimeInterval(11), context: locked)
        #expect(short.isEmpty)
        #expect(approx(engine.elapsed, 10, 0.1))
        #expect(engine.phase == .counting)

        // Locked continuously for the reset threshold: natural break once, then silence.
        let events = run(engine, from: 11, seconds: 305, context: locked)
        #expect(events.filter { $0 == .naturalBreak }.count == 1)
        #expect(engine.elapsed == 0)
        #expect(engine.phase == .counting)
    }

    @Test func suppressionHoldsAtThresholdAndQueues() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        let suppressed = TickContext(idleSeconds: 0, isLocked: false, isSuppressed: true, isPaused: false)
        let events = run(engine, from: 0, seconds: 60, context: suppressed)
        #expect(engine.phase == .queued)
        #expect(events.contains(.queued))
        #expect(!events.contains(.breakStarted))
        #expect(approx(engine.elapsed, 15))

        let clear = engine.tick(now: base.addingTimeInterval(61), context: active)
        #expect(clear.contains(.headsUpStarted))
        #expect(engine.phase == .headsUp)
        var later: [BreakEvent] = []
        for i in 62...66 {
            later += engine.tick(now: base.addingTimeInterval(TimeInterval(i)), context: active)
        }
        #expect(later.contains(.breakStarted))
        #expect(engine.phase == .inBreak)
    }

    @Test func suppressionMidHeadsUpHidesAndRequeues() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        run(engine, from: 0, seconds: 15)
        #expect(engine.phase == .headsUp)

        let suppressed = TickContext(idleSeconds: 0, isLocked: false, isSuppressed: true, isPaused: false)
        let events = engine.tick(now: base.addingTimeInterval(16), context: suppressed)
        #expect(events.contains(.headsUpEnded))
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))

        let clear = engine.tick(now: base.addingTimeInterval(17), context: active)
        #expect(clear.contains(.headsUpStarted))
    }

    @Test func snoozeOnlyOncePerCycleAndResetsOnCompletion() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        run(engine, from: 0, seconds: 15)
        #expect(engine.phase == .headsUp)

        let first = engine.snooze(now: base.addingTimeInterval(16))
        #expect(first.contains(.snoozed))
        #expect(engine.snoozeUsed)
        #expect(engine.phase == .counting)
        #expect(approx(engine.remainingToBreak, 12))

        let second = engine.snooze(now: base.addingTimeInterval(17))
        #expect(second.isEmpty)
        #expect(approx(engine.remainingToBreak, 12))

        let events = run(engine, from: 16, seconds: 12)
        #expect(events.contains(.breakStarted))
        #expect(engine.phase == .inBreak)

        run(engine, from: 28, seconds: 3)
        #expect(engine.phase == .counting)
        #expect(!engine.snoozeUsed)
    }

    @Test func skipEndsBreakWithoutCompletion() {
        let engine = makeEngine(interval: 20, rest: 3)
        run(engine, from: 0, seconds: 20)
        #expect(engine.phase == .inBreak)
        let events = engine.skip(now: base.addingTimeInterval(21))
        #expect(events.contains(.breakSkipped))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(!engine.snoozeUsed)
    }

    @Test func pauseFreezesWithoutJumpOnResume() {
        let engine = makeEngine()
        run(engine, from: 0, seconds: 5)
        let before = engine.elapsed
        let paused = TickContext(idleSeconds: 0, isLocked: false, isSuppressed: false, isPaused: true)
        run(engine, from: 6, seconds: 30, context: paused)
        #expect(approx(engine.elapsed, before))

        let events = engine.tick(now: base.addingTimeInterval(37), context: active)
        #expect(events.isEmpty)
        #expect(approx(engine.elapsed, before + 1, 0.1))
    }

    @Test func idleDuringBreakDoesNotAbortOrPrematurelyFinish() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        run(engine, from: 0, seconds: 20)
        #expect(engine.phase == .inBreak)

        let events = engine.tick(now: base.addingTimeInterval(21), context: TickContext(idleSeconds: 0))
        #expect(events.isEmpty)
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 2))

        let idleLong = TickContext(idleSeconds: 999)
        let more = engine.tick(now: base.addingTimeInterval(22), context: idleLong)
        #expect(more.isEmpty)
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 1))

        let finished = engine.tick(now: base.addingTimeInterval(23), context: idleLong)
        #expect(finished.contains(.breakCompleted))
        #expect(engine.phase == .counting)
    }

    @Test func lockDuringBreakCancelsWithoutCountingCompletion() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        run(engine, from: 0, seconds: 20)
        #expect(engine.phase == .inBreak)

        let events = engine.tick(now: base.addingTimeInterval(21), context: TickContext(idleSeconds: 0, isLocked: true))
        #expect(events.contains(.naturalBreak))
        #expect(!events.contains(.breakCompleted))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)

        let after = engine.tick(now: base.addingTimeInterval(22), context: active)
        #expect(after.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 1, 0.1))
    }

    @Test func deltaClampAfterSleep() {
        let engine = makeEngine(interval: 100, headsUp: 10)
        run(engine, from: 0, seconds: 5)
        let before = engine.elapsed
        engine.tick(now: base.addingTimeInterval(3605), context: active)
        #expect(approx(engine.elapsed, before + 2))
        #expect(engine.phase != .inBreak)
    }

    @Test func startBreakNowWorksEvenWhenSuppressed() {
        let engine = makeEngine(interval: 20, rest: 3)
        let events = engine.startBreakNow(now: base)
        #expect(events.contains(.breakStarted))
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 3))
        #expect(engine.startBreakNow(now: base).isEmpty)
    }

    @Test func changingIntervalClampsElapsed() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        run(engine, from: 0, seconds: 10)
        #expect(approx(engine.elapsed, 10, 0.1))
        engine.config.interval = 5
        #expect(engine.elapsed == 5)
        let events = engine.tick(now: base.addingTimeInterval(11), context: active)
        #expect(events.contains(.breakStarted))
    }

    @Test func snoozeUnavailableOutsideDueWindow() {
        let engine = makeEngine(interval: 100, headsUp: 10, snooze: 12)
        run(engine, from: 0, seconds: 5)
        #expect(engine.snooze(now: base.addingTimeInterval(6)).isEmpty)
        #expect(!engine.snoozeUsed)
    }

    @Test func longBreakEveryThirdCompletedCycle() {
        let engine = BreakEngine(config: BreakConfig(
            interval: 20, restDuration: 3, headsUp: 5, snooze: 12,
            idleReset: 300, longBreakEvery: 3, longBreakDuration: 10
        ))
        var t = 0.0
        func advance(_ seconds: Int) {
            for _ in 0..<seconds {
                t += 1
                engine.tick(now: base.addingTimeInterval(t), context: active)
            }
        }

        engine.tick(now: base, context: active)
        // Cycle 1: short break.
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(!engine.currentBreakIsLong)
        #expect(engine.currentBreakDuration == 3)
        advance(3)
        #expect(engine.phase == .counting)
        #expect(engine.cyclesSinceLongBreak == 1)

        // Cycle 2: short break.
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(!engine.currentBreakIsLong)
        advance(3)
        #expect(engine.cyclesSinceLongBreak == 2)

        // Cycle 3: long break.
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(engine.currentBreakIsLong)
        #expect(engine.currentBreakDuration == 10)
        #expect(engine.restRemaining == 10)
        advance(9)
        #expect(engine.phase == .inBreak)
        advance(1)
        #expect(engine.phase == .counting)
        #expect(engine.cyclesSinceLongBreak == 0)

        // Cycle 4 is short again.
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(!engine.currentBreakIsLong)
    }

    @Test func skippingALongBreakResetsTheCadence() {
        let engine = BreakEngine(config: BreakConfig(
            interval: 20, restDuration: 3, headsUp: 5, snooze: 12,
            idleReset: 300, longBreakEvery: 2, longBreakDuration: 10
        ))
        var t = 0.0
        func advance(_ seconds: Int) {
            for _ in 0..<seconds {
                t += 1
                engine.tick(now: base.addingTimeInterval(t), context: active)
            }
        }
        engine.tick(now: base, context: active)
        advance(20)
        #expect(engine.skip(now: base.addingTimeInterval(t)) == [.breakSkipped])
        #expect(engine.cyclesSinceLongBreak == 1)
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(engine.currentBreakIsLong)
        #expect(engine.skip(now: base.addingTimeInterval(t)) == [.breakSkipped])
        #expect(engine.cyclesSinceLongBreak == 0)
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(!engine.currentBreakIsLong)
    }

    @Test func snoozingALongBreakStillDeliversALongBreak() {
        let engine = BreakEngine(config: BreakConfig(
            interval: 20, restDuration: 3, headsUp: 5, snooze: 12,
            idleReset: 300, longBreakEvery: 1, longBreakDuration: 10
        ))
        var t = 0.0
        func advance(_ seconds: Int) {
            for _ in 0..<seconds {
                t += 1
                engine.tick(now: base.addingTimeInterval(t), context: active)
            }
        }
        engine.tick(now: base, context: active)
        advance(20)
        #expect(engine.phase == .inBreak)
        #expect(engine.currentBreakIsLong)
        #expect(engine.snooze(now: base.addingTimeInterval(t)) == [.snoozed])
        #expect(engine.phase == .counting)
        advance(12)
        #expect(engine.phase == .inBreak)
        #expect(engine.currentBreakIsLong)
        #expect(engine.restRemaining == 10)
        advance(10)
        #expect(engine.phase == .counting)
    }
}
