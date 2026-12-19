#!/bin/bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
output="$source_dir/../Daydeck.zip"
workspace="$source_dir/.build"
if [[ $# -gt 0 ]]; then output="$1"; fi
if [[ -n "${DAYDECK_WORKSPACE:-}" ]]; then workspace="$DAYDECK_WORKSPACE"; fi
cache="$workspace/cache"
mkdir -p "$cache"

stage_dir="$(mktemp -d "${TMPDIR:-/private/tmp}/daydeck-build.XXXXXX")"
stage_app="$stage_dir/Daydeck.app"
contents="$stage_app/Contents"
resources="$contents/Resources"
mkdir -p "$contents/MacOS" "$resources"
bash "$source_dir/Tools/embed-dependencies.sh" "$contents" "$workspace"
cp "$source_dir/Resources/AppleWeather.shortcut" "$resources/"
cp "$source_dir/LICENSE" "$resources/LICENSE.txt"
cp "$source_dir/Resources/Daydeck.icns" "$resources/"

cp "$source_dir/Resources/Info.plist" "$contents/Info.plist"
if node_path="$(command -v node)"; then
    /usr/libexec/PlistBuddy -c "Add :DaydeckNodePath string $node_path" "$contents/Info.plist"
fi
sources=("$source_dir"/Sources/*/*.swift)
xcrun swiftc ${DAYDECK_SWIFT_FLAGS:-} -swift-version 5 -target "$(uname -m)-apple-macosx15.0" \
    -module-cache-path "$cache" -O -o "$contents/MacOS/Daydeck" "${sources[@]}"
xattr -cr "$stage_app"
# A fixed identity keeps macOS permissions across updates. Without one, the build is ad-hoc signed.
identity="${DAYDECK_SIGN_IDENTITY:--}"
if [[ "$identity" == "Developer ID Application:"* ]]; then
    # Notarization needs the hardened runtime and a secure timestamp.
    sign=(codesign --force --options runtime --timestamp --sign "$identity")
else
    sign=(codesign --force --timestamp=none --sign "$identity")
fi
"${sign[@]}" "$contents/Frameworks/MediaRemoteAdapter.framework"
"${sign[@]}" --entitlements "$source_dir/Resources/Daydeck.entitlements" "$stage_app"
codesign --verify --deep --strict "$stage_app"
ditto -c -k --keepParent "$stage_app" "$output"
