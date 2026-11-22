#!/bin/sh
# Xcode Cloud runs this script before each xcodebuild action.
# https://developer.apple.com/documentation/xcode/writing-custom-build-scripts
#
# The debug menu is compiled when the DEBUG_MENU condition is set. The Debug
# configuration always sets it. To add it to a Release build, set the
# GLISTEN_DEBUG_MENU environment variable to any value in the Xcode Cloud workflow.
# This script then adds DEBUG_MENU to the Release configuration of the app target.
#
# You can also run this script locally before a Release build:
#   GLISTEN_DEBUG_MENU=1 ci_scripts/ci_pre_xcodebuild.sh

set -eu

if [ -z "${GLISTEN_DEBUG_MENU:-}" ]; then
    echo "GLISTEN_DEBUG_MENU is not set. The Release build has no debug menu."
    exit 0
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
project="${CI_PRIMARY_REPOSITORY_PATH:-$script_dir/..}/Glisten.xcodeproj/project.pbxproj"

# The app target's Release configuration has this exact line. The Debug lines differ.
release_line='SWIFT_ACTIVE_COMPILATION_CONDITIONS = "$(inherited)";'
debug_menu_line='SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG_MENU $(inherited)";'

count="$(grep -cF "$release_line" "$project" || true)"
debug_menu_count="$(grep -cF "$debug_menu_line" "$project" || true)"
if [ "$count" = "0" ] && [ "$debug_menu_count" = "2" ]; then
    echo "GLISTEN_DEBUG_MENU is set. The Release build already has DEBUG_MENU."
    exit 0
fi
if [ "$count" != "1" ]; then
    echo "error: expected 1 Release line '$release_line' in $project, found $count." >&2
    exit 1
fi

sed -i '' "s/SWIFT_ACTIVE_COMPILATION_CONDITIONS = \"\$(inherited)\";/SWIFT_ACTIVE_COMPILATION_CONDITIONS = \"DEBUG_MENU \$(inherited)\";/" "$project"

if ! grep -qF "$debug_menu_line" "$project"; then
    echo "error: could not add DEBUG_MENU to $project." >&2
    exit 1
fi

echo "GLISTEN_DEBUG_MENU is set. Added DEBUG_MENU to the Release build."
