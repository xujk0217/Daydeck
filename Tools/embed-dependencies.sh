#!/bin/bash
# Downloads the two pinned dependencies and copies them into an app bundle. Used by build.sh and by the Xcode project.
# Usage: Tools/embed-dependencies.sh <App.app/Contents> <workspace>
set -euo pipefail
contents="$1"
workspace="$2"
# Xcode starts scripts without the Homebrew folders.
export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
adapter="$workspace/mediaremote-adapter"
agent="$workspace/whatsmyagentdoing"
adapter_version="9e9dcbe4f05e322a35e818c256b3e960c3a74f28"
agent_version="342e1d77b68c7be25b65870f15839c0cd098fbb4"
resources="$contents/Resources"

if ! command -v cmake >/dev/null; then
    echo "error: CMake is required. Install it with: brew install cmake" >&2
    exit 1
fi
mkdir -p "$workspace"
if [[ ! -d "$adapter" ]]; then
    git clone https://github.com/ungive/mediaremote-adapter.git "$adapter"
    git -C "$adapter" checkout --quiet "$adapter_version"
fi
if [[ ! -d "$agent" ]]; then
    git clone https://github.com/Charonyuu/whatsmyagentdoing.git "$agent"
    git -C "$agent" checkout --quiet "$agent_version"
fi
if [[ "$(git -C "$adapter" rev-parse HEAD)" != "$adapter_version" || "$(git -C "$agent" rev-parse HEAD)" != "$agent_version" ]]; then
    echo "error: Unexpected dependency revision in $workspace. Delete that folder and build again." >&2
    exit 1
fi

# Xcode's own build settings must not leak into this separate build.
env -i HOME="$HOME" PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" cmake -S "$adapter" -B "$workspace/media-build" -DCMAKE_BUILD_TYPE=Release
env -i HOME="$HOME" PATH="$PATH" TMPDIR="${TMPDIR:-/tmp}" cmake --build "$workspace/media-build" --target MediaRemoteAdapter -j 4

mkdir -p "$contents/Frameworks" "$resources/AgentWatcher"
ditto "$workspace/media-build/MediaRemoteAdapter.framework" "$contents/Frameworks/MediaRemoteAdapter.framework"
cp "$adapter/bin/mediaremote-adapter.pl" "$resources/"
cp "$adapter/LICENSE" "$resources/MediaRemoteAdapter-LICENSE.txt"
cp -R "$agent/bin" "$agent/src" "$agent/package.json" "$agent/LICENSE" "$resources/AgentWatcher/"
# Finder attributes on downloaded or copied files would make the signature invalid.
xattr -cr "$contents"
