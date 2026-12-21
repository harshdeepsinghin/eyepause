import AppKit
import Combine
import EyePauseCore
import SwiftUI

extension Notification.Name {
    static var eyePauseSettingsDidChange: Notification.Name {
        Notification.Name(AppInfo.bundleID + ".settingsDidChange")
    }
}

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case breaks = "Breaks"
    case sounds = "Sounds"

    var id: String { rawValue }
}

/// Bridges SwiftUI controls in the Settings window to `AppSettings` and tells the running app
/// (and other open views) when a value changed.
final class SettingsModel: ObservableObject {
    let settings = AppSettings.shared
    private var cancellables = Set<AnyCancellable>()

    @Published var tab: SettingsTab = .general

    init() {
        NotificationCenter.default.publisher(for: .eyePauseSettingsDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &cancellables)
    }

    func refresh() {
        objectWillChange.send()
    }

    func notifyChanged() {
        NotificationCenter.default.post(name: .eyePauseSettingsDidChange, object: nil)
    }

    func binding<Value>(_ keyPath: ReferenceWritableKeyPath<AppSettings, Value>) -> Binding<Value> {
        Binding(
            get: { self.settings[keyPath: keyPath] },
            set: { value in
                self.settings[keyPath: keyPath] = value
                self.notifyChanged()
            }
        )
    }

    var loginStatus: LoginItem.Status { LoginItem.status }

    func setLoginEnabled(_ enabled: Bool) {
        do {
            let needsApproval = try LoginItem.setEnabled(enabled)
            if needsApproval { LoginItem.openSystemSettings() }
        } catch {
            presentAlert(
                title: "Couldn't update “Open at Login”",
                text: "\(error.localizedDescription)\n\nKeep \(AppInfo.displayName) in /Applications and try again."
            )
        }
        refresh()
        notifyChanged()
    }

    func setSoundEnabled(_ enabled: Bool) {
        settings.soundEnabled = enabled
        if enabled { preview() }
        notifyChanged()
    }

    func selectSound(_ sound: AlertSound) {
        settings.alertSound = sound
        // Choosing an alert sound is an explicit request to hear it, so turn sounds on too.
        if !settings.soundEnabled { settings.soundEnabled = true }
        preview(sound)
        notifyChanged()
    }

    func preview(_ sound: AlertSound? = nil) {
        SoundPlayer.shared.play(sound ?? settings.alertSound, volume: settings.soundVolume)
    }

    func volumePercentText(_ volume: Double) -> String {
        "\(Int((volume * 100).rounded()))%"
    }

    private func presentAlert(title: String, text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        alert.alertStyle = .informational
        alert.addButton(withTitle: "OK")
        alert.runModal()
    }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    private let accent = Color(red: 0.10, green: 0.62, blue: 0.53)

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            Group {
                switch model.tab {
                case .general: generalTab
                case .breaks: breaksTab
                case .sounds: soundsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(minWidth: 560, minHeight: 600)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: - Header

    private var header: some View {
        VStack(spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 42, height: 42)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(AppInfo.displayName) Settings")
                        .font(.system(size: 19, weight: .semibold, design: .rounded))
                    Text("Twenty minutes of screen time, twenty seconds looking twenty feet away.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 12)
            }
            Picker("Section", selection: $model.tab) {
                ForEach(SettingsTab.allCases) { tab in
                    Text(tab.rawValue).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 300)
        }
        .padding(.horizontal, 22)
        .padding(.top, 16)
        .padding(.bottom, 14)
    }

    // MARK: - General

    private var generalTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                card("Menu Bar") {
                    toggleRow(
                        "Show countdown in menu bar",
                        subtitle: "Turn this off to show only the eye icon and keep the countdown in the tooltip.",
                        isOn: model.binding(\.showMenuBarCountdown)
                    )
                }

                card("Startup") {
                    toggleRow(
                        "Open at Login",
                        subtitle: "Start \(AppInfo.displayName) automatically when you log in.",
                        isOn: Binding(
                            get: { model.loginStatus.isOn },
                            set: { model.setLoginEnabled($0) }
                        )
                    )
                    if model.loginStatus.needsApproval {
                        HStack(alignment: .center, spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("macOS needs you to allow \(AppInfo.displayName) in Login Items.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer(minLength: 8)
                            Button("Open Login Items…") {
                                LoginItem.openSystemSettings()
                            }
                        }
                    }
                }

                card("About") {
                    HStack(alignment: .top, spacing: 12) {
                        Image(nsImage: NSApp.applicationIconImage)
                            .resizable()
                            .frame(width: 36, height: 36)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(AppInfo.displayName)
                                .font(.system(size: 14, weight: .semibold))
                            Text(AppInfo.versionString)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            Text("Evidence-based 20-20-20 eye breaks in your menu bar. Native Swift, no account, no network, no analytics — all timings, sounds and daily counts stay on this Mac.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.top, 2)
                        }
                    }
                }
            }
            .padding(22)
        }
    }

