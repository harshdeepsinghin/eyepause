import AppKit
import CoreAudio
import CoreGraphics
import CoreMediaIO

/// Reads system signals that tell us whether now is a bad moment to interrupt.
final class SystemContext {
    var suppressCalls: Bool = true
    var suppressFullscreenMedia: Bool = true

    /// Video players, presentation tools and call apps that are always suppressed in
    /// fullscreen. A fullscreen editor or terminal is intentionally NOT suppressed.
    private static let fullscreenMediaBundles: Set<String> = [
        "com.apple.Keynote",
        "com.apple.iWork.Keynote",
        "com.microsoft.Powerpoint",
        "com.apple.QuickTimePlayerX",
        "org.videolan.vlc",
        "com.colliderli.iina",
        "com.apple.FaceTime",
        "us.zoom.xos",
        "com.microsoft.teams2",
        "com.microsoft.teams",
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.apple.TV",
    ]

    /// Browsers used for real work (docs, Figma, dashboards) as well as video. Only treat a
    /// fullscreen browser as "media" while that browser is actually playing audio.
    private static let browserBundles: Set<String> = [
        "com.apple.Safari",
        "com.google.Chrome",
        "com.brave.Browser",
        "company.thebrowser.Browser",
        "com.microsoft.edgemac",
        "org.mozilla.firefox",
    ]

    private var cachedCameraActive = false
    private var lastCameraCheck = Date.distantPast
    private var cachedMicActive = false
    private var lastMicCheck = Date.distantPast
    private var cachedAudioPlaying = false
    private var lastAudioCheck = Date.distantPast
    private var cachedFullscreenName: String?
    private var lastFullscreenCheck = Date.distantPast

    /// Seconds since any user input event (keyboard, mouse, trackpad, tablet).
    func idleSeconds() -> TimeInterval {
        // `.null` is event type 0, NOT "any input". kCGAnyInputEventType (~0) is the wildcard.
        let anyInput = CGEventType(rawValue: ~UInt32(0))!
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
    }

