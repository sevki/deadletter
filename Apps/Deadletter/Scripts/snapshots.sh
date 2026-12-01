#!/usr/bin/env bash
# Renders every #Preview in the app to PNGs with SnapshotPreviews: runs the
# DeadletterSnapshotTests target of a project generated with
# WITH_SNAPSHOT_TESTS=1 Scripts/generate.sh, on one pinned simulator, and
# collects the images (no JSON sidecars) into <output directory>.
#
#   Apps/Deadletter/Scripts/snapshots.sh <generated project> <output directory>
#
# SNAPSHOT_DEVICE picks the simulator (default "iPhone 17 Pro"). Goldens and
# the images they're compared with must come from the same device, OS and
# Xcode, or every image differs.
set -euo pipefail

project="$(cd "${1:?usage: snapshots.sh <generated project> <output directory>}" && pwd)"
mkdir -p "${2:?usage: snapshots.sh <generated project> <output directory>}"
out="$(cd "$2" && pwd)"
device="${SNAPSHOT_DEVICE:-iPhone 17 Pro}"
export_dir="$(mktemp -d)/export"
mkdir -p "$export_dir"

cd "$project"
xcodebuild -list -workspace Project.xcworkspace
scheme="$(xcodebuild -list -json -workspace Project.xcworkspace | python3 -c '
import json, sys
schemes = json.load(sys.stdin)["workspace"]["schemes"]
# Xcode makes a scheme per test target; the library schemes have no test action.
for preferred in ["DeadletterSnapshotTests", *[s for s in schemes if s.endswith("-Package")]]:
    if preferred in schemes:
        print(preferred)
        break
else:
    raise SystemExit(f"no scheme runs DeadletterSnapshotTests; schemes: {schemes}")
')"
echo "Testing scheme $scheme on $device"

TEST_RUNNER_SNAPSHOTS_EXPORT_DIR="$export_dir" xcodebuild test \
    -workspace Project.xcworkspace -scheme "$scheme" \
    -destination "platform=iOS Simulator,name=$device" \
    -only-testing:DeadletterSnapshotTests \
    -skipPackagePluginValidation -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO

rm -rf "$out"
mkdir -p "$out"
(cd "$export_dir" && find . -name '*.png' -print0 | while IFS= read -r -d '' image; do
    mkdir -p "$out/$(dirname "$image")"
    cp "$image" "$out/$image"
done)
count="$(find "$out" -name '*.png' | wc -l | tr -d ' ')"
echo "Rendered $count snapshots into $out"
[ "$count" -gt 0 ] || { echo "error: no snapshots were rendered" >&2; exit 1; }
