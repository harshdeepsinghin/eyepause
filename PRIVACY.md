# Privacy Policy

**Effective date:** 22 December 2026

EyePause is a local macOS menu-bar utility. It is designed to work without an account, without a
server, and without sending any information off your Mac.

## Short version

- **No data is collected, transmitted, sold, or shared.**
- **No analytics, advertising, crash reporting, or tracking SDKs.**
- **No network code.** EyePause does not make network requests.
- **No account or sign-in.**

## What stays on your Mac

| Data | Where it is stored | Why |
|---|---|---|
| Preferences (timings, sounds, strict mode, suppression toggles, welcome flag, pause expiry) | `UserDefaults` domain `com.eyepause.app` | Remember your settings between launches |
| Daily counts (completed, skipped, snoozed) | Same `UserDefaults` domain | Show today's progress in the menu and roll over at midnight |
| Optional diagnostic log messages | Apple unified logging (`subsystem: com.eyepause.app`) | Troubleshoot sound playback and timing issues locally |

None of this data is uploaded. It never leaves your Mac unless you choose to copy it into a bug
report or screenshot.

## Purpose limitation: what is read, why, and when

EyePause applies **purpose limitation**: each system signal is read only for the feature that
needs it, only when that feature needs it, and only in memory. Nothing from these checks is stored,
logged with app names, or transmitted.

| Signal | Purpose | When accessed | Default / control |
|---|---|---|---|
| Input idle time (`CGEventSource`) | Decide when a long absence counts as a natural break | Each timer tick while counting; not while paused, locked, or resting | Always on; threshold configurable via **Away reset** |
| Screen lock / console state (`CGSessionCopyCurrentDictionary`; only the lock and console keys) | Pause the countdown and keep cards off the lock screen | Each timer tick | Always on |
| Camera and microphone running flags (CoreMediaIO / CoreAudio device or per-process running state) | Hold a break during calls and recordings | **Only when a break is imminent (about 10.5 seconds before it), showing its heads-up, or already held/queued**, and only when call suppression is enabled | **On by default**; turn off in Settings → Breaks or the menu |
| Audio output running flags (CoreAudio) | (a) Keep counting while watching or listening during long idle; (b) identify an audio-playing fullscreen browser as media | (a) **Only after idle reaches the natural-break threshold**; (b) only when a browser is frontmost, a break is imminent/held, and fullscreen suppression is enabled | (a) core away-reset behavior; (b) **on by default**, turn off in Settings → Breaks |
| Fullscreen window bounds and running-app metadata (`NSWorkspace`, `CGWindowListCopyWindowInfo`) | Hold a break during fullscreen media, presentations, and call apps | **Only when a break is imminent, showing its heads-up, or held/queued**, and only when fullscreen suppression is enabled | **On by default**; turn off in Settings → Breaks or the menu |
| Login-item status (`SMAppService`) | Show whether EyePause opens at login | Status is read when menu/settings refresh; registration or unregistration runs only when you toggle **Open at Login** | **Off by default**; explicit opt-in |

These checks read only whether a device or allowlisted application is active, plus transient
window/process metadata used to show a hold reason. App names are never persisted. EyePause does
**not** open microphone or camera capture sessions, does not record audio or video, and does not
capture screen contents. macOS privacy indicators belong to the apps actually using those devices.

## Least privilege by default

- **No TCC permissions requested:** EyePause ships with no microphone, camera, Screen Recording,
  Accessibility, Contacts, Location, Apple Events, or Full Disk Access usage descriptions and does
  not prompt for any of them.
- **No entitlements or extra capabilities:** no network, file-access, device, or automation
  entitlements; no privileged helpers; no launch agents or daemons.
- **No background startup by default:** **Open at Login** is off until you explicitly enable it.
- **Privacy-protective defaults:** call and fullscreen-media suppression are **on** by default,
  and the app is local-only with zero third-party SDKs.
- **On-demand probes:** camera, microphone, fullscreen, and audio checks are gated by
  `SystemProbe` (unit-tested) so they only run for their stated purpose, not continuously while
  you work. Opening the menu reuses the last gated result and never triggers probes on its own.
- **Why not App Sandbox?** macOS App Sandbox blocks the CoreMediaIO device-running query that
  detects whether a camera is in use; enabling it would silently break call/camera suppression.
  EyePause therefore requests no entitlements or temporary exceptions at all rather than adding a
  sandbox exception that would widen access.
- **Enforced in CI:** [`scripts/check-privacy.sh`](scripts/check-privacy.sh) verifies the privacy
  manifest, rejects permission usage descriptions, entitlements, and network/telemetry APIs, and
  checks the privacy-protective defaults on every push and release.

## Alert sounds

- The 14 macOS alert tones are loaded at runtime from `/System/Library/Sounds` on your Mac and are
  not redistributed with EyePause.
- The 16 original EyePause tones are local WAV files bundled inside the app. No audio is streamed
  or downloaded.

## App Store privacy label and privacy manifest

EyePause's privacy nutrition label is **Data Not Collected**:

| Category | Collected? | Linked to you? | Used for tracking? |
|---|---|---|---|
| Contact info, health/fitness, financial info, location, sensitive info, contacts, user content, browsing/search history, identifiers, usage data, diagnostics, purchases, advertising data | No | No | No |

The app bundle includes [`Support/PrivacyInfo.xcprivacy`](Support/PrivacyInfo.xcprivacy), which
declares:

- `NSPrivacyTracking = false`, no tracking domains, and no collected data types.
- One required-reason API: `NSPrivacyAccessedAPICategoryUserDefaults` with reason `CA92.1`
  (reading/writing preferences and daily counters that are accessible only to EyePause).

## Your privacy rights

Because EyePause collects no personal data and has no server, there is nothing for the maintainer
to sell, share, disclose, or transfer. GDPR, UK GDPR, CCPA/CPRA, and similar laws give you rights
to access, correct, delete, or port personal data; EyePause holds none about you. Your local
preferences stay under your control on your Mac and can be removed as described below.

## Removing your data

Quit EyePause, then delete the app and, if you want to remove its local preferences and stats,
run:

```sh
defaults delete com.eyepause.app
```

## Changes

If this policy changes, the updated version will be published in this repository with a new
effective date. Because EyePause collects no personal data, there is no data to export, correct,
or delete on a server.

## Contact

Questions or concerns? Open an issue at
[github.com/harshdeepsinghin/eyepause/issues](https://github.com/harshdeepsinghin/eyepause/issues)
or use the private reporting channel in [SECURITY.md](SECURITY.md) for security matters.