    // MARK: - Breaks

    private var breaksTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                card("Reminder rhythm") {
                    pickerRow("Break interval", subtitle: "Screen time between breaks.") {
                        Picker("Break interval", selection: model.binding(\.intervalMinutes)) {
                            ForEach([10.0, 15.0, 20.0, 30.0, 45.0, 60.0], id: \.self) { minutes in
                                Text("Every \(Int(minutes)) minutes").tag(minutes)
                            }
                        }
                        .labelsHidden()
                    }
                    pickerRow("Rest duration", subtitle: "How long each short break lasts.") {
                        Picker("Rest duration", selection: model.binding(\.restSeconds)) {
                            ForEach([20.0, 30.0, 45.0, 60.0], id: \.self) { seconds in
                                Text("\(Int(seconds)) seconds").tag(seconds)
                            }
                        }
                        .labelsHidden()
                    }
                    pickerRow("Snooze", subtitle: "Once per cycle; unavailable in strict mode.") {
                        Picker("Snooze", selection: model.binding(\.snoozeSeconds)) {
                            ForEach([120.0, 300.0, 600.0], id: \.self) { seconds in
                                Text("\(Int(seconds / 60)) minutes").tag(seconds)
                            }
                        }
                        .labelsHidden()
                    }
                    caption("Every break is preceded by a 10-second heads-up pill with Now and Snooze buttons.")
                }

                card("Long breaks") {
                    pickerRow("Cadence", subtitle: "A longer step-away break after a number of completed cycles.") {
                        Picker("Cadence", selection: model.binding(\.longBreakEvery)) {
                            ForEach([0, 3, 4, 6], id: \.self) { cycles in
                                Text(cycles == 0 ? "Off" : "Every \(cycles) cycles").tag(cycles)
                            }
                        }
                        .labelsHidden()
                    }
                    pickerRow("Length", subtitle: "Shown as a non-modal card with its own pace and tips.") {
                        Picker("Length", selection: model.binding(\.longBreakMinutes)) {
                            ForEach([3.0, 5.0, 10.0], id: \.self) { minutes in
                                Text("\(Int(minutes)) minutes").tag(minutes)
                            }
                        }
                        .labelsHidden()
                        .disabled(model.settings.longBreakEvery == 0)
                        .opacity(model.settings.longBreakEvery == 0 ? 0.45 : 1)
                    }
                }

                card("Away reset") {
                    pickerRow("Count as a natural break", subtitle: "No input and no audio playing, a locked screen, or sleep for this long starts a fresh cycle.") {
                        Picker("Away reset", selection: model.binding(\.idleResetSeconds)) {
                            ForEach([180.0, 300.0, 600.0], id: \.self) { seconds in
                                Text("After \(Int(seconds / 60)) minutes").tag(seconds)
                            }
                        }
                        .labelsHidden()
                    }
                    caption("Reading, thinking or playing audio keeps counting as screen time, so breaks don't silently disappear.")
                }

