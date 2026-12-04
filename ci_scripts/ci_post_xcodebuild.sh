#!/bin/sh
# Xcode Cloud runs this script after each xcodebuild action.
# https://developer.apple.com/documentation/xcode/writing-custom-build-scripts
#
# For an archive that Xcode Cloud signs for TestFlight, write the "What to Test" text, so
# each TestFlight build shows its branch and commit. Xcode Cloud reads
# TestFlight/WhatToTest.en-US.txt next to the ci_scripts folder.
# https://developer.apple.com/documentation/xcode/including-notes-for-testers-with-a-beta-release-of-your-app

set -eu

if [ -z "${CI_APP_STORE_SIGNED_APP_PATH:-}" ] || [ ! -d "$CI_APP_STORE_SIGNED_APP_PATH" ]; then
    echo "No App Store signed app: no What to Test text."
    exit 0
fi

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="${CI_PRIMARY_REPOSITORY_PATH:-$script_dir/..}"
out_dir="$script_dir/../TestFlight"
mkdir -p "$out_dir"

commit="${CI_COMMIT:-$(git -C "$repo_root" rev-parse HEAD)}"
subject="$(git -C "$repo_root" log -1 --format=%s "$commit" 2>/dev/null || true)"

{
    echo "Branch: ${CI_BRANCH:-${CI_TAG:-unknown}}"
    if [ -n "${CI_PULL_REQUEST_NUMBER:-}" ]; then
        echo "Pull request: #$CI_PULL_REQUEST_NUMBER"
    fi
    echo "Commit: $(printf '%s' "$commit" | cut -c1-7) $subject"
    echo "Workflow: ${CI_WORKFLOW:-unknown}, build ${CI_BUILD_NUMBER:-unknown}"
} >"$out_dir/WhatToTest.en-US.txt"

echo "What to Test:"
cat "$out_dir/WhatToTest.en-US.txt"
