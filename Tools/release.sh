#!/bin/bash
# Builds, notarizes and staples a download that opens without warnings. Needs a paid Apple Developer account. Once:
#   1. Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application
#   2. xcrun notarytool store-credentials daydeck
# Then: Tools/release.sh
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
profile="${DAYDECK_NOTARY_PROFILE:-daydeck}"
identity="$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)"
if [[ -z "$identity" ]]; then
    echo "No Developer ID Application certificate found. See the steps at the top of this file." >&2
    exit 1
fi
version="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$root/Resources/Info.plist")"
mkdir -p "$root/dist"
zip="$root/dist/Daydeck-$version.zip"
DAYDECK_SIGN_IDENTITY="$identity" bash "$root/build.sh" "$zip"
check="$(mktemp -d)"
ditto -x -k "$zip" "$check"
if grep -rlaF "$HOME" "$check"; then
    echo "The files above contain paths from this Mac. Nothing was sent." >&2
    exit 1
fi
rm -rf "$check"
xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
ditto -x -k "$zip" "$work"
xcrun stapler staple "$work/Daydeck.app"
spctl --assess --type execute --verbose "$work/Daydeck.app"
rm "$zip"
ditto -c -k --keepParent "$work/Daydeck.app" "$zip"
shasum -a 256 "$zip"
