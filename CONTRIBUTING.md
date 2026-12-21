# Contributing to EyePause

Thanks for considering a contribution! EyePause is a small, dependency-free native macOS app, and
bug reports, documentation fixes, design suggestions, and focused pull requests are all welcome.

By participating, you agree to follow the [Code of Conduct](CODE_OF_CONDUCT.md).

## Ways to help

- **Report a bug:** use the bug report issue template and include your macOS version, EyePause
  version, and reproduction steps.
- **Request a feature:** open a feature request issue and describe the problem you want solved.
- **Improve the app or docs:** open a pull request.
- **Report a security issue:** follow [SECURITY.md](SECURITY.md) instead of opening a public issue.
- **Share the project:** stars and honest feedback help other people find it.

## Development setup

Requirements:

- macOS 13 Ventura or later
- Xcode or Xcode Command Line Tools with Swift 5.9+ (Swift 6 is fine)
- No third-party dependencies, package managers, or network access are required

```sh
git clone https://github.com/harshdeepsinghin/eyepause.git
cd eyepause

./scripts/test.sh          # run the test suite
./scripts/build-app.sh     # build dist/EyePause.app
./scripts/install.sh       # build, install to /Applications, launch
```

`scripts/test.sh` works with Command Line Tools only by passing the swift-testing macro plugin
paths when needed. On a full Xcode install, plain `swift test` also works.

## Project layout

- `Sources/EyePauseCore/` — pure state machine and sound catalog; covered by unit tests.
- `Sources/EyePause/` — AppKit/SwiftUI app, system probes, sound player, settings, stats.
- `Tests/EyePauseCoreTests/` — swift-testing suites.
- `Support/` — `Info.plist`, icon, generated WAV tones.
- `scripts/` — test, build, icon/sound generators, install, release.
- `docs/` — design notes, release guide, screenshots.

## Guidelines

- **Keep it native and small.** Use Apple frameworks only. Do not add third-party dependencies
  without discussing the need in an issue first.
- **Keep the core testable.** Timing/state logic belongs in `EyePauseCore` with unit tests in
  `Tests/EyePauseCoreTests/`. Add a test that fails first, then make it pass.
- **Respect privacy and purpose limitation.** No analytics, telemetry, network calls, accounts,
  or background uploads. Any new system probe must read only the minimum status needed, be gated
  so it runs only when its feature needs it, avoid requesting TCC permissions or entitlements,
  and be documented in [PRIVACY.md](PRIVACY.md).
- **Keep it calm.** EyePause should be noticeable without stealing focus, interrupting calls, or
  nagging. Avoid full-screen takeovers and blocking dialogs.
- **Accessibility matters.** Give new controls clear labels, sensible keyboard behavior, and
  readable contrast in both light and dark mode.
- **Update docs.** User-visible changes should update `README.md`, `CHANGELOG.md` (under
  `Unreleased`), and relevant screenshots/docs.
- **Keep generated assets reproducible.** If you change a tone or the icon, update its generator
  script rather than hand-editing the binary asset.

## Pull request checklist

- [ ] The change is focused and has a clear rationale.
- [ ] `./scripts/test.sh` passes.
- [ ] `./scripts/check-privacy.sh` passes.
- [ ] `./scripts/build-app.sh` succeeds.
- [ ] User-facing behavior was smoke-tested (for example with `--demo`, `--open-settings`, or
      `--render-preview <dir>`).
- [ ] Documentation and `CHANGELOG.md` are updated when needed.
- [ ] No personal paths, secrets, signing certificates, or private data are included.

## Commit and PR style

Small, descriptive commits are appreciated (for example `fix: play completion chime when rest
finishes`). In the pull request, explain **what** changed, **why**, and **how you verified it**.
Screenshots are welcome for UI changes.

## License

By contributing, you agree that your contributions are licensed under the project's
[MIT License](LICENSE).
