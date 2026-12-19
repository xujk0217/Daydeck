#!/bin/bash
# Compiles and runs every check. No network, no accounts, and nothing outside a temporary folder is written.
set -uo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
export TMPDIR="$(cd "$(mktemp -d "${TMPDIR:-/tmp}/daydeck-tests.XXXXXX")" && pwd)"
trap 'rm -rf "$TMPDIR"' EXIT
models="$root/Sources/Models" services="$root/Sources/Services" views="$root/Sources/Views"

# The model check must never read a real Notion token from the keychain.
sed 's/static func read() -> String? {/static func read() -> String? { return nil }\
    static func unusedRead() -> String? {/' "$services/Notion.swift" > "$TMPDIR/Notion.swift"

check() {
    local name="$1"; shift
    local shared=("$models/Localization.swift")
    # This one already compiles every model.
    if [[ "$name" == FocusModel ]]; then shared=(); fi
    if ! xcrun swiftc ${DAYDECK_SWIFT_FLAGS:-} -swift-version 5 -target "$(uname -m)-apple-macosx15.0" -module-cache-path "$TMPDIR/cache" -Onone \
        -o "$TMPDIR/$name" "$root/Tests/${name}Tests.swift" ${shared[@]+"${shared[@]}"} "$@" > "$TMPDIR/$name.log" 2>&1; then
        echo "FAIL $name (build)"; grep error: "$TMPDIR/$name.log"; return 1
    fi
    if "$TMPDIR/$name" > "$TMPDIR/$name.log" 2>&1; then grep -E '^(PASS|SKIPPED)' "$TMPDIR/$name.log" | sed "s/^/$name  /"
    else echo "FAIL $name"; tail -5 "$TMPDIR/$name.log"; return 1; fi
}

check Grid "$models/GridLayout.swift" & jobs=($!)
check Notion "$services/Notion.swift" "$models/NotionDatabase.swift" "$models/TaskTypes.swift" & jobs+=($!)
check FocusLog "$services/Notion.swift" "$models/NotionDatabase.swift" "$models/TaskTypes.swift" "$models/FocusLog.swift" & jobs+=($!)
check FocusModel "$models"/*.swift "$TMPDIR/Notion.swift" "$services/LocalMedia.swift" "$services/Notifier.swift" & jobs+=($!)
check Weather "$services/Weather.swift" "$services/AppleWeather.swift" "$services/CWAWeather.swift" "$services/WeatherSymbol.swift" "$models/TaskTypes.swift" & jobs+=($!)
check Desk "$services/AIUsage.swift" "$services/DeskTools.swift" "$services/LocalMedia.swift" "$services/ShortcutRunner.swift" "$models/TaskTypes.swift" & jobs+=($!)
check Updater "$services/Updater.swift" & jobs+=($!)
check Permission "$services/PermissionBridge.swift" "$services/Notifier.swift" "$views/PermissionViews.swift" "$views/Theme.swift" & jobs+=($!)

python3 "$root/Tests/translations.py" "$TMPDIR" & jobs+=($!)

failed=0
for job in "${jobs[@]}"; do wait "$job" || failed=1; done
exit $failed
