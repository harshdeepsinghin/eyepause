import Foundation

/// Purpose-limited gating for optional system probes. Each probe is only run when the
/// corresponding user-facing feature needs an answer right now:
///
/// - Camera/microphone/fullscreen-media suppression is only evaluated when the break is
///   imminent (including one tick of look-ahead), showing its heads-up, or already held/queued.
/// - Audio playback is only checked for the natural-break reset after the Mac has been idle for
///   the configured reset threshold.
///
/// This keeps EyePause from continuously scanning other apps or audio devices while the user is
/// simply working.
public enum SystemProbe {
    /// Whether suppression context (camera, microphone, fullscreen media) is needed for this tick.
    public static func needsSuppressionCheck(
        phase: BreakPhase,
        elapsed: TimeInterval,
        config: BreakConfig,
        lookahead: TimeInterval = 0.5
    ) -> Bool {
        if phase == .inBreak { return false }
        if phase == .headsUp || phase == .queued { return true }
        let threshold = max(0, config.interval - config.headsUp)
        return elapsed + max(0, lookahead) >= threshold
    }

    /// Whether audio-output state is needed to decide on a natural-break reset.
    public static func needsAudioCheck(idleSeconds: TimeInterval, idleReset: TimeInterval) -> Bool {
        idleSeconds >= idleReset
    }
}
