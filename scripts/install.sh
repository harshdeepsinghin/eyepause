#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DEST="/Applications/EyePause.app"

"$ROOT/scripts/build-app.sh"

if pgrep -x EyePause >/dev/null 2>&1; then
    pkill -x EyePause || true
    sleep 1
fi

ditto "$ROOT/dist/EyePause.app" "$DEST"
open "$DEST"
echo "Installed and launched $DEST"
