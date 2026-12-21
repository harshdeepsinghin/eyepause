import AVFoundation
import AppKit
import EyePauseCore
import Foundation
import os

/// Plays one alert sound at a time and keeps a strong reference until playback finishes.
/// Uses AVAudioPlayer directly on system sound files and bundled WAV tones instead of a
/// fire-and-forget `NSSound(named:).play()` call, so failures are logged and previews are reliable.
final class SoundPlayer {
    static let shared = SoundPlayer()

    private var player: AVAudioPlayer?
    private let log = Logger(subsystem: AppInfo.bundleID, category: "sound")

    private init() {}

    /// Whether the current sound is still audible (used by diagnostics/tests).
    var isPlaying: Bool { player?.isPlaying ?? false }

    /// Bundled original tones whose WAV files can be found at runtime.
    static var availableCustomSounds: [AlertSound] {
        AlertSound.customSounds.filter { bundledURL(for: $0) != nil }
    }

    /// Installed macOS system tones followed by the bundled original tones.
    static var availableSounds: [AlertSound] {
        AlertSound.systemAvailable + availableCustomSounds
    }

    /// Resolves the audio file for a catalog sound, or nil if the file is unavailable.
    static func url(for sound: AlertSound) -> URL? {
        if let systemPath = sound.systemPath {
            return FileManager.default.fileExists(atPath: systemPath) ? URL(fileURLWithPath: systemPath) : nil
        }
        return bundledURL(for: sound)
    }

    /// Finds a bundled custom tone in the app bundle (`Contents/Resources/Sounds`) or,
    /// for development builds, relative to the SwiftPM binary or working directory.
    static func bundledURL(for sound: AlertSound) -> URL? {
        guard let fileName = sound.resourceFileName else { return nil }
        var candidates: [URL] = []

        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("Sounds").appendingPathComponent(fileName))
            candidates.append(resourceURL.appendingPathComponent("Support/Sounds").appendingPathComponent(fileName))
        }
        if let executableURL = Bundle.main.executableURL {
            let directory = executableURL.deletingLastPathComponent()
            candidates.append(directory.appendingPathComponent("Sounds").appendingPathComponent(fileName))
            // Raw SwiftPM binary in `.build/release` or `.build/debug`: find `Support/Sounds` at the repo root.
            let repoRoot = directory
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
            candidates.append(repoRoot.appendingPathComponent("Support/Sounds").appendingPathComponent(fileName))
        }
        candidates.append(
            URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
                .appendingPathComponent("Support/Sounds")
                .appendingPathComponent(fileName)
        )

        return candidates.first { FileManager.default.fileExists(atPath: $0.path) }
    }

    @discardableResult
    func play(_ sound: AlertSound = .fallback, volume: Double = 1.0) -> Bool {
        player?.stop()
        player = nil

        let level = Float(min(1, max(0, volume)))
        let candidates = [sound, AlertSound.tink, AlertSound.glass]

        for candidate in candidates {
            guard let url = Self.url(for: candidate) else { continue }
            do {
                let audio = try AVAudioPlayer(contentsOf: url)
                audio.volume = level
                audio.prepareToPlay()
                player = audio
                let started = audio.play()
                if started {
                    log.info("Playing alert sound \(candidate.rawValue, privacy: .public) (\(candidate.group.rawValue, privacy: .public)) at volume \(level, privacy: .public)")
                    return true
                }
                log.error("Alert sound \(candidate.rawValue, privacy: .public) failed to start")
            } catch {
                log.error("Could not load alert sound \(candidate.rawValue, privacy: .public) from \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            }
        }

        // Last resort so a missing/corrupt asset never means silent failure.
        NSSound.beep()
        log.error("Fell back to system beep for alert sound")
        return false
    }

    func stop() {
        player?.stop()
        player = nil
    }
}
