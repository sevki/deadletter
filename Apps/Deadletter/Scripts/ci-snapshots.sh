#!/usr/bin/env bash
# The Snapshots workflow's steps after rendering, shared by its iOS and
# Android jobs. Renders are in $RUNNER_TEMP/rendered; goldens are in
# $GOLDENS/<platform>.
#
#   ci-snapshots.sh compare <platform>
#       Compares with the goldens: diffs in $RUNNER_TEMP/snapshot-diffs, the
#       summary in the job summary, and a failure if anything changed.
#   ci-snapshots.sh commit <platform> <where they were rendered>
#       Replaces the goldens with the renders, commits and pushes to the
#       workflow's branch.
set -euo pipefail

action="$1"
platform="$2"
goldens="$GOLDENS/$platform"
rendered="$RUNNER_TEMP/rendered"
scripts="$(cd "$(dirname "$0")" && pwd)"

case "$action" in
compare)
    python3 -m venv "$RUNNER_TEMP/venv"
    "$RUNNER_TEMP/venv/bin/pip" install --quiet pillow
    status=0
    "$RUNNER_TEMP/venv/bin/python" "$scripts/compare_snapshots.py" \
        "$goldens" "$rendered" "$RUNNER_TEMP/snapshot-diffs" || status=$?
    {
        echo "## $platform"
        echo
        cat "$RUNNER_TEMP/snapshot-diffs/summary.md"
    } >> "$GITHUB_STEP_SUMMARY"
    exit $status
    ;;
commit)
    where="$3"
    rm -rf "$goldens"
    mkdir -p "$goldens"
    cp -R "$rendered/." "$goldens/"
    git add -A "$goldens"
    if git diff --cached --quiet; then
        echo "The $platform goldens are already up to date." | tee -a "$GITHUB_STEP_SUMMARY"
        exit 0
    fi
    git config user.name "github-actions[bot]"
    git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
    git commit -q -m "Update $platform UI snapshot goldens" -m "Rendered on $where by run ${GITHUB_RUN_ID}."
    # The other platform's job may push first.
    for attempt in 1 2 3 4 5; do
        if git push origin "HEAD:${GITHUB_REF_NAME}"; then
            echo "Committed the $platform goldens to ${GITHUB_REF_NAME}." | tee -a "$GITHUB_STEP_SUMMARY"
            exit 0
        fi
        sleep $((attempt * 5))
        git pull -q --rebase origin "${GITHUB_REF_NAME}"
    done
    echo "Couldn't push the $platform goldens." >&2
    exit 1
    ;;
*)
    echo "usage: $0 compare|commit <platform> [where]" >&2
    exit 2
    ;;
esac
