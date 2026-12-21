import Testing
import Foundation
@testable import EyePauseCore

@Suite struct AdversarialTests {
    private let base = Date(timeIntervalSince1970: 1_000_000)
    private let active = TickContext()
    private let suppressed = TickContext(isSuppressed: true)
    private let locked = TickContext(isLocked: true)
    private let paused = TickContext(isPaused: true)

    private func makeEngine(
        interval: TimeInterval = 20,
        rest: TimeInterval = 3,
        headsUp: TimeInterval = 5,
        snooze: TimeInterval = 12,
        idleReset: TimeInterval = 300,
        maxTickDelta: TimeInterval = 2
    ) -> BreakEngine {
        BreakEngine(
            config: BreakConfig(
                interval: interval,
                restDuration: rest,
                headsUp: headsUp,
                snooze: snooze,
                idleReset: idleReset
            ),
            maxTickDelta: maxTickDelta
        )
    }

    private func at(_ seconds: TimeInterval) -> Date {
        base.addingTimeInterval(seconds)
    }

    @discardableResult
    private func tickSeconds(
        _ engine: BreakEngine,
        from start: Int,
        through end: Int,
        context: TickContext? = nil
    ) -> [BreakEvent] {
        var events: [BreakEvent] = []
        for second in start...end {
            events += engine.tick(now: at(TimeInterval(second)), context: context ?? active)
        }
        return events
    }

    private func approx(_ a: Double, _ b: Double, _ tolerance: Double = 0.001) -> Bool {
        abs(a - b) <= tolerance
    }

    // MARK: - Rapid / irregular ticks and clock

    @Test func zeroDeltaTicksDoNotAdvanceElapsed() {
        let engine = makeEngine()
        for _ in 0..<5 {
            let events = engine.tick(now: base, context: active)
            #expect(events.isEmpty)
        }
        #expect(engine.elapsed == 0)
        #expect(engine.phase == .counting)
        #expect(engine.remainingToBreak == 20)
    }

    @Test func nonUniformDeltasAccumulateWithinClamp() {
        let engine = makeEngine(interval: 100, headsUp: 10)
        engine.tick(now: at(0), context: active)
        engine.tick(now: at(0.05), context: active)
        #expect(approx(engine.elapsed, 0.05, 1e-5))
        engine.tick(now: at(0.10), context: active)
        #expect(approx(engine.elapsed, 0.10, 1e-5))
        engine.tick(now: at(2.10), context: active)
        #expect(approx(engine.elapsed, 2.10, 1e-5))
        engine.tick(now: at(12.10), context: active)
        #expect(approx(engine.elapsed, 4.10, 1e-5))
        engine.tick(now: at(12.15), context: active)
        #expect(approx(engine.elapsed, 4.15, 1e-5))
        #expect(engine.phase == .counting)
    }

    @Test func largeGapsAreClampedOnEveryTick() {
        let engine = makeEngine(interval: 100, headsUp: 10)
        engine.tick(now: at(0), context: active)
        engine.tick(now: at(10), context: active)
        #expect(approx(engine.elapsed, 2))
        engine.tick(now: at(20), context: active)
        #expect(approx(engine.elapsed, 4))
        engine.tick(now: at(30), context: active)
        #expect(approx(engine.elapsed, 6))
        #expect(engine.phase == .counting)
    }

