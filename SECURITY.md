# Security Policy

## Supported versions

| Version | Supported |
|---|---|
| 1.1.x | Yes |
| 1.0.x and older | No |

## Reporting a vulnerability

Please **do not** open a public issue for security problems.

Use GitHub's private vulnerability reporting:

1. Go to the repository's **Security** tab.
2. Choose **Report a vulnerability**.
3. Include the affected version, macOS version, steps to reproduce, potential impact, and any
   proof-of-concept details you can share safely.

If private reporting is unavailable, open a minimal issue asking the maintainer for a private
channel without including vulnerability details.

This is a volunteer-run project, so response times are best-effort. Please allow time for a fix
and release before public disclosure.

## Scope

In scope:

- The EyePause app source, scripts, build/release tooling, and GitHub workflows in this repository.
- Local privilege, data-exposure, or code-execution issues caused by EyePause.
- Supply-chain issues in the repository's own build or release process.

Out of scope:

- Vulnerabilities in macOS, Apple system frameworks, or third-party apps.
- Issues requiring a jailbroken or already-compromised machine.
- Social engineering, physical access, or denial-of-service against your own Mac.
- Reports generated solely by automated scanners without a practical impact description.

## Safe harbor

Good-faith research that respects users' privacy and avoids data destruction, service disruption,
or public disclosure before a fix is coordinated will not be pursued by the maintainer.
