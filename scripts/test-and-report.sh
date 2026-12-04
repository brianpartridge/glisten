#!/bin/bash
# Runs the package tests and reports the result as a commit status named "tests (agent)".
#
# Usage:
#   scripts/test-and-report.sh          Run the tests for HEAD. Post the status if HEAD is on GitHub.
#   scripts/test-and-report.sh --post   Post the saved result for HEAD. Use it after a push.
#
# The working tree must be clean, so the result belongs to the HEAD commit.
# The result is saved in the git folder, one file for each commit.
#
# Optional environment:
#   GLISTEN_SCRATCH_PATH  The SwiftPM scratch path. The default is the .build folder of the package.
#   GLISTEN_BUILD_LOCK    A lock file. When set, the test run holds it with lockf, so builds run one at a time.
#
# This status is self-reported evidence from the session that ran the tests.
# The "tests" check from .github/workflows/tests.yml is the CI evidence.

set -euo pipefail

readonly context="tests (agent)"

root=$(git rev-parse --show-toplevel)
cd "$root"

mode=run
case "${1:-}" in
    "") ;;
    --post) mode=post ;;
    -h|--help)
        sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
        exit 0
        ;;
    *)
        echo "Unknown argument: $1" >&2
        exit 2
        ;;
esac

if [[ -n "$(git status --porcelain)" ]]; then
    echo "The working tree has changes. Commit them first, so the result belongs to HEAD." >&2
    exit 2
fi

sha=$(git rev-parse HEAD)
report_dir="$(git rev-parse --git-dir)/test-reports"
report="$report_dir/$sha"
mkdir -p "$report_dir"

run_tests() {
    local log state total failed exit_code

    # "tests (agent)" is evidence for the full suite. On Linux, Package.swift leaves out
    # GlistenCore and its tests, so a Linux run is not the full suite.
    if [[ $(uname -s) != Darwin ]]; then
        echo "Run this script on macOS. On $(uname -s), swift test runs only GlistenLogicTests, not the full suite." >&2
        exit 2
    fi

    log=$(mktemp -t glisten-test-log)

    local command=(swift test --package-path "$root/GlistenPackage")
    if [[ -n "${GLISTEN_SCRATCH_PATH:-}" ]]; then
        command+=(--scratch-path "$GLISTEN_SCRATCH_PATH")
    fi
    if [[ -n "${GLISTEN_BUILD_LOCK:-}" ]]; then
        command=(lockf -k -t 7200 "$GLISTEN_BUILD_LOCK" "${command[@]}")
    fi

    echo "Running: ${command[*]}"
    set +e
    "${command[@]}" 2>&1 | tee "$log"
    exit_code=${PIPESTATUS[0]}
    set -e

    # The checkout can change during the lock wait or the run. Then the result does not
    # belong to $sha, so save nothing.
    if [[ $(git rev-parse HEAD) != "$sha" || -n "$(git status --porcelain)" ]]; then
        rm -f "$log"
        echo "HEAD or the working tree changed during the test run. No result saved. Run the script again." >&2
        exit 2
    fi

    # Swift Testing prints one summary line for each test run, for example:
    #   ✔ Test run with 277 tests in 24 suites passed after 19.1 seconds.
    #   ✘ Test run with 437 tests in 52 suites failed after 27.1 seconds with 18 issues (including 17 known issues).
    # On macOS, each test target is one run, so the total is the sum of the lines.
    total=$(sed -nE 's/.*Test run with ([0-9]+) tests?.*/\1/p' "$log" | awk '{ sum += $1 } END { if (NR) print sum }')
    failed=$(grep -E '^✘ Test .* failed after ' "$log" | grep -vc 'Test run with' || true)

    if [[ $exit_code -eq 0 && -n "$total" ]]; then
        state=success
        description="$total tests passed"
    elif [[ -z "$total" ]]; then
        state=failure
        description="The tests did not run. The build failed, or the output has no summary"
    elif [[ $failed -gt 0 ]]; then
        state=failure
        description="$failed of $total tests failed"
    else
        state=failure
        description="The run of $total tests failed with no failed test. See the log"
    fi

    {
        echo "state=$state"
        echo "description=$description"
        echo "tool=$(swift --version 2>/dev/null | head -n 1)"
    } >"$report"

    echo
    echo "Result for $sha: $description"
    if [[ $state != success ]]; then
        echo
        echo "Failed tests:"
        grep -E '^✘ ' "$log" | grep -v 'Test run with' | head -n 40 || true
    fi
    rm -f "$log"
}

# Prints "yes" when GitHub has HEAD and "no" when it does not.
# Returns nonzero for any other error, for example no gh, no sign-in, or no network.
commit_on_github() {
    local output
    if output=$(gh api "repos/{owner}/{repo}/commits/$sha" --silent 2>&1); then
        echo yes
    elif [[ $output == *"No commit found for SHA"* ]]; then
        echo no
    else
        echo "Cannot check HEAD on GitHub: $output" >&2
        return 1
    fi
}

post_status() {
    local state description
    state=$(sed -n 's/^state=//p' "$report")
    description=$(sed -n 's/^description=//p' "$report")
    gh api --method POST "repos/{owner}/{repo}/statuses/$sha" \
        -f state="$state" \
        -f context="$context" \
        -f description="${description:0:140}" \
        --silent
    echo "Posted \"$context\": $state, $description"
}

print_pr_summary() {
    local description
    description=$(sed -n 's/^description=//p' "$report")
    echo
    echo "For the PR body:"
    echo "Tests: \`swift test --package-path GlistenPackage\` on ${sha:0:7}: $description."
}

if [[ $mode == run ]]; then
    run_tests
elif [[ ! -f "$report" ]]; then
    echo "No saved result for $sha. Run scripts/test-and-report.sh first." >&2
    exit 2
fi

# In --post mode a status that is not posted is an error, so the caller can try again.
if ! on_github=$(commit_on_github); then
    echo "No status posted." >&2
    [[ $mode == post ]] && exit 1
elif [[ $on_github == yes ]]; then
    post_status
elif [[ $mode == post ]]; then
    echo "HEAD is not on GitHub. Push first, then run: scripts/test-and-report.sh --post" >&2
    exit 1
else
    echo "HEAD is not on GitHub yet. Push, then run: scripts/test-and-report.sh --post"
fi
print_pr_summary

[[ $(sed -n 's/^state=//p' "$report") == success ]]
