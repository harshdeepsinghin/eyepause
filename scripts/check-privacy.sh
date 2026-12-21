#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

echo "==> Privacy manifest"
plutil -lint Support/PrivacyInfo.xcprivacy >/dev/null
python3 - <<'PY'
import plistlib
from pathlib import Path

manifest = plistlib.loads(Path("Support/PrivacyInfo.xcprivacy").read_bytes())
assert manifest.get("NSPrivacyTracking") is False, "Tracking must be declared false"
assert manifest.get("NSPrivacyTrackingDomains", []) == [], "No tracking domains are allowed"
assert manifest.get("NSPrivacyCollectedDataTypes", []) == [], "No data may be declared collected"
apis = manifest.get("NSPrivacyAccessedAPITypes", [])
assert len(apis) == 1, f"Expected exactly one required-reason API, found {apis}"
assert apis[0].get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults"
assert apis[0].get("NSPrivacyAccessedAPITypeReasons") == ["CA92.1"]
PY

echo "==> No TCC permissions or extra entitlements by default"
python3 - <<'PY'
import plistlib
from pathlib import Path

info = plistlib.loads(Path("Support/Info.plist").read_bytes())
usage_keys = sorted(k for k in info if k.endswith("UsageDescription"))
assert not usage_keys, f"Unexpected permission usage descriptions: {usage_keys}"
assert "NSAppTransportSecurity" not in info, "Unexpected network configuration in Info.plist"
PY
if find Sources Support -name '*.entitlements' -print | grep -q .; then
    echo "Unexpected entitlements file found; review least-privilege impact before adding one." >&2
    exit 1
fi
if grep -RIn 'SMAppService\|\.register()' Sources/EyePause | grep -v 'LoginItem.swift' | grep -q .; then
    echo "Login-item APIs must stay isolated in LoginItem.swift and only run on explicit user action." >&2
    exit 1
fi

echo "==> No network or telemetry APIs in app sources"
if grep -RInE 'URLSession|URLRequest|NSURLConnection|NWConnection|NWListener|NWPathMonitor|CFSocket|CFStream|WKWebView|Telemetry|Analytics|Sentry|Firebase|Mixpanel|Amplitude|Segment|http://|https://' Sources; then
    echo "Network or telemetry API found in Sources." >&2
    exit 1
fi

echo "==> Purpose-limited probe call sites"
python3 - <<'PY'
from pathlib import Path

source = Path("Sources/EyePause/AppDelegate.swift").read_text()
for call, gate in [
    ("context.suppressionReason()", "SystemProbe.needsSuppressionCheck"),
    ("context.isAudioPlaying()", "SystemProbe.needsAudioCheck"),
]:
    calls = source.count(call)
    assert calls == 1, f"Expected exactly one gated {call} call in AppDelegate, found {calls}"
    assert gate in source, f"Missing probe gate {gate} in AppDelegate"
PY
if grep -RIn 'context\.\(suppressionReason\|isAudioPlaying\)()' Sources/EyePause | grep -v 'AppDelegate.swift' | grep -q .; then
    echo "System probes must be invoked only from the gated tick in AppDelegate." >&2
    exit 1
fi

echo "==> Privacy-protective defaults"
grep -q 'Keys.suppressCalls: true' Sources/EyePause/AppSettings.swift
grep -q 'Keys.suppressFullscreenMedia: true' Sources/EyePause/AppSettings.swift

echo "Privacy checks passed."
