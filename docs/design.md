# EyePause — Design

## Goal
A native macOS menu bar app that reliably reminds you to follow the 20-20-20 rule:
every 20 minutes of active screen time, look 20 feet away for 20 seconds.

## Design principles

- **Noticeable, not disruptive:** a short heads-up pill and a mid-size, non-modal rest card work
  better than full-screen takeovers or reflexive notification spam.
- **Count real screen time:** reading and watching are still screen time. Only genuine time away,
  lock, or sleep should reset the cycle.
- **Be context-aware:** hold reminders during calls, recordings, presentations, and fullscreen
  media instead of fighting for attention.
- **Keep the user in control:** one snooze per cycle, optional strict mode, easy pause, and an
  explicit “Restart this cycle”.
- **Measure rests, not pop-ups:** completed rests are what matter, so the app records those.
- **Local-first and private:** native system frameworks, zero third-party dependencies, no
  account, no network, no analytics.

> EyePause is a general wellness reminder, not a medical device or a treatment for eye disease.

## Chosen design: "B-lite"
- Native Swift (AppKit + SwiftUI), menu bar only (`LSUIElement`), no dependencies.
- Timer counts screen time. Brief input idle while reading or watching does NOT pause or reset it
  (that made breaks silently vanish). 5 min away with no audio playing, 5 min locked, or sleep
  counts as a natural break and resets the cycle with a visible "Reset" notice.
- 10 s heads-up pill before each break: Start now / Snooze; pill sits at screenSaver level.
- Break fires as a 440×320 non-modal panel on the active screen with a 20 s ring, a far-focus tip,
  and a compliment when done. It never covers the whole screen.
- Every 4th cycle is a 5-minute long break (configurable/off), with its own card copy.
- Esc skips once the card has focus (click first, 1.5 s grace). Snooze is once per cycle,
  configurable 2/5/10 min. Strict mode is opt-in in the menu, off by default.
- Suppresses (and holds a due break) during microphone/camera activity and fullscreen
  presentations/video/call apps. Fullscreen browsers only hold while that browser is playing audio.
  Queued break shows a fresh 10 s heads-up once context clears; holds are visible in the menu bar.
- Menu bar shows countdown (or icon only), pause until 15m/1h/9am, restart cycle, interval/rest/
  snooze/long-break/away-reset choices, strict mode, suppression toggles, sound, launch at login,
  and today's completed/skipped/snoozed stats.

## Out of scope
Blink tracking, camera gaze estimation, cloud sync, iOS app, multi-user profiles.

## Refinements after critic review
- Overlay is non-activating and never takes keyboard focus; buttons accept first click. Esc only
  when the card is key and after a 1.5 s grace period.
- Idle detection uses kCGAnyInputEventType (`~0`), not `.null`.
- Lock/display sleep cancels a showing break without logging completion; screen choice follows the
  frontmost app's window instead of the cursor.
- Pause offers 15 min / 1 h / until the next 9:00 AM and persists; status says "Paused".
- Mic detection uses per-process input state on macOS 14.4+; menu states the concrete hold reason.
- First-run welcome card, optional heads-up chime, strict mode propagated to pill and live card,
  explicit defaults suite, midnight stats rollover, login-item approval handling.

## Refinements after adversarial testing and systems/feature review
- Removed the 60 s idle freeze: reading/watching is screen time. Long idle resets only without audio
  playing; audio keeps the countdown running. Locked/sleep always count as away after the threshold.
- Audio output is detected per process (macOS 14.4+) or via default output device (macOS 13).
- Fullscreen browsers hold breaks only while that browser produces audio; media/call/presentation apps
  still hold in fullscreen.
- Long breaks (default every 4 cycles, 5 min), configurable snooze, icon-only menu bar option,
  explicit "Restart this cycle", and no reset when reselecting the current interval.
- Monotonic last-tick clock (backwards clock can't double-count), larger tick clamp in the app so
  main-thread stalls don't lose counted time, `remainingToBreak` returns 0 while queued.
- Pill/welcome never become key (no focus theft); pill/welcome sit above fullscreen once
  `isFloatingPanel` is accounted for; displayless machines no longer crash; completed card is hidden
  on sleep; pause expiry during sleep no longer masks wake reset; ticks pause during modal alerts.
- Idle/CoreAudio/window probes are skipped while paused, locked, or resting; ring renders at 15 Hz.

## Production pass: sounds, Settings, packaging
- Sounds: 30 selectable alert tones — 14 built-in macOS system sounds plus 16 original bundled
  WAV tones (Aurora, Soft Bell, Harp, Kalimba, Marimba, Music Box, Daybreak, Sunrise, Singing
  Bowl, Wind Chimes, Triangle, Dewdrop, Bubble, Rise, Settle, Woodblock) generated
  deterministically by `scripts/make-sounds.swift`. Chimes at the heads-up, manual break starts,
  and when the rest timer finishes (`.breakCompleted`). Selectable by name, grouped in Settings
  and the menu, with per-row preview, volume 0–100%, test action. Playback uses AVAudioPlayer with
  a retained player, explicit file/bundle resolution, Tink/Glass fallback, NSSound.beep() last
  resort, and os.Logger diagnostics. This replaces fire-and-forget `NSSound(named: "Tink")`,
  which was easy to miss, had no preview/testing/volume, and stayed silent for manual breaks and
  completions.
- Version 1.1.0 (build 2); `Support/Sounds` is copied into `Contents/Resources/Sounds` at bundle
  time and the WAV generator runs automatically in `scripts/build-app.sh` if assets are missing.
- Settings window (General / Breaks / Sounds) edits `AppSettings` live and notifies the running
  app; menu and Settings stay in sync; Open at Login is shared through `LoginItem`.
- Single metadata source (`AppInfo`) for name/version/bundle ID; Info.plist adds description,
  copyright, multiple-instances guard, and encryption declaration.
- Release tooling: ad-hoc local build by default, Developer ID hardened-runtime signing +
  optional notarytool submit/staple when configured, universal arm64 + x86_64 release archive,
  zip + SHA-256 artifact, CLI diagnostics.
- Privacy/compliance: bundled `PrivacyInfo.xcprivacy` (no tracking, no collected data, UserDefaults
  reason CA92.1), privacy policy with Data Not Collected mapping, third-party notices, security
  policy, and `scripts/check-privacy.sh` in CI/release.
- Purpose limitation / least privilege: `SystemProbe` gates camera, microphone, fullscreen, and
  audio probes so they only run when the break is imminent/held or (for audio) idle has passed the
  natural-break threshold. No TCC usage descriptions, no entitlements, no network/file-access
  capabilities, no helpers/launch agents; call/fullscreen suppression on and Open at Login off by
  default. App Sandbox is not enabled because it blocks CoreMediaIO camera-running detection; this
  tradeoff is documented in `PRIVACY.md`.
