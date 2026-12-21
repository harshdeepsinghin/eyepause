import AppKit
import EyePauseCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let settings = AppSettings.shared
    private let stats = StatsStore()
    private let context = SystemContext()
    private let overlay = BreakOverlayController()
    private let pill = HeadsUpPillController()
    private let welcome = WelcomeController()
    private let soundPlayer = SoundPlayer.shared

    private var engine = BreakEngine()
    private var timer: Timer?
    private var statusItem: NSStatusItem!
    private var settingsWindow: SettingsWindowController?
    private var pausedUntil: Date?
    private var lastChimeAt = Date.distantPast
    private var lastDemoLogAt = Date.distantPast
    private var lastStatusTitle = ""
    private var lastStatusSymbol = ""
    private var lastStatusTooltip = ""
    private var isPreview = false
    private var isDemoMode = false
    private var displayAsleep = false
    private var sleepStartedAt: Date?
    private var queuedAt: Date?
    private var resetNoticeUntil: Date?
    /// Last purpose-limited suppression reason from `tick()`, reused by the menu so opening
    /// the menu never triggers camera/microphone/fullscreen probes on its own.
    private var lastSuppressionReason: String?

    // MARK: - Lifecycle

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments

        if args.contains("--version") {
            print("\(AppInfo.displayName) \(AppInfo.versionString)")
            exit(0)
        }
        if args.contains("--help") {
            print(Self.usage)
            exit(0)
        }
        if let index = args.firstIndex(of: "--test-sound") {
            let requested = index + 1 < args.count ? args[index + 1] : settings.alertSound.rawValue
            let sound = AlertSound(rawValue: requested) ?? settings.alertSound
            let started = soundPlayer.play(sound, volume: settings.soundVolume)
            print("test-sound \(sound.rawValue): \(started ? "started" : "failed")")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                let playing = self?.soundPlayer.isPlaying ?? false
                print("test-sound \(sound.rawValue): isPlaying=\(playing)")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
                exit(started ? 0 : 1)
            }
            return
        }
        if let index = args.firstIndex(of: "--render-preview"), index + 1 < args.count {
            let directory = args[index + 1]
            Task { @MainActor in
                self.renderPreviews(to: directory)
                NSApp.terminate(nil)
            }
            return
        }

        setupStatusItem()
        observeDisplaySleep()
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(settingsDidChange),
            name: .eyePauseSettingsDidChange,
            object: nil
        )

        if args.contains("--preview") || args.contains("--preview-completed") || args.contains("--preview-pill") {
            runPreview(args)
            return
        }

        pausedUntil = settings.pausedUntil
        // Generous tick clamp: the sleep/lock path handles real absences, so main-thread
        // stalls (builds, modal dialogs) shouldn't silently discard counted wall time.
        engine = BreakEngine(config: settings.config, maxTickDelta: 300)
        if args.contains("--demo") {
            // Fast cycle for smoke-testing the real timer/window path: 8 s interval, 3 s heads-up, 4 s rest.
            isDemoMode = true
            engine.config = BreakConfig(
                interval: 8,
                restDuration: 4,
                headsUp: 3,
                snooze: 10,
                idleReset: 999_999,
                longBreakEvery: 0
            )
        }
        applySettingOverrides()
        startTimer()
        if isDemoMode {
            FileHandle.standardError.write(Data("demo timer scheduled\n".utf8))
        }
        updateStatusItem(now: Date(), paused: pausedUntil != nil)

        if !settings.hasSeenWelcome {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
                self?.showWelcomeIfNeeded()
            }
        }
        if args.contains("--open-settings") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.openSettings()
            }
        }
    }

    private static let usage = """
    \(AppInfo.displayName) \(AppInfo.versionString)

    A menu bar app for the 20-20-20 rule: every 20 minutes of screen time, look 20 feet away for 20 seconds.

    Usage: \(AppInfo.displayName) [options]

    Options:
      --version              Print version and exit
      --help                 Print this help and exit
      --test-sound [Name]    Play an alert sound (for diagnostics) and exit
      --open-settings        Launch and open the Settings window
      --demo                 Fast 8 s / 3 s / 4 s cycle for smoke testing
      --preview              Show the rest card immediately (dev)
      --preview-completed    Show the “Eyes rested” card (dev)
      --preview-pill         Show the heads-up pill (dev)
      --render-preview DIR   Render UI states to PNGs in DIR and exit (dev)
    """

    private func startTimer() {
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func observeDisplaySleep() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(displayDidSleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(displayDidSleep), name: NSWorkspace.willSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(displayDidWake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        nc.addObserver(self, selector: #selector(displayDidWake), name: NSWorkspace.didWakeNotification, object: nil)
    }

    private func expirePauseIfNeeded(now: Date) {
        if let until = pausedUntil, now >= until {
            pausedUntil = nil
            settings.pausedUntil = nil
        }
    }

    @objc private func displayDidSleep() {
        displayAsleep = true
        if sleepStartedAt == nil { sleepStartedAt = Date() }
        welcome.hide()
        overlay.hide()
        pill.hide()
        // Cancel any rest in progress right now, before wake can make the break look completed.
        let now = Date()
        expirePauseIfNeeded(now: now)
        let events = engine.tick(
            now: now,
            context: TickContext(idleSeconds: 0, isLocked: true, isSuppressed: true, isPaused: pausedUntil != nil)
        )
        handle(events)
        updateStatusItem(now: now, paused: pausedUntil != nil)
    }

    @objc private func displayDidWake() {
        displayAsleep = false
        let now = Date()
        // A pause that expired while asleep must not mask the away reset below.
        expirePauseIfNeeded(now: now)
        // Timers do not run while the Mac is asleep. If we were out long enough to count as a
        // natural break, reset now instead of resuming an old countdown.
        if let start = sleepStartedAt {
            let away = now.timeIntervalSince(start)
            sleepStartedAt = nil
            if away >= settings.idleResetSeconds {
                let events = engine.tick(
                    now: now,
                    context: TickContext(
                        idleSeconds: 999_999,
                        isLocked: false,
                        isSuppressed: false,
                        isPaused: pausedUntil != nil
                    )
                )
                handle(events)
                updateStatusItem(now: now, paused: pausedUntil != nil)
            }
        }
    }

    private func showWelcomeIfNeeded() {
        guard !settings.hasSeenWelcome, engine.phase == .counting else { return }
        welcome.show(
            onTakeBreak: { [weak self] in
                self?.settings.hasSeenWelcome = true
                self?.welcome.hide()
                self?.takeBreakNow()
            },
            onDismiss: { [weak self] in
                self?.dismissWelcome()
            }
        )
        // Don't leave the welcome card lingering forever if it's ignored.
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
            self?.dismissWelcome()
        }
    }

    private func dismissWelcome() {
        guard welcome.isVisible else { return }
        welcome.hide()
        settings.hasSeenWelcome = true
    }

    // MARK: - Offscreen preview rendering (visual checks without screen-capture permission)

    @MainActor
    private func renderPreviews(to directory: String) {
        let dir = URL(fileURLWithPath: directory, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let resting = OverlayModel(
            total: 20,
            startedAt: Date(),
            isStrict: false,
            snoozeAvailable: true,
            snoozeLabel: "2 min",
            tip: "Find something far away and let your focus soften.",
            onSkip: {},
            onSnooze: {}
        )
        let restingExhausted = OverlayModel(
            total: 20,
            startedAt: Date(),
            isStrict: false,
            snoozeAvailable: false,
            snoozeLabel: "2 min",
            tip: "Blink slowly and take an easy breath.",
            onSkip: {},
            onSnooze: {}
        )
        let strict = OverlayModel(
            total: 20,
            startedAt: Date(),
            isStrict: true,
            snoozeAvailable: true,
            snoozeLabel: "2 min",
            tip: "Look out a window if you have one nearby.",
            onSkip: {},
            onSnooze: {}
        )
        let completed = OverlayModel(
            total: 20,
            startedAt: Date(),
            isStrict: false,
            snoozeAvailable: true,
            snoozeLabel: "2 min",
            tip: "",
            onSkip: {},
            onSnooze: {}
        )
        completed.mode = .completed

        let longBreak = OverlayModel(
            total: 300,
            startedAt: Date(),
            isStrict: false,
            snoozeAvailable: true,
            snoozeLabel: "2 min",
            tip: "Stand up, stretch, and let your eyes focus far away.",
            isLongBreak: true,
            onSkip: {},
            onSnooze: {}
        )
        let pill = HeadsUpModel(
            seconds: 10,
            snoozeAvailable: true,
            snoozeLabel: "2 min",
            restSeconds: 20,
            onStartNow: {},
            onSnooze: {}
        )

        save(BreakOverlayView(model: resting).environment(\.colorScheme, .dark),
             size: NSSize(width: 440, height: 320),
             to: dir.appendingPathComponent("overlay-resting.png"))
        save(BreakOverlayView(model: restingExhausted).environment(\.colorScheme, .dark),
             size: NSSize(width: 440, height: 320),
             to: dir.appendingPathComponent("overlay-snooze-used.png"))
        save(BreakOverlayView(model: strict).environment(\.colorScheme, .dark),
             size: NSSize(width: 440, height: 320),
             to: dir.appendingPathComponent("overlay-strict.png"))
        save(BreakOverlayView(model: completed).environment(\.colorScheme, .dark),
             size: NSSize(width: 440, height: 320),
             to: dir.appendingPathComponent("overlay-completed.png"))
        save(BreakOverlayView(model: longBreak).environment(\.colorScheme, .dark),
             size: NSSize(width: 440, height: 320),
             to: dir.appendingPathComponent("overlay-long.png"))
        save(HeadsUpPillView(model: pill).environment(\.colorScheme, .dark),
             size: NSSize(width: 430, height: 62),
             to: dir.appendingPathComponent("pill.png"))
        save(WelcomeView(onTakeBreak: {}, onDismiss: {}).environment(\.colorScheme, .dark),
             size: NSSize(width: 420, height: 244),
             to: dir.appendingPathComponent("welcome.png"))

        // Live NSHostingView snapshots (ImageRenderer cannot draw native controls like
        // segmented pickers, sliders and scroll views).
        let settingsModel = SettingsModel()
        for tab in SettingsTab.allCases {
            settingsModel.tab = tab
            let size = NSSize(width: 600, height: 700)
            let hosting = NSHostingView(rootView: SettingsView(model: settingsModel).environment(\.colorScheme, .dark))
            hosting.frame = NSRect(origin: .zero, size: size)
            let window = NSWindow(
                contentRect: hosting.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            window.orderBack(nil)
            hosting.layoutSubtreeIfNeeded()
            hosting.displayIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.2))
            if let rep = hosting.bitmapImageRepForCachingDisplay(in: hosting.bounds) {
                hosting.cacheDisplay(in: hosting.bounds, to: rep)
                if let data = rep.representation(using: .png, properties: [:]) {
                    try? data.write(to: dir.appendingPathComponent("settings-\(tab.rawValue.lowercased()).png"))
                }
            }
            window.orderOut(nil)
        }
    }

    @MainActor
    private func save<Content: View>(_ view: Content, size: NSSize, to url: URL) {
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(width: size.width, height: size.height)
        renderer.scale = 2
        guard let cgImage = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else { return }
        try? data.write(to: url)
    }

    // MARK: - Preview modes (for screenshots / smoke tests)

    private func runPreview(_ args: [String]) {
        isPreview = true
        statusItem.button?.title = " 19:42"
        let snoozeLabel = self.snoozeLabel

        if args.contains("--preview-pill") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self else { return }
                self.pill.show(
                    seconds: 10,
                    snoozeAvailable: true,
                    snoozeLabel: snoozeLabel,
                    restSeconds: Int(self.settings.restSeconds),
                    onStartNow: {},
                    onSnooze: {}
                )
            }
            return
        }

        let showCompleted = args.contains("--preview-completed")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            self.overlay.show(
                restDuration: self.settings.restSeconds,
                isStrict: false,
                snoozeAvailable: true,
                snoozeLabel: snoozeLabel,
                onSkip: {},
                onSnooze: {}
            )
            if showCompleted {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                    self?.overlay.showCompleted()
                }
            }
        }
    }

    // MARK: - Main loop

    private func applySettingOverrides() {
        context.suppressCalls = settings.suppressCalls
        context.suppressFullscreenMedia = settings.suppressFullscreenMedia
    }

    private func tick() {
        guard !isPreview, NSApp.modalWindow == nil else { return }
        let now = Date()
        expirePauseIfNeeded(now: now)
        let paused = pausedUntil != nil

        if !isDemoMode && engine.phase != .inBreak && engine.config != settings.config {
            engine.config = settings.config
        }
        applySettingOverrides()

        let locked = displayAsleep || context.isScreenLocked()
        let reason: String?
        let suppressed: Bool
        let idle: TimeInterval
        let audioPlaying: Bool
        if paused || locked || engine.phase == .inBreak {
            // Avoid CoreAudio/CMIO/window-list probes while resting, paused or asleep.
            reason = nil
            suppressed = locked
            idle = 0
            audioPlaying = false
        } else {
            let idleSeconds = context.idleSeconds()
            idle = idleSeconds
            // Purpose limitation: camera/microphone/fullscreen context is only inspected when a
            // break is imminent, showing its heads-up, or held/queued. Audio output is only
            // inspected once idle reaches the natural-break reset threshold.
            let needsSuppression = SystemProbe.needsSuppressionCheck(
                phase: engine.phase,
                elapsed: engine.elapsed,
                config: engine.config
            )
            reason = needsSuppression ? context.suppressionReason() : nil
            suppressed = reason != nil
            audioPlaying = SystemProbe.needsAudioCheck(
                idleSeconds: idleSeconds,
                idleReset: engine.config.idleReset
            ) ? context.isAudioPlaying() : false
        }
        lastSuppressionReason = reason

        let events = engine.tick(
            now: now,
            context: TickContext(
                idleSeconds: idle,
                isLocked: locked,
                isSuppressed: suppressed,
                isPaused: paused,
                isAudioPlaying: audioPlaying
            )
        )
        if isDemoMode, now.timeIntervalSince(lastDemoLogAt) >= 1 {
            lastDemoLogAt = now
            let line = String(
                format: "demo tick phase=%@ remaining=%.2fs reason=%@ suppressed=%@ paused=%@ locked=%@ idle=%.1fs\n",
                "\(engine.phase)", engine.remainingToBreak, reason ?? "-",
                "\(suppressed)", "\(paused)", "\(locked)", idle
            )
            FileHandle.standardError.write(Data(line.utf8))
        }
        handle(events)

        if engine.phase != .queued {
            queuedAt = nil
        }

        // The welcome card must not overlap the heads-up pill; a break coming due counts as an
        // implicit dismissal so returning users aren't greeted again.
        if welcome.isVisible, engine.phase != .counting {
            dismissWelcome()
        }

        // Reconcile the heads-up pill with the engine state. This also restores the pill after
        // a manual pause or suppression ends, where no fresh transition event is emitted.
        let wantsPill = engine.phase == .headsUp && !paused && !suppressed
        if wantsPill {
            let snoozeAvailable = engine.isSnoozeAvailable && !settings.strictMode
            if locked {
                // Never leave transient cards over the lock screen.
                overlay.hide()
                pill.hide()
                if welcome.isVisible { dismissWelcome() }
            }
            if pill.isVisible {
                pill.update(
                    seconds: max(1, Int(ceil(engine.remainingToBreak))),
                    snoozeAvailable: snoozeAvailable,
                    restSeconds: Int(engine.upcomingBreakDuration.rounded()),
                    snoozeLabel: snoozeLabel
                )
            } else {
                showHeadsUpPill()
            }
        } else if pill.isVisible {
            pill.hide()
        }

        updateStatusItem(now: now, paused: paused)
        statusItem.button?.toolTip = statusTooltip(now: now, paused: paused, reason: reason)
    }

    private func handle(_ events: [BreakEvent]) {
        for event in events {
            switch event {
            case .headsUpStarted:
                playAlertSound()
            case .headsUpEnded, .queued:
                if event == .queued { queuedAt = Date() }
                pill.hide()
            case .naturalBreak:
                pill.hide()
                overlay.hide()
                queuedAt = nil
                resetNoticeUntil = Date().addingTimeInterval(12)
            case .breakStarted:
                pill.hide()
                welcome.hide()
                presentBreakOverlay()
            case .breakCompleted:
                stats.recordCompleted()
                overlay.showCompleted()
                // Notify that the rest timer finished (same chosen sound/volume as the heads-up).
                playAlertSound()
            case .breakSkipped:
                stats.recordSkipped()
                overlay.hide()
            case .snoozed:
                stats.recordSnoozed()
                pill.hide()
                overlay.hide()
            }
        }
    }

    private func showHeadsUpPill() {
        let seconds = max(1, Int(ceil(engine.remainingToBreak)))
        pill.show(
            seconds: seconds,
            snoozeAvailable: engine.isSnoozeAvailable && !settings.strictMode,
            snoozeLabel: snoozeLabel,
            restSeconds: Int(engine.upcomingBreakDuration.rounded()),
            onStartNow: { [weak self] in self?.takeBreakNow() },
            onSnooze: { [weak self] in self?.snoozeBreak() }
        )
    }

    private func presentBreakOverlay() {
        let duration = engine.currentBreakDuration > 0 ? engine.currentBreakDuration : settings.restSeconds
        overlay.show(
            restDuration: duration,
            isStrict: settings.strictMode,
            snoozeAvailable: engine.isSnoozeAvailable,
            snoozeLabel: snoozeLabel,
            isLongBreak: engine.currentBreakIsLong,
            onSkip: { [weak self] in self?.skipBreak() },
            onSnooze: { [weak self] in self?.snoozeBreak() }
        )
    }

    // MARK: - Actions

    private func takeBreakNow() {
        // Manual break does not cancel an active pause; pauses resume afterwards.
        pill.hide()
        if welcome.isVisible {
            dismissWelcome()
        } else {
            welcome.hide()
        }
        let wasHeadsUp = engine.phase == .headsUp
        let wasInBreak = engine.phase == .inBreak
        let events = engine.startBreakNow(now: Date())
        // A manual start chimes too (the old code was silent unless the exact heads-up fired),
        // but don't double-chime when taking the already-chiming heads-up right away.
        if !wasHeadsUp && !wasInBreak {
            playAlertSound()
        }
        handle(events)
        updateStatusItem(now: Date(), paused: pausedUntil != nil)
    }

    private func playAlertSound(force: Bool = false) {
        guard force || settings.soundEnabled else { return }
        let now = Date()
        if now.timeIntervalSince(lastChimeAt) < 1.5 { return }
        lastChimeAt = now
        soundPlayer.play(settings.alertSound, volume: settings.soundVolume)
    }

    private func notifySettingsChanged() {
        NotificationCenter.default.post(name: .eyePauseSettingsDidChange, object: nil)
    }

    @objc private func settingsDidChange() {
        applySettingOverrides()
        overlay.updateStrict(settings.strictMode)
        if !isDemoMode, engine.phase != .inBreak {
            engine.config = settings.config
        }
        if pill.isVisible {
            pill.update(
                seconds: max(1, Int(ceil(engine.remainingToBreak))),
                snoozeAvailable: engine.isSnoozeAvailable && !settings.strictMode,
                restSeconds: Int(engine.upcomingBreakDuration.rounded()),
                snoozeLabel: snoozeLabel
            )
        }
        lastStatusTitle = ""
        lastStatusSymbol = ""
        updateStatusItem(now: Date(), paused: pausedUntil != nil)
        refreshMenuIfNeeded()
    }

    @objc private func openSettings() {
        showSettings(tab: nil)
    }

    @objc private func openSoundSettings() {
        showSettings(tab: .sounds)
    }

    private func showSettings(tab: SettingsTab?) {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController()
        }
        if let tab {
            settingsWindow?.model.tab = tab
        }
        settingsWindow?.show()
    }

    private func skipBreak() {
        let events = engine.skip(now: Date())
        handle(events)
        updateStatusItem(now: Date(), paused: pausedUntil != nil)
    }

    private func snoozeBreak() {
        guard !settings.strictMode else { return }
        let events = engine.snooze(now: Date())
        guard !events.isEmpty else { return }
        handle(events)
        updateStatusItem(now: Date(), paused: pausedUntil != nil)
    }

    @objc private func takeBreakNowAction() {
        takeBreakNow()
    }

    @objc private func pauseFor(_ sender: NSMenuItem) {
        guard engine.phase != .inBreak else { return }
        let now = Date()
        let target: Date
        if let minutes = sender.representedObject as? Int {
            target = now.addingTimeInterval(Double(minutes) * 60)
        } else {
            let calendar = Calendar.current
            let startOfToday = calendar.startOfDay(for: now)
            let todayNine = calendar.date(bySettingHour: 9, minute: 0, second: 0, of: startOfToday) ?? now
            target = todayNine > now
                ? todayNine
                : (calendar.date(byAdding: .day, value: 1, to: todayNine) ?? now.addingTimeInterval(60 * 60))
        }
        pausedUntil = target
        settings.pausedUntil = target
        pill.hide()
        updateStatusItem(now: now, paused: true)
        statusItem.button?.toolTip = statusTooltip(now: now, paused: true, reason: nil)
    }

    @objc private func resumeReminders() {
        pausedUntil = nil
        settings.pausedUntil = nil
        updateStatusItem(now: Date(), paused: false)
    }

    @objc private func selectInterval(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        let value = Double(minutes)
        // Re-selecting the current interval shouldn't silently wipe progress; "Restart cycle" is explicit.
        if abs(settings.intervalMinutes - value) < 0.01 { return }
        settings.intervalMinutes = value
        if !isDemoMode {
            restartCycleWithCurrentSettings()
        }
        notifySettingsChanged()
    }

    @objc private func selectSnooze(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        settings.snoozeSeconds = Double(minutes) * 60
        notifySettingsChanged()
    }

    @objc private func toggleShowCountdown() {
        settings.showMenuBarCountdown.toggle()
        notifySettingsChanged()
    }

    @objc private func restartCycleAction() {
        guard engine.phase != .inBreak else { return }
        restartCycleWithCurrentSettings()
        refreshMenuIfNeeded()
    }

    @objc private func selectRest(_ sender: NSMenuItem) {
        guard let seconds = sender.representedObject as? Int else { return }
        settings.restSeconds = Double(seconds)
        notifySettingsChanged()
    }

    @objc private func selectIdleReset(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        settings.idleResetSeconds = Double(minutes) * 60
        notifySettingsChanged()
    }

    @objc private func selectLongBreakEvery(_ sender: NSMenuItem) {
        guard let cycles = sender.representedObject as? Int else { return }
        settings.longBreakEvery = cycles
        notifySettingsChanged()
    }

    @objc private func selectLongBreakMinutes(_ sender: NSMenuItem) {
        guard let minutes = sender.representedObject as? Int else { return }
        settings.longBreakMinutes = Double(minutes)
        notifySettingsChanged()
    }

    @objc private func selectAlertSound(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let sound = AlertSound(rawValue: raw) else { return }
        settings.alertSound = sound
        settings.soundEnabled = true
        lastChimeAt = Date()
        soundPlayer.play(sound, volume: settings.soundVolume)
        notifySettingsChanged()
    }

    @objc private func testAlertSound() {
        lastChimeAt = Date()
        soundPlayer.play(settings.alertSound, volume: settings.soundVolume)
    }

    private func restartCycleWithCurrentSettings() {
        if engine.phase == .inBreak {
            // Takes effect when the current break ends (tick() syncs config after the break).
            return
        }
        engine = BreakEngine(config: settings.config, maxTickDelta: 300)
        queuedAt = nil
        resetNoticeUntil = nil
        pill.hide()
        updateStatusItem(now: Date(), paused: pausedUntil != nil)
    }

    @objc private func toggleStrict() {
        settings.strictMode.toggle()
        notifySettingsChanged()
    }

    @objc private func toggleSuppressCalls() {
        settings.suppressCalls.toggle()
        notifySettingsChanged()
    }

    @objc private func toggleSuppressFullscreen() {
        settings.suppressFullscreenMedia.toggle()
        notifySettingsChanged()
    }

    @objc private func toggleSound() {
        settings.soundEnabled.toggle()
        if settings.soundEnabled {
            playAlertSound(force: true)
        }
        notifySettingsChanged()
    }

    @objc private func toggleLoginItem() {
        if LoginItem.status.needsApproval {
            LoginItem.openSystemSettings()
            return
        }
        do {
            let needsApproval = try LoginItem.setEnabled(!LoginItem.status.isOn)
            if needsApproval { LoginItem.openSystemSettings() }
        } catch {
            showAlert(
                title: "Couldn't update “Open at Login”",
                text: "\(error.localizedDescription)\n\nKeep \(AppInfo.displayName) in /Applications and try again."
            )
        }
        notifySettingsChanged()
    }

    private func refreshMenuIfNeeded() {
        statusItem.menu?.update()
    }

    private func showAlert(title: String, text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }

    // MARK: - Status item

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "eye", accessibilityDescription: AppInfo.displayName)
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = " 20:00"
            button.toolTip = "\(AppInfo.displayName) — rest your eyes every 20 minutes"
        }
        lastStatusTitle = " 20:00"
        lastStatusSymbol = "eye"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        statusItem.menu = menu
    }

    private func updateStatusItem(now: Date, paused: Bool) {
        let symbol: String
        let title: String
        let restingNotice = resetNoticeUntil.map { now < $0 } ?? false

        if paused {
            symbol = "pause.circle.fill"
            let remaining = max(0, (pausedUntil ?? now).timeIntervalSince(now))
            title = " Paused " + formatClock(remaining)
        } else if engine.phase == .inBreak {
            symbol = "eye.fill"
            title = " " + formatClock(engine.restRemaining)
        } else if engine.phase == .queued {
            symbol = "eye.slash"
            if let queuedAt {
                let held = max(0, now.timeIntervalSince(queuedAt))
                title = held >= 60 ? " hold " + formatClock(held) : " on hold"
            } else {
                title = " on hold"
            }
        } else if restingNotice {
            symbol = "arrow.counterclockwise"
            title = " Reset"
        } else {
            symbol = "eye"
            title = " " + formatClock(ceil(engine.remainingToBreak))
        }

        let displayTitle = settings.showMenuBarCountdown ? title : ""
        guard displayTitle != lastStatusTitle || symbol != lastStatusSymbol else { return }
        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: symbol, accessibilityDescription: AppInfo.displayName)
            button.imagePosition = .imageLeading
            button.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            button.title = displayTitle
        }
        lastStatusTitle = displayTitle
        lastStatusSymbol = symbol
    }

    private func statusTooltip(now: Date, paused: Bool, reason: String?) -> String {
        let name = AppInfo.displayName
        if paused, let pausedUntil {
            return "\(name) — paused for \(formatClock(max(0, pausedUntil.timeIntervalSince(now))))"
        }
        if engine.phase == .inBreak {
            let kind = engine.currentBreakIsLong ? "long break" : "resting"
            return "\(name) — \(kind), \(max(0, Int(ceil(engine.restRemaining))))s left"
        }
        if engine.phase == .queued {
            if let queuedAt {
                let held = max(0, now.timeIntervalSince(queuedAt))
                if held >= 60 {
                    return "\(name) — break on hold for \(formatClock(held)) (\(reason ?? "busy")). Take a break now from the menu."
                }
            }
            return "\(name) — break on hold (\(reason ?? "busy"))"
        }
        if let until = resetNoticeUntil, now < until {
            return "\(name) — you were away, so the cycle restarted"
        }
        if let reason {
            return "\(name) — next break in \(formatClock(ceil(engine.remainingToBreak))) (will hold during: \(reason))"
        }
        return "\(name) — next break in \(formatClock(ceil(engine.remainingToBreak)))"
    }

    private func formatClock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    private var snoozeLabel: String {
        let seconds = settings.snoozeSeconds
        if seconds >= 60, Int(seconds) % 60 == 0 {
            return "\(Int(seconds) / 60) min"
        }
        return "\(Int(seconds))s"
    }

    // MARK: - Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let now = Date()
        let paused = pausedUntil != nil
        let reason = paused ? nil : lastSuppressionReason

        let header: String
        if paused {
            let remaining = max(0, (pausedUntil ?? now).timeIntervalSince(now))
            header = "Paused — resumes in \(formatClock(remaining))"
        } else if engine.phase == .inBreak {
            let kind = engine.currentBreakIsLong ? "Long break" : "Resting"
            header = "\(kind) — \(max(0, Int(ceil(engine.restRemaining))))s left"
        } else if engine.phase == .queued {
            if let queuedAt {
                let held = max(0, now.timeIntervalSince(queuedAt))
                if held >= 60 {
                    header = "Break on hold for \(formatClock(held)) — \(reason ?? "busy")"
                } else {
                    header = "Break on hold — \(reason ?? "busy")"
                }
            } else {
                header = "Break on hold — \(reason ?? "busy")"
            }
        } else if engine.phase == .headsUp {
            header = "Break in \(max(0, Int(ceil(engine.remainingToBreak))))s — get ready"
        } else if let until = resetNoticeUntil, now < until {
            header = "Away reset — fresh \(formatClock(ceil(engine.remainingToBreak))) cycle"
        } else {
            header = "Next break in \(formatClock(ceil(engine.remainingToBreak)))"
        }
        menu.addItem(disabledItem(header))

        if !paused, engine.phase == .counting, let reason {
            menu.addItem(disabledItem("Holding breaks while: \(reason)"))
        }

        if engine.phase != .inBreak {
            let breakItem = NSMenuItem(
                title: "Take a break now",
                action: #selector(takeBreakNowAction),
                keyEquivalent: ""
            )
            breakItem.target = self
            menu.addItem(breakItem)
        }

        if engine.phase != .inBreak {
            if paused {
                let resumeItem = NSMenuItem(
                    title: "Resume reminders",
                    action: #selector(resumeReminders),
                    keyEquivalent: ""
                )
                resumeItem.target = self
                menu.addItem(resumeItem)
            } else {
                let pauseMenu = NSMenu()
                pauseMenu.autoenablesItems = false
                let choices: [(String, Int?)] = [
                    ("For 15 minutes", 15),
                    ("For 1 hour", 60),
                    ("Until 9:00 AM", nil),
                ]
                for (title, minutes) in choices {
                    let item = NSMenuItem(
                        title: title,
                        action: #selector(pauseFor(_:)),
                        keyEquivalent: ""
                    )
                    item.target = self
                    if let minutes { item.representedObject = minutes }
                    pauseMenu.addItem(item)
                }
                let pauseItem = NSMenuItem(title: "Pause reminders", action: nil, keyEquivalent: "")
                pauseItem.submenu = pauseMenu
                menu.addItem(pauseItem)
            }
        }

        menu.addItem(.separator())

        // Interval submenu
        let intervalMenu = NSMenu()
        intervalMenu.autoenablesItems = false
        for minutes in [10, 15, 20, 30, 45, 60] {
            let item = NSMenuItem(
                title: "Every \(minutes) minutes",
                action: #selector(selectInterval(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = minutes
            item.state = abs(settings.intervalMinutes - Double(minutes)) < 0.01 ? .on : .off
            intervalMenu.addItem(item)
        }
        let intervalItem = NSMenuItem(title: "Break interval", action: nil, keyEquivalent: "")
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)

        // Rest duration submenu
        let restMenu = NSMenu()
        restMenu.autoenablesItems = false
        for seconds in [20, 30, 45, 60] {
            let item = NSMenuItem(
                title: "\(seconds) seconds",
                action: #selector(selectRest(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = seconds
            item.state = abs(settings.restSeconds - Double(seconds)) < 0.01 ? .on : .off
            restMenu.addItem(item)
        }
        let restItem = NSMenuItem(title: "Rest duration", action: nil, keyEquivalent: "")
        restItem.submenu = restMenu
        menu.addItem(restItem)

        // Snooze duration submenu
        let snoozeMenu = NSMenu()
        snoozeMenu.autoenablesItems = false
        let currentSnooze = Int((settings.snoozeSeconds / 60).rounded())
        for minutes in [2, 5, 10] {
            let item = NSMenuItem(
                title: "\(minutes) minutes",
                action: #selector(selectSnooze(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = minutes
            item.state = currentSnooze == minutes ? .on : .off
            snoozeMenu.addItem(item)
        }
        let snoozeItem = NSMenuItem(title: "Snooze duration", action: nil, keyEquivalent: "")
        snoozeItem.submenu = snoozeMenu
        menu.addItem(snoozeItem)

        // Natural-break reset threshold (away time)
        let awayMenu = NSMenu()
        awayMenu.autoenablesItems = false
        let currentResetMinutes = Int((settings.idleResetSeconds / 60).rounded())
        for minutes in [3, 5, 10] {
            let item = NSMenuItem(
                title: "After \(minutes) minutes away",
                action: #selector(selectIdleReset(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = minutes
            item.state = currentResetMinutes == minutes ? .on : .off
            awayMenu.addItem(item)
        }
        let awayItem = NSMenuItem(title: "Away reset", action: nil, keyEquivalent: "")
        awayItem.submenu = awayMenu
        menu.addItem(awayItem)

        // Long break cadence & length
        let longMenu = NSMenu()
        longMenu.autoenablesItems = false
        let currentEvery = settings.longBreakEvery
        for (label, cycles) in [("Off", 0), ("Every 3 cycles", 3), ("Every 4 cycles", 4), ("Every 6 cycles", 6)] {
            let item = NSMenuItem(title: label, action: #selector(selectLongBreakEvery(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = cycles
            item.state = currentEvery == cycles ? .on : .off
            longMenu.addItem(item)
        }
        let longItem = NSMenuItem(title: "Long break", action: nil, keyEquivalent: "")
        longItem.submenu = longMenu
        menu.addItem(longItem)

        let longLengthMenu = NSMenu()
        longLengthMenu.autoenablesItems = false
        let currentLongMinutes = Int(settings.longBreakMinutes.rounded())
        for minutes in [3, 5, 10] {
            let item = NSMenuItem(title: "\(minutes) minutes", action: #selector(selectLongBreakMinutes(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = minutes
            item.state = currentLongMinutes == minutes ? .on : .off
            longLengthMenu.addItem(item)
        }
        let longLengthItem = NSMenuItem(title: "Long break length", action: nil, keyEquivalent: "")
        longLengthItem.submenu = longLengthMenu
        menu.addItem(longLengthItem)

        if engine.phase != .inBreak {
            let restartItem = NSMenuItem(
                title: "Restart this cycle",
                action: #selector(restartCycleAction),
                keyEquivalent: ""
            )
            restartItem.target = self
            menu.addItem(restartItem)
        }

        menu.addItem(.separator())

        menu.addItem(checkboxItem(
            "Strict mode (no skipping)",
            isOn: settings.strictMode,
            action: #selector(toggleStrict)
        ))
        menu.addItem(checkboxItem(
            "Pause while mic/camera is in use",
            isOn: settings.suppressCalls,
            action: #selector(toggleSuppressCalls)
        ))
        menu.addItem(checkboxItem(
            "Pause in fullscreen browsers & presentations",
            isOn: settings.suppressFullscreenMedia,
            action: #selector(toggleSuppressFullscreen)
        ))
        menu.addItem(checkboxItem(
            "Alert sounds",
            isOn: settings.soundEnabled,
            action: #selector(toggleSound)
        ))

        let soundMenu = NSMenu()
        soundMenu.autoenablesItems = false
        let soundGroups: [(String, [AlertSound])] = [
            ("macOS Built-in", AlertSound.systemAvailable),
            ("\(AppInfo.displayName) Originals", SoundPlayer.availableCustomSounds),
        ]
        var addedGroup = false
        for (title, sounds) in soundGroups where !sounds.isEmpty {
            if addedGroup { soundMenu.addItem(.separator()) }
            addedGroup = true
            let header = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            header.isEnabled = false
            soundMenu.addItem(header)
            for sound in sounds {
                let item = NSMenuItem(
                    title: sound.displayName,
                    action: #selector(selectAlertSound(_:)),
                    keyEquivalent: ""
                )
                item.target = self
                item.representedObject = sound.rawValue
                item.state = settings.alertSound == sound ? .on : .off
                soundMenu.addItem(item)
            }
        }
        soundMenu.addItem(.separator())
        let testItem = NSMenuItem(title: "Test sound", action: #selector(testAlertSound), keyEquivalent: "")
        testItem.target = self
        soundMenu.addItem(testItem)
        let soundSettingsItem = NSMenuItem(
            title: "Sound settings…",
            action: #selector(openSoundSettings),
            keyEquivalent: ""
        )
        soundSettingsItem.target = self
        soundMenu.addItem(soundSettingsItem)
        let soundItem = NSMenuItem(
            title: "Alert sound: \(settings.alertSound.displayName)",
            action: nil,
            keyEquivalent: ""
        )
        soundItem.submenu = soundMenu
        menu.addItem(soundItem)

        menu.addItem(checkboxItem(
            "Show countdown in menu bar",
            isOn: settings.showMenuBarCountdown,
            action: #selector(toggleShowCountdown)
        ))

        let login = LoginItem.status
        let loginTitle = login.needsApproval ? "Open at Login (approve in System Settings)" : "Open at Login"
        menu.addItem(checkboxItem(loginTitle, isOn: login.isOn, action: #selector(toggleLoginItem)))

        menu.addItem(.separator())
        menu.addItem(disabledItem(stats.summary))

        let settingsItem = NSMenuItem(
            title: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        let quitItem = NSMenuItem(
            title: "Quit \(AppInfo.displayName)",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quitItem.target = NSApp
        menu.addItem(quitItem)
    }

    private func disabledItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func checkboxItem(_ title: String, isOn: Bool, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.state = isOn ? .on : .off
        return item
    }
}
