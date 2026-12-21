import Testing
@testable import EyePauseCore

@Suite struct ProbePolicyTests {
    private let config = BreakConfig(
        interval: 1200,
        restDuration: 20,
        headsUp: 10,
        snooze: 120,
        idleReset: 300,
        longBreakEvery: 4,
        longBreakDuration: 300
    )

    @Test func suppressionProbesOnlyRunWhenBreakIsImminentOrHeld() {
        let threshold = config.interval - config.headsUp
        #expect(!SystemProbe.needsSuppressionCheck(phase: .counting, elapsed: 0, config: config))
        #expect(!SystemProbe.needsSuppressionCheck(phase: .counting, elapsed: threshold - 60, config: config))
        #expect(!SystemProbe.needsSuppressionCheck(phase: .counting, elapsed: threshold - 1, config: config))
        #expect(SystemProbe.needsSuppressionCheck(phase: .counting, elapsed: threshold - 0.5, config: config))
        #expect(SystemProbe.needsSuppressionCheck(phase: .counting, elapsed: threshold, config: config))
        #expect(SystemProbe.needsSuppressionCheck(phase: .headsUp, elapsed: threshold, config: config))
        #expect(SystemProbe.needsSuppressionCheck(phase: .queued, elapsed: threshold, config: config))
        #expect(!SystemProbe.needsSuppressionCheck(phase: .inBreak, elapsed: threshold, config: config))
    }

    @Test func audioProbeOnlyRunsAfterIdleResetThresholdIsReached() {
        #expect(!SystemProbe.needsAudioCheck(idleSeconds: 0, idleReset: 300))
        #expect(!SystemProbe.needsAudioCheck(idleSeconds: 299.9, idleReset: 300))
        #expect(SystemProbe.needsAudioCheck(idleSeconds: 300, idleReset: 300))
        #expect(SystemProbe.needsAudioCheck(idleSeconds: 900, idleReset: 300))
    }
}
