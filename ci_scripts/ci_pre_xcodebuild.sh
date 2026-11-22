#!/bin/sh
# Xcode Cloud runs this script before each xcodebuild action.
# https://developer.apple.com/documentation/xcode/writing-custom-build-scripts
#
# Debug menu: the code compiles only when the DEBUG_MENU condition is set.
# Debug builds always set it. A Release build sets it only when the workflow sets
# GLISTEN_DEBUG_MENU=YES (App Store Connect > Xcode Cloud > workflow > Environment).
# A workflow that leaves the variable unset, or sets NO, never ships the menu.
#
# Two places carry the flag, because a package target does not see the build
# settings of the app target:
#   1. The app target's Release line in Glisten.xcodeproj/project.pbxproj.
#   2. `let debugMenuInRelease = false` in GlistenPackage/Package.swift.
#
# The committed values must be off. Every build checks them, so a committed "on"
# value fails the build instead of shipping the menu. A YES build turns both on.
#
# To get the same result locally, run this script before a Release build, then
# discard the changes to both files:
#   GLISTEN_DEBUG_MENU=YES ci_scripts/ci_pre_xcodebuild.sh

set -eu

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="${CI_PRIMARY_REPOSITORY_PATH:-$script_dir/..}"
project="$repo_root/Glisten.xcodeproj/project.pbxproj"
manifest="$repo_root/GlistenPackage/Package.swift"

echo "Debug menu (GLISTEN_DEBUG_MENU)..."
case "${GLISTEN_DEBUG_MENU:-}" in
    YES|NO|"") ;;
    *)
        echo "error: GLISTEN_DEBUG_MENU must be YES or NO, got '$GLISTEN_DEBUG_MENU'." >&2
        exit 1
        ;;
esac

# The app target's Release line. The Debug lines differ.
release_off='SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited)";'
release_on='SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG_MENU $(inherited)";'
manifest_off='^let debugMenuInRelease = false$'
manifest_on='^let debugMenuInRelease = true$'

project_off_count="$(grep -cF "$release_off" "$project" || true)"
project_on_count="$(grep -cF "$release_on" "$project" || true)"
manifest_off_count="$(grep -c "$manifest_off" "$manifest" || true)"
manifest_on_count="$(grep -c "$manifest_on" "$manifest" || true)"

# An earlier run of this script in the same checkout already turned both on.
# The Debug line is also "on", so 2 "on" lines means the Release line is on.
if [ "${GLISTEN_DEBUG_MENU:-}" = "YES" ] \
    && [ "$project_off_count" = "0" ] && [ "$project_on_count" = "2" ] \
    && [ "$manifest_off_count" = "0" ] && [ "$manifest_on_count" = "1" ]; then
    echo "GLISTEN_DEBUG_MENU=YES: the Release build already has DEBUG_MENU."
    exit 0
fi

if [ "$project_off_count" != "1" ]; then
    echo "error: expected 1 line '$release_off' in $project, found $project_off_count." >&2
    echo "  The app target's Release configuration must not set DEBUG_MENU." >&2
    exit 1
fi
if [ "$manifest_off_count" != "1" ]; then
    echo "error: expected 1 line 'let debugMenuInRelease = false' in $manifest, found $manifest_off_count." >&2
    exit 1
fi

if [ "${GLISTEN_DEBUG_MENU:-}" != "YES" ]; then
    echo "GLISTEN_DEBUG_MENU is ${GLISTEN_DEBUG_MENU:-unset}: the Release build has no debug menu."
    exit 0
fi

perl -i -pe 's/\QSWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited)";\E/SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG_MENU \$(inherited)";/' "$project"
perl -i -pe 's/^let debugMenuInRelease = false$/let debugMenuInRelease = true/' "$manifest"

if [ "$(grep -cF "$release_on" "$project" || true)" != "2" ] \
    || [ "$(grep -c "$manifest_on" "$manifest" || true)" != "1" ]; then
    echo "error: could not turn on DEBUG_MENU in $project and $manifest." >&2
    exit 1
fi

echo "GLISTEN_DEBUG_MENU=YES: the app and GlistenCore compile with DEBUG_MENU."
