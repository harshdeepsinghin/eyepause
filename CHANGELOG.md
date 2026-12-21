# Changelog

All notable changes to EyePause are documented here. The format is based on
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [1.1.1] - 2026-12-22

### Changed

- **Purpose-limited system probes:** camera, microphone, and fullscreen checks now run only when
  a break is imminent (about 10.5 seconds before), showing its heads-up, or held/queued. Audio
  output is checked for natural-break resets only after idle reaches the away-reset threshold,
  and for a fullscreen browser only while that browser is frontmost and playing audio. Probe
  results stay in memory and are never persisted. Added unit-tested `SystemProbe` policy in
  `EyePauseCore`.
- **Enforced privacy guarantees:** new `scripts/check-privacy.sh` (run in CI and before releases)
  verifies the privacy manifest, rejects permission usage descriptions, entitlements, and
  network/telemetry APIs, checks privacy-protective defaults, and asserts system probes are only
  called from the gated tick (the menu reuses the last gated result and never probes directly).
- Documented purpose limitation, least-privilege defaults, and the App Sandbox tradeoff in
  `PRIVACY.md` and `README.md`.

### Fixed

- Release `.sha256` files now contain only the archive file name, so checksums verify after
  download from any directory.

## [1.1.0] - 2026-12-22

### Added

- **Settings window** with General, Breaks, and Sounds tabs; changes apply live and persist.
- **30 selectable alert sounds**: 14 built-in macOS tones plus 16 original bundled tones (Aurora,
  Soft Bell, Harp, Kalimba, Marimba, Music Box, Daybreak, Sunrise, Singing Bowl, Wind Chimes,
  Triangle, Dewdrop, Bubble, Rise, Settle, Woodblock), grouped in Settings and the menu, with
  per-row preview, volume slider, and Test sound.
- **Rest-finished chime**: the chosen alert sound now plays when the break timer completes as well
  as at the heads-up and on manual break starts.
- **Long breaks** (default every 4th cycle, 5 minutes), configurable snooze, strict mode, optional
  menu-bar countdown, configurable away reset, and explicit **Restart this cycle**.
- **Open at Login** with macOS approval handling via `SMAppService`.
- **Diagnostics**: `--version`, `--help`, `--test-sound [Name]`, `--open-settings`, plus dev flags
  `--demo`, `--preview`, `--preview-completed`, `--preview-pill`, and `--render-preview <dir>`.
- **Release tooling**: universal (arm64 + x86_64) release builds, optional Developer ID hardened
  runtime signing and notarytool submission/stapling, zip + SHA-256 checksum.
- Open-source and compliance files: MIT license, privacy policy, Apple privacy manifest
  (`PrivacyInfo.xcprivacy`), third-party notices, security policy, contributing guide, code of
  conduct, changelog, issue/PR templates, GitHub Actions CI and release workflows.

### Changed

- Centralized product metadata in `AppInfo` and `LoginItem`.
- Expanded `Info.plist` metadata, copyright/license notice, single-instance guard, and encryption
  declaration.
- Alert sound catalog and bundled original tones are now part of the tested `EyePauseCore` module.
- Countdown counts real screen time; brief idle while reading or watching no longer freezes or
  resets it.

### Fixed

- **Sound playback reliability**: replaced fire-and-forget `NSSound(named: "Tink")` with a retained
  `AVAudioPlayer`, explicit system/bundled file resolution, fallback handling, and `os.Logger`
  diagnostics; manual breaks and completions now chime too.
- **Idle/audio behavior**: long idle resets only when no audio is playing; fullscreen browsers
  suppress breaks only while that browser outputs audio.
- **Lock/sleep behavior**: showing breaks are cancelled without being logged as completed; wake
  after an expired pause resets correctly.
- **Window behavior**: pill/welcome/card panel levels above fullscreen, no focus theft, safe
  handling when no display is attached, and modal/tick guards.

## [1.0.0] - 2026-12-20

### Added

- Initial release: native macOS menu-bar 20-20-20 eye-rest reminder with active screen-time
  countdown, 10-second heads-up pill, non-modal 440×320 rest card, snooze, pause, call/fullscreen
  suppression, lock/sleep/away handling, welcome card, daily stats, and unit-tested break engine.

[Unreleased]: https://github.com/harshdeepsinghin/eyepause/compare/v1.1.1...HEAD
[1.1.1]: https://github.com/harshdeepsinghin/eyepause/releases/tag/v1.1.1
[1.1.0]: https://github.com/harshdeepsinghin/eyepause/releases/tag/v1.1.0
[1.0.0]: https://github.com/harshdeepsinghin/eyepause/releases/tag/v1.0.0
