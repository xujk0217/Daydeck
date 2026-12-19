#!/bin/bash
# Redraws Resources/Daydeck.icns and Docs/images/icon.png from Tools/icon.swift.
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
work="$(mktemp -d "${TMPDIR:-/tmp}/daydeck-icon.XXXXXX")"
trap 'rm -rf "$work"' EXIT
xcrun swiftc ${DAYDECK_SWIFT_FLAGS:-} -parse-as-library -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
    -module-cache-path "$work/cache" -o "$work/icon" "$root/Tools/icon.swift"
mkdir "$work/Daydeck.iconset"
"$work/icon" "$work"
iconutil -c icns "$work/Daydeck.iconset" -o "$root/Resources/Daydeck.icns"
mkdir -p "$root/Docs/images"
cp "$work/icon.png" "$root/Docs/images/icon.png"