    func isScreenLocked() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        if let locked = session["CGSSessionScreenIsLocked"] as? Bool, locked { return true }
        if let onConsole = session["kCGSSessionOnConsoleKey"] as? Bool, !onConsole { return true }
        return false
    }

    /// A human-readable reason if breaks should currently be held, or nil when free to interrupt.
    func suppressionReason() -> String? {
        if suppressCalls {
            let camera = isCameraActive()
            let mic = isMicrophoneActive()
            if camera && mic { return "camera and microphone in use" }
            if camera { return "camera in use" }
            if mic { return "microphone in use" }
        }
        if suppressFullscreenMedia, let name = frontmostMediaFullscreenName() {
            return "\(name) is fullscreen"
        }
        return nil
    }

    func isSuppressed() -> Bool {
        suppressionReason() != nil
    }

    // MARK: - Microphone

    private func isMicrophoneActive() -> Bool {
        let now = Date()
        if now.timeIntervalSince(lastMicCheck) < 0.5 { return cachedMicActive }
        lastMicCheck = now
        cachedMicActive = Self.checkMicrophoneActive()
        return cachedMicActive
    }

    /// Whether any other process is currently producing audio output.
    func isAudioPlaying() -> Bool {
        let now = Date()
        if now.timeIntervalSince(lastAudioCheck) < 0.5 { return cachedAudioPlaying }
        lastAudioCheck = now
        cachedAudioPlaying = Self.checkProcessAudioProperty(kAudioProcessPropertyIsRunningOutput)
            ?? Self.checkDefaultOutputDeviceActive()
        return cachedAudioPlaying
    }

    /// Whether a specific process is producing audio output. Returns nil when per-process
    /// audio isn't available (macOS < 14.4), so callers can fall back to device-level checks.
    private static func isProcessPlayingAudio(pid: pid_t) -> Bool? {
        guard #available(macOS 14.4, *) else { return nil }
        guard let objects = processAudioObjects() else { return nil }
        for object in objects {
            guard let processPID = processPID(object) else { continue }
            if processPID == pid {
                return processBoolean(object, selector: kAudioProcessPropertyIsRunningOutput) ?? false
            }
        }
        return false
    }

    /// System-wide: true if any other process is running audio on the given process property.
    private static func checkProcessAudioProperty(_ selector: AudioObjectPropertySelector) -> Bool? {
        guard #available(macOS 14.4, *) else { return nil }
        guard let objects = processAudioObjects() else { return nil }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for object in objects {
            if let pid = processPID(object), pid == ownPID { continue }
            if processBoolean(object, selector: selector) == true { return true }
        }
        return false
    }

    @available(macOS 14.4, *)
    private static func processAudioObjects() -> [AudioObjectID]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var listAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &listAddress, 0, nil, &dataSize) == noErr else {
            return nil
        }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &listAddress, 0, nil, &dataSize, &objects) == noErr else {
            return nil
        }
        return objects
    }

    @available(macOS 14.4, *)
    private static func processPID(_ object: AudioObjectID) -> pid_t? {
        var pid: pid_t = 0
        var pidSize = UInt32(MemoryLayout<pid_t>.size)
        var pidAddress = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyPID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &pidSize, &pid) == noErr else {
            return nil
        }
        return pid
    }

    @available(macOS 14.4, *)
    private static func processBoolean(_ object: AudioObjectID, selector: AudioObjectPropertySelector) -> Bool? {
        var value: UInt32 = 0
        var valueSize = UInt32(MemoryLayout<UInt32>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &valueSize, &value) == noErr else {
            return nil
        }
        return value != 0
    }

    private static func checkMicrophoneActive() -> Bool {
        // macOS 14.4+: ask which processes are actively running audio input. This avoids
        // false positives from playback on shared input/output devices (e.g. AirPods, headsets).
        if #available(macOS 14.4, *) {
            if let processAnswer = checkProcessMicrophoneActive() {
                return processAnswer
            }
        }
        return checkDefaultInputDeviceActive()
    }

    @available(macOS 14.4, *)
    private static func checkProcessMicrophoneActive() -> Bool? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var listAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &listAddress, 0, nil, &dataSize) == noErr else {
            return nil
        }
        let count = Int(dataSize) / MemoryLayout<AudioObjectID>.size
        guard count > 0 else { return false }
        var objects = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &listAddress, 0, nil, &dataSize, &objects) == noErr else {
            return nil
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        for object in objects {
            var pid: pid_t = 0
            var pidSize = UInt32(MemoryLayout<pid_t>.size)
            var pidAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyPID,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(object, &pidAddress, 0, nil, &pidSize, &pid) == noErr, pid == ownPID {
                continue
            }

            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = AudioObjectPropertyAddress(
                mSelector: kAudioProcessPropertyIsRunningInput,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            if AudioObjectGetPropertyData(object, &runningAddress, 0, nil, &runningSize, &running) == noErr,
               running != 0 {
                return true
            }
        }
        return false
    }

    /// Fallback for macOS 13: whether the default output device is running.
    private static func checkDefaultOutputDeviceActive() -> Bool {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else { return false }

        var running: UInt32 = 0
        var runningSize = UInt32(MemoryLayout<UInt32>.size)
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            deviceID, &runningAddress, 0, nil, &runningSize, &running
        ) == noErr else { return false }
        return running != 0
    }

    /// Fallback for macOS 13: whether the default input device is running.
    private static func checkDefaultInputDeviceActive() -> Bool {
        var deviceID = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID
        ) == noErr, deviceID != kAudioObjectUnknown else { return false }

        var running: UInt32 = 0
        var runningSize = UInt32(MemoryLayout<UInt32>.size)
        var runningAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(
            deviceID, &runningAddress, 0, nil, &runningSize, &running
        ) == noErr else { return false }
        return running != 0
    }

    // MARK: - Camera

    private func isCameraActive() -> Bool {
        let now = Date()
        if now.timeIntervalSince(lastCameraCheck) < 0.5 { return cachedCameraActive }
        lastCameraCheck = now
        cachedCameraActive = Self.checkCameraActive()
        return cachedCameraActive
    }

    private static func checkCameraActive() -> Bool {
        var address = CMIOObjectPropertyAddress(
            mSelector: CMIOObjectPropertySelector(kCMIOHardwarePropertyDevices),
            mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
            mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
        )
        var dataSize: UInt32 = 0
        guard CMIOObjectGetPropertyDataSize(
            CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, &dataSize
        ) == noErr, dataSize > 0 else { return false }

        let count = Int(dataSize) / MemoryLayout<CMIODeviceID>.size
        var devices = [CMIODeviceID](repeating: 0, count: count)
        guard CMIOObjectGetPropertyData(
            CMIOObjectID(kCMIOObjectSystemObject), &address, 0, nil, dataSize, &dataSize, &devices
        ) == noErr else { return false }

        for device in devices {
            var running: UInt32 = 0
            var runningSize = UInt32(MemoryLayout<UInt32>.size)
            var runningAddress = CMIOObjectPropertyAddress(
                mSelector: CMIOObjectPropertySelector(kCMIODevicePropertyDeviceIsRunningSomewhere),
                mScope: CMIOObjectPropertyScope(kCMIOObjectPropertyScopeGlobal),
                mElement: CMIOObjectPropertyElement(kCMIOObjectPropertyElementMain)
            )
            if CMIOObjectGetPropertyData(
                device, &runningAddress, 0, nil, runningSize, &runningSize, &running
            ) == noErr, running != 0 {
                return true
            }
        }
        return false
    }

    // MARK: - Fullscreen media / presentations

    private func frontmostMediaFullscreenName() -> String? {
        let now = Date()
        if now.timeIntervalSince(lastFullscreenCheck) < 1.0 { return cachedFullscreenName }
        lastFullscreenCheck = now
        cachedFullscreenName = Self.detectFrontmostMediaFullscreenName { [weak self] in self?.isAudioPlaying() ?? false }
        return cachedFullscreenName
    }

    private static func detectFrontmostMediaFullscreenName(isAudioPlaying: () -> Bool) -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication,
              let bundleID = app.bundleIdentifier else { return nil }
        let isBrowser = browserBundles.contains(bundleID)
        let isMediaApp = fullscreenMediaBundles.contains(bundleID)
        guard isBrowser || isMediaApp else { return nil }
        if isBrowser {
            // A fullscreen browser is only "video" when that browser is producing audio.
            let playing = isProcessPlayingAudio(pid: app.processIdentifier) ?? isAudioPlaying()
            guard playing else { return nil }
        }

        let pid = app.processIdentifier
        guard let windows = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
        ) as? [[String: Any]] else { return nil }

        for info in windows {
            guard let owner = info[kCGWindowOwnerPID as String] as? pid_t, owner == pid else { continue }
            let layer = info[kCGWindowLayer as String] as? Int ?? 0
            guard layer == 0 else { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary) else { continue }
            for screen in NSScreen.screens {
                if rect.width >= screen.frame.width - 2 && rect.height >= screen.frame.height - 2 {
                    return app.localizedName ?? "Fullscreen media"
                }
            }
        }
        return nil
    }
}
