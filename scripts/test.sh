#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

# On CommandLineTools-only installs, SwiftPM sometimes omits the swift-testing macro plugin
# paths. Pass them explicitly when the plugin exists; otherwise plain `swift test` is enough.
DEV_DIR="$(xcode-select -p)"
HOST_PLUGINS="$DEV_DIR/usr/lib/swift/host/plugins"
if [[ -d "$HOST_PLUGINS/testing" && -x "$DEV_DIR/usr/bin/swift-plugin-server" ]]; then
    exec swift test \
        -Xswiftc -plugin-path -Xswiftc "$HOST_PLUGINS" \
        -Xswiftc -external-plugin-path \
        -Xswiftc "$HOST_PLUGINS/testing#$DEV_DIR/usr/bin/swift-plugin-server"
else
    exec swift test
fi