                card("Behavior") {
                    toggleRow(
                        "Strict mode",
                        subtitle: "No Skip, Esc or Snooze — the break card stays until the ring finishes.",
                        isOn: model.binding(\.strictMode)
                    )
                    toggleRow(
                        "Pause while mic or camera is in use",
                        subtitle: "Hold a due break during calls, recordings and voice input (per-process detection on macOS 14.4+).",
                        isOn: model.binding(\.suppressCalls)
                    )
                    toggleRow(
                        "Pause in fullscreen media & presentations",
                        subtitle: "Always holds for video players, Keynote/PowerPoint and call apps; fullscreen browsers only while that browser plays audio.",
                        isOn: model.binding(\.suppressFullscreenMedia)
                    )
                    caption("A held break shows a fresh 10-second heads-up as soon as you leave the call, video or presentation.")
                }
            }
            .padding(22)
        }
    }

    // MARK: - Sounds

    private var soundsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                card("Alert sound") {
                    toggleRow(
                        "Play a sound",
                        subtitle: "Chimes at the heads-up, when you start a break manually, and when the rest timer finishes.",
                        isOn: Binding(
                            get: { model.settings.soundEnabled },
                            set: { model.setSoundEnabled($0) }
                        )
                    )
                    HStack(spacing: 12) {
                        Image(systemName: "speaker.fill")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                        Slider(
                            value: model.binding(\.soundVolume),
                            in: 0...1,
                            onEditingChanged: { editing in
                                if !editing { model.preview() }
                            }
                        )
                        Image(systemName: "speaker.wave.3.fill")
                            .foregroundStyle(.secondary)
                            .font(.system(size: 12))
                        Text(model.volumePercentText(model.settings.soundVolume))
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 42, alignment: .trailing)
                    }
                    caption("Volume is independent of your system alert volume; the Mac's output volume still applies.")
                }

                card("Choose a sound") {
                    caption(
                        "Click a name to select and hear it. \(AlertSound.systemAvailable.count) built-in macOS tones plus \(SoundPlayer.availableCustomSounds.count) original \(AppInfo.displayName) tones bundled — no downloads."
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        soundSection("macOS built-in", sounds: AlertSound.systemAvailable)
                        soundSection("\(AppInfo.displayName) originals", sounds: SoundPlayer.availableCustomSounds)
                    }
                    .padding(.top, 2)
                    HStack {
                        Button {
                            model.preview()
                        } label: {
                            Label("Test \(model.settings.alertSound.displayName)", systemImage: "play.fill")
                        }
                        .controlSize(.regular)
                        Spacer()
                        Text(model.settings.soundEnabled ? "Sounds are on" : "Sounds are off — previews still play")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 6)
                }
            }
            .padding(22)
        }
    }

    @ViewBuilder
    private func soundSection(_ title: String, sounds: [AlertSound]) -> some View {
        if !sounds.isEmpty {
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(0.6)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 10)
                    .padding(.top, 10)
                    .padding(.bottom, 2)
                ForEach(sounds) { sound in
                    soundRow(sound)
                }
            }
        }
    }

    private func soundRow(_ sound: AlertSound) -> some View {
        let selected = model.settings.alertSound == sound
        return HStack(spacing: 8) {
            Button {
                model.selectSound(sound)
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(selected ? accent : Color.secondary.opacity(0.55))
                        .frame(width: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(sound.displayName)
                            .font(.system(size: 13, weight: selected ? .semibold : .regular))
                            .foregroundStyle(.primary)
                        Text(sound.tone)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel("\(sound.displayName), \(sound.tone)")
            .accessibilityAddTraits(selected ? [.isSelected] : [])

            Button {
                model.preview(sound)
            } label: {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 19))
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
            .help("Preview \(sound.displayName)")
            .accessibilityLabel("Preview \(sound.displayName)")
        }
        .padding(.vertical, 6)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? accent.opacity(0.12) : Color.clear)
        )
    }

    // MARK: - Building blocks

    private func card<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title.uppercased())
                .font(.system(size: 10.5, weight: .semibold))
                .tracking(0.7)
                .foregroundStyle(.secondary)
            content()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color(nsColor: .controlBackgroundColor))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }

    private func toggleRow(_ title: String, subtitle: String? = nil, isOn: Binding<Bool>) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            Toggle("", isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }

    private func pickerRow<Control: View>(
        _ title: String,
        subtitle: String? = nil,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 13))
                if let subtitle {
                    Text(subtitle)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control()
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 180)
        }
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

final class SettingsWindowController: NSWindowController {
    let model = SettingsModel()

    init() {
        let hosting = NSHostingController(rootView: SettingsView(model: model))
        let window = NSWindow(contentViewController: hosting)
        window.title = "\(AppInfo.displayName) Settings"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 600, height: 700))
        window.minSize = NSSize(width: 560, height: 600)
        window.isReleasedWhenClosed = false
        window.tabbingMode = .disallowed
        super.init(window: window)
        let autosaveName = AppInfo.bundleID + ".settings"
        if !window.setFrameUsingName(autosaveName) {
            window.center()
        }
        window.setFrameAutosaveName(autosaveName)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        model.refresh()
        NSApp.activate(ignoringOtherApps: true)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }
}
