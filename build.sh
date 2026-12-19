#!/bin/bash
set -euo pipefail

source_dir="$(cd "$(dirname "$0")" && pwd)"
output="$source_dir/../Daydeck.zip"
workspace="$source_dir/.build"
if [[ $# -gt 0 ]]; then output="$1"; fi
if [[ -n "${DAYDECK_WORKSPACE:-}" ]]; then workspace="$DAYDECK_WORKSPACE"; fi
cache="$workspace/cache"
adapter="$workspace/mediaremote-adapter"
agent="$workspace/whatsmyagentdoing"
adapter_version="9e9dcbe4f05e322a35e818c256b3e960c3a74f28"
agent_version="342e1d77b68c7be25b65870f15839c0cd098fbb4"
mkdir -p "$workspace" "$cache"

if [[ ! -d "$adapter" ]]; then
    git clone https://github.com/ungive/mediaremote-adapter.git "$adapter"
    git -C "$adapter" checkout "$adapter_version"
fi
if [[ ! -d "$agent" ]]; then
    git clone https://github.com/Charonyuu/whatsmyagentdoing.git "$agent"
    git -C "$agent" checkout "$agent_version"
fi
if [[ "$(git -C "$adapter" rev-parse HEAD)" != "$adapter_version" || "$(git -C "$agent" rev-parse HEAD)" != "$agent_version" ]]; then
    echo "Unexpected dependency revision in $workspace. Use a clean DAYDECK_WORKSPACE." >&2
    exit 1
fi

cmake -S "$adapter" -B "$workspace/media-build" -DCMAKE_BUILD_TYPE=Release
cmake --build "$workspace/media-build" --target MediaRemoteAdapter -j 4

stage_dir="$(mktemp -d "${TMPDIR:-/private/tmp}/daydeck-build.XXXXXX")"
stage_app="$stage_dir/Daydeck.app"
contents="$stage_app/Contents"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Resources/AgentWatcher"
resources="$contents/Resources"
ditto "$workspace/media-build/MediaRemoteAdapter.framework" "$contents/Frameworks/MediaRemoteAdapter.framework"
cp "$adapter/bin/mediaremote-adapter.pl" "$resources/"
cp "$source_dir/Resources/AppleWeather.shortcut" "$resources/"
cp "$adapter/LICENSE" "$resources/MediaRemoteAdapter-LICENSE.txt"
cp -R "$agent/bin" "$agent/src" "$agent/package.json" "$agent/LICENSE" "$resources/AgentWatcher/"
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