    @Test func zeroDeltaAtHeadsUpDoesNotDuplicateEvents() {
        let engine = makeEngine()
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let before = engine.remainingToBreak
        for _ in 0..<5 {
            #expect(engine.tick(now: at(15), context: active).isEmpty)
        }
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.remainingToBreak, before))
        #expect(approx(engine.remainingToBreak, 5))
    }

    // A backwards wall-clock step must not rewind the delta baseline and double-count time.
    @Test func backwardsClockDoesNotRewindLastTick() {
        let engine = makeEngine(interval: 100, headsUp: 10)
        engine.tick(now: at(0), context: active)
        engine.tick(now: at(10), context: active)
        #expect(approx(engine.elapsed, 2))
        let back = engine.tick(now: at(5), context: active)
        #expect(back.isEmpty)
        #expect(approx(engine.elapsed, 2))
        engine.tick(now: at(10.5), context: active)
        #expect(approx(engine.elapsed, 2.5))
        #expect(engine.phase == .counting)
    }

    @Test func fiftyMillisecondTicksFireBoundariesOnTime() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        engine.tick(now: base, context: active)
        for i in 1...300 {
            engine.tick(now: at(TimeInterval(i) * 0.05), context: active)
        }
        #expect(engine.phase == .headsUp)
        for i in 301...400 {
            engine.tick(now: at(TimeInterval(i) * 0.05), context: active)
        }
        #expect(engine.phase == .inBreak)
    }

    // MARK: - Config changes at each phase

    @Test func shorteningIntervalMidCountingEntersHeadsUpThenBreaks() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        tickSeconds(engine, from: 0, through: 8)
        #expect(approx(engine.elapsed, 8))
        engine.config.interval = 10
        #expect(approx(engine.elapsed, 8))
        #expect(engine.phase == .counting)
        let hu = engine.tick(now: at(9), context: active)
        #expect(hu == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.remainingToBreak, 1))
        let br = engine.tick(now: at(10), context: active)
        #expect(br == [.headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
    }

    @Test func lengtheningIntervalMidCountingExtendsCycle() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        tickSeconds(engine, from: 0, through: 10)
        #expect(approx(engine.remainingToBreak, 10))
        engine.config.interval = 30
        #expect(approx(engine.elapsed, 10))
        #expect(approx(engine.remainingToBreak, 20))
        #expect(engine.phase == .counting)
        let events = tickSeconds(engine, from: 11, through: 30)
        #expect(events.contains(.headsUpStarted))
        #expect(events.contains(.breakStarted))
        #expect(engine.phase == .inBreak)
    }

    @Test func shorteningIntervalMidHeadsUpClampsAndBreaksOnNextTick() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        engine.config.interval = 10
        #expect(approx(engine.elapsed, 10))
        // Phase transition is lazy until the next tick.
        #expect(engine.phase == .headsUp)
        #expect(engine.remainingToBreak == 0)
        let events = engine.tick(now: at(15), context: active)
        #expect(events == [.headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
    }

    @Test func lengtheningIntervalMidHeadsUpReturnsToCounting() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        engine.config.interval = 100
        let events = engine.tick(now: at(16), context: active)
        #expect(events == [.headsUpEnded])
        #expect(engine.phase == .counting)
        #expect(approx(engine.remainingToBreak, 84))
    }

    @Test func shorteningIntervalMidQueuedClampsToNewThreshold() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
        engine.config.interval = 10
        #expect(approx(engine.elapsed, 10))
        #expect(engine.phase == .queued)
        let stillQueued = engine.tick(now: at(16), context: suppressed)
        #expect(stillQueued.isEmpty)
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 5))
        let events = engine.tick(now: at(17), context: active)
        #expect(events == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 6))
        #expect(approx(engine.remainingToBreak, 4))
    }

    @Test func lengtheningIntervalMidQueuedReturnsToCountingThenRequeues() {
        let engine = makeEngine(interval: 20, headsUp: 5)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        engine.config.interval = 100
        #expect(approx(engine.elapsed, 15))
        let first = engine.tick(now: at(16), context: suppressed)
        #expect(first.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 16))
        var events: [BreakEvent] = []
        for k in 1...40 {
            events += engine.tick(now: at(16 + Double(k) * 2), context: suppressed)
        }
        #expect(events == [.queued])
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 95))
    }

    @Test func intervalChangeMidBreakLeavesCurrentBreakIntact() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        engine.config.interval = 5
        #expect(engine.elapsed == 20)
        #expect(engine.phase == .inBreak)
        let events = engine.tick(now: at(21), context: active)
        #expect(events.isEmpty)
        #expect(approx(engine.restRemaining, 2))
        let done = tickSeconds(engine, from: 22, through: 23)
        #expect(done.contains(.breakCompleted))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    // Documents current behavior; flagged as a suspicion: a new restDuration
    // does not shorten or lengthen the break already running.
    @Test func shorterRestDurationMidBreakDoesNotAlterCurrentBreak() {
        let engine = makeEngine(interval: 20, rest: 10, headsUp: 5)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 10))
        engine.config.restDuration = 2
        #expect(engine.tick(now: at(21), context: active).isEmpty)
        #expect(approx(engine.restRemaining, 9))
        #expect(engine.phase == .inBreak)
        #expect(engine.tick(now: at(29), context: active).isEmpty)
        #expect(approx(engine.restRemaining, 1))
        let done = engine.tick(now: at(30), context: active)
        #expect(done == [.breakCompleted])
    }

    // Documents current behavior; flagged as a suspicion.
    @Test func longerRestDurationMidBreakDoesNotAlterCurrentBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        tickSeconds(engine, from: 0, through: 20)
        engine.config.restDuration = 100
        #expect(engine.tick(now: at(21), context: active).isEmpty)
        #expect(approx(engine.restRemaining, 2))
        let done = tickSeconds(engine, from: 22, through: 23)
        #expect(done == [.breakCompleted])
        #expect(engine.phase == .counting)
    }

    // Documents current behavior; flagged as a suspicion: headsUp > interval
    // makes the engine enter headsUp on the very first delta-0 tick.
    @Test func headsUpLargerThanIntervalStartsImmediately() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 30)
        let first = engine.tick(now: at(0), context: active)
        #expect(first == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.remainingToBreak, 20))
        let events = tickSeconds(engine, from: 1, through: 20)
        #expect(events == [.headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
    }

    @Test func snoozeLargerThanIntervalCapsAtFullInterval() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 50)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let events = engine.snooze(now: at(15))
        #expect(events == [.headsUpEnded, .snoozed])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(approx(engine.remainingToBreak, 20))
        #expect(engine.snoozeUsed)
        let later = tickSeconds(engine, from: 16, through: 35)
        #expect(later.contains(.breakStarted))
        #expect(engine.phase == .inBreak)
    }

    @Test func idleAtResetThresholdResetsOnlyOnce() {
        let engine = makeEngine(interval: 20, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 5)
        #expect(approx(engine.elapsed, 5))
        let reset = engine.tick(now: at(6), context: TickContext(idleSeconds: 300))
        #expect(reset == [.naturalBreak])
        #expect(engine.elapsed == 0)
        #expect(engine.phase == .counting)
        let again = engine.tick(now: at(7), context: TickContext(idleSeconds: 300))
        #expect(again.isEmpty)
    }

    @Test func zeroHeadsUpSkipsHeadsUpPhase() {
        let engine = makeEngine(interval: 20, headsUp: 0)
        engine.tick(now: at(0), context: active)
        let counting = tickSeconds(engine, from: 1, through: 19)
        #expect(!counting.contains(.headsUpStarted))
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 19))
        let events = engine.tick(now: at(20), context: active)
        #expect(events == [.breakStarted])
        #expect(!events.contains(.headsUpStarted))
        #expect(engine.phase == .inBreak)
    }

    @Test func zeroSnoozeRestartsAndBreaksOnNextTick() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 0)
        tickSeconds(engine, from: 0, through: 15)
        let events = engine.snooze(now: at(15))
        #expect(events == [.headsUpEnded, .snoozed])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 20)
        #expect(engine.remainingToBreak == 0)
        #expect(engine.snoozeUsed)
        let next = engine.tick(now: at(15), context: active)
        #expect(next == [.breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(engine.snooze(now: at(15)).isEmpty)
    }

    @Test func zeroRestDurationCompletesOnFollowingTick() {
        let engine = makeEngine(interval: 20, rest: 0, headsUp: 5)
        let events = tickSeconds(engine, from: 0, through: 20)
        #expect(events == [.headsUpStarted, .headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(engine.restRemaining == 0)
        let done = engine.tick(now: at(20), context: active)
        #expect(done == [.breakCompleted])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    // MARK: - Snooze

    @Test func snoozeDuringHeadsUpEventsAndState() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let events = engine.snooze(now: at(15))
        #expect(events == [.headsUpEnded, .snoozed])
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 8))
        #expect(approx(engine.remainingToBreak, 12))
        #expect(engine.restRemaining == 0)
        #expect(engine.snoozeUsed)
        #expect(!engine.isSnoozeAvailable)
    }

    @Test func snoozeDuringBreakCancelsCurrentBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        let events = engine.snooze(now: at(20))
        #expect(events == [.snoozed])
        #expect(engine.phase == .counting)
        #expect(engine.restRemaining == 0)
        #expect(approx(engine.elapsed, 8))
        #expect(approx(engine.remainingToBreak, 12))
        #expect(engine.snoozeUsed)
        // The old break end (t=23) must no longer complete the break.
        let events2 = tickSeconds(engine, from: 21, through: 23)
        #expect(!events2.contains(.breakCompleted))
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 11))
    }

    @Test func snoozeDuringQueuedPhase() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let events = engine.snooze(now: at(15))
        #expect(events == [.snoozed])
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 8))
        #expect(approx(engine.remainingToBreak, 12))
        #expect(engine.snoozeUsed)
    }

    // Documents current behavior: snoozing out of queued while still suppressed
    // emits a second .queued when the snoozed countdown reaches the threshold.
    @Test func snoozeWhileSuppressedRequeuesAtNewThreshold() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        let initial = tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(initial == [.queued])
        #expect(engine.phase == .queued)
        #expect(engine.snooze(now: at(15)) == [.snoozed])
        #expect(engine.phase == .counting)
        var events: [BreakEvent] = []
        for second in 16...22 {
            events += engine.tick(now: at(TimeInterval(second)), context: suppressed)
        }
        #expect(events == [.queued])
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
    }

    @Test func snoozeTwiceSecondIsNoOp() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.snooze(now: at(15)) == [.headsUpEnded, .snoozed])
        let before = engine.elapsed
        let second = engine.snooze(now: at(16))
        #expect(second.isEmpty)
        #expect(approx(engine.elapsed, before))
        #expect(engine.phase == .counting)
        #expect(approx(engine.remainingToBreak, 12))
        // The rejected second call must not advance lastTick.
        engine.tick(now: at(16), context: active)
        #expect(approx(engine.elapsed, 9))
    }

    @Test func snoozeEarlyCountingRejectedWithoutSideEffects() {
        let engine = makeEngine(interval: 100, rest: 3, headsUp: 10, snooze: 12)
        tickSeconds(engine, from: 0, through: 5)
        let events = engine.snooze(now: at(99))
        #expect(events.isEmpty)
        #expect(!engine.snoozeUsed)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 5))
        // Rejected snooze must not move lastTick.
        engine.tick(now: at(6), context: active)
        #expect(approx(engine.elapsed, 6))
    }

    @Test func snoozeJustBelowThresholdRejectedAtThresholdAccepted() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 14)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 14))
        #expect(engine.snooze(now: at(14)).isEmpty)
        #expect(!engine.snoozeUsed)
        let hu = engine.tick(now: at(15), context: active)
        #expect(hu == [.headsUpStarted])
        #expect(engine.snooze(now: at(15)) == [.headsUpEnded, .snoozed])
        #expect(engine.snoozeUsed)
        #expect(engine.phase == .counting)
    }

    @Test func snoozedCycleStillCountsNaturalBreakAfterLongIdle() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        engine.snooze(now: at(15))
        #expect(engine.snoozeUsed)
        let events = engine.tick(now: at(16), context: TickContext(idleSeconds: 300))
        #expect(events == [.naturalBreak])
        #expect(engine.phase == .counting)
        #expect(!engine.snoozeUsed)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
    }

    @Test func snoozedCycleWithZeroElapsedStillNaturalBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 50)
        tickSeconds(engine, from: 0, through: 15)
        engine.snooze(now: at(15))
        #expect(engine.elapsed == 0)
        #expect(engine.snoozeUsed)
        let events = engine.tick(now: at(16), context: TickContext(idleSeconds: 300))
        #expect(events == [.naturalBreak])
        #expect(!engine.snoozeUsed)
        #expect(engine.elapsed == 0)
    }

    // MARK: - Pause interactions

    @Test func pausedMidHeadsUpFreezesAndResumesWithoutJump() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let frozen = tickSeconds(engine, from: 16, through: 30, context: paused)
        #expect(frozen.isEmpty)
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 15))
        #expect(approx(engine.remainingToBreak, 5))
        let resume = engine.tick(now: at(31), context: active)
        #expect(resume.isEmpty)
        #expect(approx(engine.elapsed, 16))
        #expect(approx(engine.remainingToBreak, 4))
        #expect(engine.phase == .headsUp)
    }

    @Test func pausedWhileQueuedStaysQueuedWithoutDuplicates() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let pausedSuppressed = TickContext(isSuppressed: true, isPaused: true)
        let events = tickSeconds(engine, from: 16, through: 20, context: pausedSuppressed)
        #expect(events.isEmpty)
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
        let resume = engine.tick(now: at(21), context: active)
        #expect(resume == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 16))
    }

    // Documents current behavior; flagged as a suspicion: isPaused does not pause
    // an active break (the break branch runs before the pause check).
    @Test func pausedDuringBreakContinuesBreakClock() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        let first = engine.tick(now: at(21), context: paused)
        #expect(first.isEmpty)
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 2))
        let done = tickSeconds(engine, from: 22, through: 23, context: paused)
        #expect(done == [.breakCompleted])
        #expect(engine.phase == .counting)
    }

    @Test func pausedAtDueDefersBreakUntilResume() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 0)
        tickSeconds(engine, from: 0, through: 15)
        engine.snooze(now: at(15))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 20)
        #expect(engine.remainingToBreak == 0)
        let pausedTick = engine.tick(now: at(16), context: paused)
        #expect(pausedTick.isEmpty)
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 20)
        let resume = engine.tick(now: at(17), context: active)
        #expect(resume == [.breakStarted])
        #expect(engine.phase == .inBreak)
    }

    @Test func longPauseDoesNotCauseResumeJump() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 5)
        #expect(approx(engine.elapsed, 5))
        engine.tick(now: at(6), context: paused)
        engine.tick(now: at(100), context: paused)
        engine.tick(now: at(101), context: active)
        #expect(approx(engine.elapsed, 6))
    }

    // MARK: - Suppression

    @Test func suppressedMidCountingQueuesAtThresholdOnce() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        let events = tickSeconds(engine, from: 0, through: 30, context: suppressed)
        #expect(events == [.queued])
        #expect(engine.elapsed == 15)
        #expect(engine.phase == .queued)
    }

    @Test func suppressedExactlyAtThresholdQueues() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 14, context: suppressed)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 14))
        let events = engine.tick(now: at(15), context: suppressed)
        #expect(events == [.queued])
        #expect(engine.phase == .queued)
        #expect(engine.elapsed == 15)
    }

    @Test func suppressedWhenTickWouldReachIntervalQueuesNotBreaks() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 1, snooze: 12)
        tickSeconds(engine, from: 0, through: 18)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 18))
        let events = engine.tick(now: at(20), context: suppressed)
        #expect(events == [.queued])
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 19))
    }

    @Test func unsuppressedForOneTickThenSuppressedAgain() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let clear = engine.tick(now: at(16), context: active)
        #expect(clear == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 16))
        let again = engine.tick(now: at(17), context: suppressed)
        #expect(again == [.headsUpEnded, .queued])
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
    }

    // Reading with no input keeps counting; the queued break stays queued until suppression clears.
    @Test func queuedStaysQueuedDuringBriefIdleWhileSuppressed() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let briefIdleSuppressed = TickContext(idleSeconds: 120, isSuppressed: true)
        let frozen = engine.tick(now: at(16), context: briefIdleSuppressed)
        #expect(frozen.isEmpty)
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
        let clear = engine.tick(now: at(17), context: TickContext(idleSeconds: 120))
        #expect(clear == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 16))
    }

    @Test func queuedWithLongIdleResetsAndClearsQueue() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let events = engine.tick(now: at(16), context: TickContext(idleSeconds: 300, isSuppressed: true))
        #expect(events == [.naturalBreak])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
        let again = engine.tick(now: at(17), context: TickContext(idleSeconds: 300))
        #expect(again.isEmpty)
    }

    @Test func suppressionDuringSnoozeHoldsAtThresholdThenBreaks() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        engine.snooze(now: at(15))
        #expect(approx(engine.elapsed, 8))
        var events: [BreakEvent] = []
        for second in 16...22 {
            events += engine.tick(now: at(TimeInterval(second)), context: suppressed)
        }
        #expect(events == [.queued])
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
        let extra = engine.tick(now: at(23), context: suppressed)
        #expect(extra.isEmpty)
        let clear = engine.tick(now: at(24), context: active)
        #expect(clear == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 16))
        let later = tickSeconds(engine, from: 25, through: 28)
        #expect(later == [.headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
    }

    @Test func suppressionDuringBreakDoesNotAbortBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        let first = engine.tick(now: at(21), context: suppressed)
        #expect(first.isEmpty)
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 2))
        let done = tickSeconds(engine, from: 22, through: 23, context: suppressed)
        #expect(done == [.breakCompleted])
        #expect(engine.phase == .counting)
    }

    // MARK: - Lock

    @Test func shortLockThenUnlockPreservesElapsed() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 10)
        #expect(approx(engine.elapsed, 10))
        let lockEvents = tickSeconds(engine, from: 11, through: 12, context: locked)
        #expect(lockEvents.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 10))
        engine.tick(now: at(13), context: active)
        #expect(approx(engine.elapsed, 11))
    }

    @Test func lockAcrossHeadsUpThresholdFreezesCountdown() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 14)
        #expect(approx(engine.elapsed, 14))
        #expect(engine.phase == .counting)
        let lockEvents = tickSeconds(engine, from: 15, through: 16, context: locked)
        #expect(lockEvents.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 14))
        let unlock = engine.tick(now: at(17), context: active)
        #expect(unlock == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 15))
    }

    @Test func lockInHeadsUpEndsHeadsUpAndUnlockRestartsIt() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let firstLock = engine.tick(now: at(16), context: locked)
        #expect(firstLock == [.headsUpEnded])
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 15))
        let secondLock = engine.tick(now: at(17), context: locked)
        #expect(secondLock.isEmpty)
        #expect(engine.phase == .counting)
        let unlock = engine.tick(now: at(18), context: active)
        #expect(unlock == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 16))
    }

    @Test func lockExactlyIdleResetOverIrregularDeltasResetsOnce() {
        let engine = makeEngine(interval: 100, rest: 3, headsUp: 10, snooze: 12, idleReset: 300)
        engine.tick(now: at(0), context: active)
        engine.tick(now: at(1), context: active)
        #expect(approx(engine.elapsed, 1))
        var now = 1.0
        var events: [BreakEvent] = []
        for k in 1...300 {
            now += (k % 2 == 1) ? 0.5 : 1.5
            events += engine.tick(now: at(now), context: locked)
        }
        #expect(events == [.naturalBreak])
        #expect(approx(now, 301))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
        let extra = engine.tick(now: at(302), context: locked)
        #expect(extra.isEmpty)
    }

    @Test func lockDuringBreakCancelsAsNaturalBreakWithoutCompletion() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        let events = engine.tick(now: at(21), context: locked)
        #expect(events == [.naturalBreak])
        #expect(!events.contains(.breakCompleted))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
        let again = engine.tick(now: at(22), context: locked)
        #expect(again.isEmpty)
        let unlock = engine.tick(now: at(23), context: active)
        #expect(unlock.isEmpty)
        #expect(approx(engine.elapsed, 1))
    }

    @Test func unlockWithHighIdleSimultaneouslyResetsOnce() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 5)
        tickSeconds(engine, from: 6, through: 8, context: locked)
        #expect(approx(engine.elapsed, 5))
        let events = engine.tick(now: at(9), context: TickContext(idleSeconds: 300))
        #expect(events == [.naturalBreak])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(!engine.snoozeUsed)
        engine.tick(now: at(10), context: active)
        #expect(approx(engine.elapsed, 1))
    }

    @Test func unlockClearsLockAccumulationBeforeNextLock() {
        // Huge interval so the active ticks never reach headsUp/break.
        let engine = makeEngine(interval: 100_000, rest: 3, headsUp: 10, snooze: 12, idleReset: 300)
        tickSeconds(engine, from: 0, through: 1, context: locked)
        tickSeconds(engine, from: 2, through: 3, context: active)
        var events: [BreakEvent] = []
        var t = 3
        for _ in 0..<200 {
            t += 2
            events += engine.tick(now: at(TimeInterval(t)), context: locked)
            t += 2
            events += engine.tick(now: at(TimeInterval(t)), context: active)
        }
        #expect(events.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 402))
    }

    // MARK: - Idle boundaries

    @Test func briefIdleStillCountsTowardCycle() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        engine.tick(now: at(0), context: active)
        engine.tick(now: at(1), context: TickContext(idleSeconds: 59.99))
        #expect(approx(engine.elapsed, 1))
        engine.tick(now: at(2), context: TickContext(idleSeconds: 60.01))
        #expect(approx(engine.elapsed, 2))
        engine.tick(now: at(3), context: TickContext(idleSeconds: 120))
        #expect(approx(engine.elapsed, 3))
        engine.tick(now: at(4), context: active)
        #expect(approx(engine.elapsed, 4))
        #expect(engine.phase == .counting)
    }

    @Test func noInputStillReachesHeadsUp() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        var events: [BreakEvent] = []
        for second in 0...15 {
            events += engine.tick(now: at(TimeInterval(second)), context: TickContext(idleSeconds: TimeInterval(second)))
        }
        #expect(events.contains(.headsUpStarted))
        #expect(engine.phase == .headsUp)
        #expect(!events.contains(.naturalBreak))
    }

    @Test func audioPlayingPreventsIdleResetAndStillBreaks() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 5)
        var events: [BreakEvent] = []
        for second in 6...20 {
            events += engine.tick(
                now: at(TimeInterval(second)),
                context: TickContext(idleSeconds: 400, isAudioPlaying: true)
            )
        }
        #expect(events.contains(.breakStarted))
        #expect(!events.contains(.naturalBreak))
        #expect(engine.phase == .inBreak)
    }

    @Test func audioPlayingDoesNotBlockLongIdleWhileLocked() {
        // Locked is always a real absence, even if audio is still playing.
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 5)
        var events: [BreakEvent] = []
        for second in 6...312 {
            events += engine.tick(
                now: at(TimeInterval(second)),
                context: TickContext(idleSeconds: 400, isLocked: true, isAudioPlaying: true)
            )
        }
        #expect(events.filter { $0 == .naturalBreak }.count == 1)
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    @Test func idleResetBoundaryBelowDoesNotReset() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 5)
        let events = engine.tick(now: at(6), context: TickContext(idleSeconds: 299.99))
        #expect(events.isEmpty)
        #expect(approx(engine.elapsed, 6))
        #expect(engine.phase == .counting)
    }

    @Test func idleResetExactlyResetsOnlyOnce() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 5)
        var events: [BreakEvent] = []
        for i in 1...10 {
            events += engine.tick(now: at(TimeInterval(5 + i)), context: TickContext(idleSeconds: 300))
        }
        #expect(events == [.naturalBreak])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
    }

    @Test func idleAfterSkipDoesNotEmitNaturalBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.skip(now: at(20)) == [.breakSkipped])
        let events = engine.tick(now: at(21), context: TickContext(idleSeconds: 300))
        #expect(events.isEmpty)
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    @Test func idleJustAfterStartHasNoProgressToReset() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        let events = engine.tick(now: at(0), context: TickContext(idleSeconds: 300))
        #expect(events.isEmpty)
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        engine.tick(now: at(1), context: active)
        #expect(approx(engine.elapsed, 1))
    }

    @Test func idleAfterCompletedBreakDoesNotEmitNaturalBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 23)
        #expect(engine.phase == .counting)
        let events = engine.tick(now: at(24), context: TickContext(idleSeconds: 300))
        #expect(events.isEmpty)
        #expect(engine.elapsed == 0)
    }

    // MARK: - Heads-up boundary

    @Test func headsUpStartsExactlyAtThreshold() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        let before = tickSeconds(engine, from: 0, through: 14)
        #expect(before.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 14))
        let events = engine.tick(now: at(15), context: active)
        #expect(events == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 15))
        #expect(approx(engine.remainingToBreak, 5))
    }

    @Test func headsUpCrossesThresholdInSingleTick() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        tickSeconds(engine, from: 0, through: 14)
        let events = engine.tick(now: at(15.5), context: active)
        #expect(events == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.elapsed, 15.5, 1e-5))
        #expect(approx(engine.remainingToBreak, 4.5, 1e-5))
    }

    @Test func breakFiresExactlyAtIntervalWithEventOrder() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5)
        let early = tickSeconds(engine, from: 0, through: 19)
        #expect(early == [.headsUpStarted])
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.remainingToBreak, 1))
        let start = engine.tick(now: at(20), context: active)
        #expect(start == [.headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(engine.elapsed == 20)
        #expect(approx(engine.restRemaining, 3))
        let middle = tickSeconds(engine, from: 21, through: 22)
        #expect(middle.isEmpty)
        #expect(approx(engine.restRemaining, 1))
        let done = engine.tick(now: at(23), context: active)
        #expect(done == [.breakCompleted])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
    }

    // Documents current behavior; flagged as a suspicion: with headsUp < maxTickDelta
    // one tick can jump from counting past both thresholds, skipping headsUp entirely.
    @Test func headsUpSkippedWhenSingleTickJumpsOverBothBoundaries() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 1)
        var events: [BreakEvent] = []
        for i in 0...9 {
            events += engine.tick(now: at(Double(i) * 2), context: active)
        }
        #expect(events.isEmpty)
        #expect(engine.phase == .counting)
        #expect(approx(engine.elapsed, 18))
        let jump = engine.tick(now: at(20), context: active)
        #expect(jump == [.breakStarted])
        #expect(!jump.contains(.headsUpStarted))
        #expect(engine.phase == .inBreak)
    }

    // MARK: - Manual APIs

    @Test func manualStartFromCountingEventsAndState() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        engine.tick(now: at(0), context: active)
        let events = engine.startBreakNow(now: at(10))
        #expect(events == [.breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(engine.elapsed == 20)
        #expect(approx(engine.restRemaining, 3))
        engine.tick(now: at(11), context: active)
        #expect(approx(engine.restRemaining, 2))
    }

    @Test func manualStartFromHeadsUpEndsHeadsUpFirst() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let events = engine.startBreakNow(now: at(15))
        #expect(events == [.headsUpEnded, .breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 3))
    }

    @Test func manualStartFromQueuedEventsAndState() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let events = engine.startBreakNow(now: at(15))
        #expect(events == [.breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 3))
    }

    @Test func manualStartFromDueCountingAfterSnoozeZero() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 0)
        tickSeconds(engine, from: 0, through: 15)
        engine.snooze(now: at(15))
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 20)
        let events = engine.startBreakNow(now: at(16))
        #expect(events == [.breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 3))
    }

    @Test func manualStartWhilePausedThenBreakStillRuns() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 5)
        engine.tick(now: at(6), context: paused)
        let events = engine.startBreakNow(now: at(7))
        #expect(events == [.breakStarted])
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 3))
        engine.tick(now: at(8), context: paused)
        #expect(approx(engine.restRemaining, 2))
    }

    @Test func manualStartThenLockCancelsAsNaturalBreak() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        #expect(engine.startBreakNow(now: at(0)) == [.breakStarted])
        let events = engine.tick(now: at(1), context: locked)
        #expect(events == [.naturalBreak])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
        engine.tick(now: at(2), context: active)
        #expect(approx(engine.elapsed, 1))
    }

    @Test func manualStartDuringBreakIsNoOp() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        #expect(engine.startBreakNow(now: at(0)) == [.breakStarted])
        #expect(engine.startBreakNow(now: at(1)).isEmpty)
        #expect(engine.phase == .inBreak)
        #expect(approx(engine.restRemaining, 3))
        // Rejected call must not move lastTick.
        engine.tick(now: at(2), context: active)
        #expect(approx(engine.restRemaining, 1))
    }

    @Test func manualStartThenSkipResetsCycle() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        engine.startBreakNow(now: at(0))
        let events = engine.skip(now: at(1))
        #expect(events == [.breakSkipped])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
        #expect(engine.restRemaining == 0)
        #expect(!engine.snoozeUsed)
    }

    @Test func skipAtNonBreakPhasesIsIgnoredWithoutMovingClock() {
        // counting
        let countingEngine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        countingEngine.tick(now: at(0), context: active)
        #expect(countingEngine.skip(now: at(100)).isEmpty)
        #expect(countingEngine.phase == .counting)
        countingEngine.tick(now: at(1), context: active)
        #expect(approx(countingEngine.elapsed, 1))

        // headsUp
        let headsUpEngine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(headsUpEngine, from: 0, through: 15)
        #expect(headsUpEngine.phase == .headsUp)
        #expect(headsUpEngine.skip(now: at(16)).isEmpty)
        #expect(headsUpEngine.phase == .headsUp)
        #expect(approx(headsUpEngine.elapsed, 15))
        headsUpEngine.tick(now: at(17), context: active)
        #expect(approx(headsUpEngine.elapsed, 17))

        // queued
        let queuedEngine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(queuedEngine, from: 0, through: 15, context: suppressed)
        #expect(queuedEngine.phase == .queued)
        #expect(queuedEngine.skip(now: at(100)).isEmpty)
        #expect(queuedEngine.phase == .queued)
        let clear = queuedEngine.tick(now: at(16), context: active)
        #expect(clear == [.headsUpStarted])
        #expect(approx(queuedEngine.elapsed, 16))
    }

    // MARK: - Event consistency and invariants

    @Test func fullSnoozeCycleEventSequence() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        var events: [BreakEvent] = []
        events += tickSeconds(engine, from: 0, through: 15)
        events += engine.snooze(now: at(15))
        events += tickSeconds(engine, from: 16, through: 30)
        #expect(events == [
            .headsUpStarted,
            .headsUpEnded, .snoozed,
            .headsUpStarted,
            .headsUpEnded, .breakStarted,
            .breakCompleted
        ])
        #expect(engine.phase == .counting)
    }

    @Test func naturalBreakFromHeadsUpEndsHeadsUpFirst() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        let events = engine.tick(now: at(16), context: TickContext(idleSeconds: 300))
        #expect(events == [.headsUpEnded, .naturalBreak])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    @Test func naturalBreakFromQueuedHasNoHeadsUpEnded() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, idleReset: 300)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        let events = engine.tick(now: at(16), context: TickContext(idleSeconds: 300))
        #expect(events == [.naturalBreak])
        #expect(engine.phase == .counting)
        #expect(engine.elapsed == 0)
    }

    @Test func remainingAndRestInvariantsAcrossNormalCycle() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        #expect(engine.phase == .counting)
        #expect(engine.remainingToBreak == 20)
        #expect(engine.restRemaining == 0)
        tickSeconds(engine, from: 0, through: 10)
        #expect(engine.phase == .counting)
        #expect(approx(engine.remainingToBreak, 10))
        #expect(engine.restRemaining == 0)
        tickSeconds(engine, from: 11, through: 15)
        #expect(engine.phase == .headsUp)
        #expect(approx(engine.remainingToBreak, 5))
        #expect(engine.restRemaining == 0)
        tickSeconds(engine, from: 16, through: 20)
        #expect(engine.phase == .inBreak)
        #expect(engine.remainingToBreak == 0)
        #expect(approx(engine.restRemaining, 3, 0.01))
        tickSeconds(engine, from: 21, through: 23)
        #expect(engine.phase == .counting)
        #expect(engine.remainingToBreak == 20)
        #expect(engine.restRemaining == 0)
    }

    // Fails: the doc comment on remainingToBreak promises zero "when the break is
    // already due/queued", but queued returns interval - elapsed == headsUp.
    @Test func remainingToBreakIsZeroWhileQueued() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15, context: suppressed)
        #expect(engine.phase == .queued)
        #expect(approx(engine.elapsed, 15))
        #expect(engine.restRemaining == 0)
        #expect(engine.remainingToBreak == 0)
    }

    @Test func restRemainingZeroInNonBreakPhasesAndAfterExits() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 15)
        #expect(engine.phase == .headsUp)
        #expect(engine.restRemaining == 0)
        engine.snooze(now: at(15))
        #expect(engine.phase == .counting)
        #expect(engine.restRemaining == 0)
        tickSeconds(engine, from: 16, through: 27)
        #expect(engine.phase == .inBreak)
        #expect(engine.skip(now: at(27)) == [.breakSkipped])
        #expect(engine.restRemaining == 0)
        #expect(engine.remainingToBreak == 20)
    }

    @Test func restRemainingClampedAtZeroOnOverrun() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12)
        tickSeconds(engine, from: 0, through: 20)
        #expect(engine.phase == .inBreak)
        let events = engine.tick(now: at(100), context: active)
        #expect(events == [.breakCompleted])
        #expect(engine.phase == .counting)
        #expect(engine.restRemaining == 0)
        #expect(engine.elapsed == 0)
    }

    @Test func remainingToBreakFrozenByPauseButNotByBriefIdle() {
        let engine = makeEngine(interval: 20, rest: 3, headsUp: 5, snooze: 12, idleReset: 300)
        tickSeconds(engine, from: 0, through: 5)
        #expect(approx(engine.remainingToBreak, 15))
        tickSeconds(engine, from: 6, through: 10, context: paused)
        #expect(approx(engine.remainingToBreak, 15))
        tickSeconds(engine, from: 11, through: 15, context: TickContext(idleSeconds: 120))
        #expect(approx(engine.remainingToBreak, 10))
        engine.tick(now: at(16), context: active)
        #expect(approx(engine.remainingToBreak, 9))
    }
}
