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
cp "$source_dir/LICENSE" "$resources/LICENSE.txt"
cp "$source_dir/Resources/Daydeck.icns" "$resources/"
cp -R "$source_dir"/Resources/*.lproj "$resources/"

cp "$source_dir/Resources/Info.plist" "$contents/Info.plist"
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
entitlements="$source_dir/Resources/Daydeck.entitlements"
# Apple Weather needs a Developer ID provisioning profile that allows WeatherKit. macOS refuses to open an app that claims
# WeatherKit without one, so the entitlement is added only together with the profile.
provision="$source_dir/Config/Daydeck.provisionprofile"
if [[ "$identity" == "Developer ID Application:"* && -f "$provision" ]]; then
    security cms -D -i "$provision" -o "$stage_dir/profile.plist"
    allowed() { /usr/libexec/PlistBuddy -c "Print :Entitlements:$1" "$stage_dir/profile.plist" 2>/dev/null; }
    bundle="$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$contents/Info.plist")"
    team="$(allowed com.apple.developer.team-identifier)"
    if [[ "$(allowed com.apple.developer.weatherkit)" != true || "$(allowed com.apple.application-identifier)" != "$team.$bundle" ]]; then
        echo "error: Config/Daydeck.provisionprofile does not allow WeatherKit for $bundle." >&2
        exit 1
    fi
    cp "$provision" "$contents/embedded.provisionprofile"
    cp "$entitlements" "$stage_dir/entitlements.plist"
    entitlements="$stage_dir/entitlements.plist"
    /usr/libexec/PlistBuddy -c "Add :com.apple.developer.weatherkit bool true" -c "Add :com.apple.application-identifier string $team.$bundle" \
        -c "Add :com.apple.developer.team-identifier string $team" "$entitlements"
    echo "Apple Weather: on"
fi
"${sign[@]}" --entitlements "$entitlements" "$stage_app"
codesign --verify --deep --strict "$stage_app"
ditto -c -k --keepParent "$stage_app" "$output"
