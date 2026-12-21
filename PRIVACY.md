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

## System checks EyePause performs

To decide whether a break should be held or counted as a natural break, EyePause reads
system-provided status flags:

- **Input idle time** via `CGEventSource` (whether you are actively using the Mac).
- **Screen lock / console session state** via `CGSessionCopyCurrentDictionary`.
- **Audio output and input activity** via CoreAudio device/process running flags.
- **Camera-in-use state** via CoreMediaIO device running flags.
- **Fullscreen window bounds and running applications** via public window-list and workspace APIs.

These checks only read whether a device or application is active. EyePause does **not** open
microphone or camera capture sessions, does not record audio or video, and does not capture
screen contents. macOS privacy indicators belong to the apps actually using those devices.

## Permissions and login item

- EyePause does **not** request Screen Recording, Accessibility, microphone, camera, Contacts,
  Location, or Full Disk Access permissions.
- **Open at Login** is optional and off unless you enable it. It uses Apple's `SMAppService`
  login-item API. macOS may ask you to approve it in **System Settings → General → Login Items**.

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
