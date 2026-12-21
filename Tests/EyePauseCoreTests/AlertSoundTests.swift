import Foundation
import Testing
@testable import EyePauseCore

@Suite struct AlertSoundTests {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
    private static let soundsDirectory = repoRoot.appendingPathComponent("Support/Sounds")

    @Test func catalogOffersThirtyUniqueSounds() {
        #expect(AlertSound.allCases.count == 30)
        #expect(Set(AlertSound.allCases.map(\.rawValue)).count == 30)
        #expect(Set(AlertSound.allCases.map(\.displayName)).count == 30)
        #expect(AlertSound.allCases.allSatisfy { !$0.tone.isEmpty })
        #expect(AlertSound.systemSounds.count == 14)
        #expect(AlertSound.customSounds.count == 16)
    }

    @Test func legacySystemSoundNamesAndDefaultStayStable() {
        let legacy = ["Tink", "Glass", "Ping", "Pop", "Purr", "Hero", "Submarine",
                      "Bottle", "Blow", "Funk", "Basso", "Sosumi", "Frog", "Morse"]
        for name in legacy {
            let sound = AlertSound(rawValue: name)
            #expect(sound != nil)
            #expect(sound?.systemPath == "/System/Library/Sounds/\(name).aiff")
            #expect(sound?.resourceFileName == nil)
        }
        #expect(AlertSound.fallback == .glass)
        #expect(AlertSound(rawValue: "Blow") == .blow)
    }

    @Test func everyCustomSoundIsABundledWavFile() throws {
        for sound in AlertSound.customSounds {
            let fileName = try #require(sound.resourceFileName)
            #expect(sound.systemPath == nil)
            #expect(fileName == "\(sound.rawValue).wav")
            let url = Self.soundsDirectory.appendingPathComponent(fileName)
            #expect(FileManager.default.fileExists(atPath: url.path), "Missing bundled sound \(fileName)")
            let data = try Data(contentsOf: url)
            #expect(data.count > 4_000, "Sound \(fileName) is unexpectedly tiny")
            #expect(String(data: data.prefix(4), encoding: .ascii) == "RIFF")
            #expect(String(data: data[8..<12], encoding: .ascii) == "WAVE")
        }
    }

    @Test func systemAvailabilityOnlyListsInstalledSystemSounds() {
        for sound in AlertSound.systemAvailable {
            let path = sound.systemPath ?? ""
            #expect(FileManager.default.fileExists(atPath: path))
            #expect(sound.group == .system)
        }
        #expect(AlertSound.systemAvailable.contains(.glass))
    }
}
