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
work="$(mktemp -d)"
export_dir="$work/export"
result_bundle="$work/Snapshots.xcresult"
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

# SnapshotPreviews writes PNGs to SNAPSHOTS_EXPORT_DIR when the test runner
# sees it: TEST_RUNNER_ is how xcodebuild forwards a variable to the runner,
# SIMCTL_CHILD_ how simctl forwards one into the simulator. Without it, each
# snapshot is a test attachment instead, so the result bundle is kept too.
TEST_RUNNER_SNAPSHOTS_EXPORT_DIR="$export_dir" SIMCTL_CHILD_SNAPSHOTS_EXPORT_DIR="$export_dir" xcodebuild test \
    -workspace Project.xcworkspace -scheme "$scheme" \
    -destination "platform=iOS Simulator,name=$device" \
    -only-testing:DeadletterSnapshotTests \
    -resultBundlePath "$result_bundle" \
    -skipPackagePluginValidation -skipMacroValidation \
    CODE_SIGNING_ALLOWED=NO

rm -rf "$out"
mkdir -p "$out"
if [ -n "$(find "$export_dir" -name '*.png' -print -quit)" ]; then
    echo "Collecting the exported snapshots"
    (cd "$export_dir" && find . -name '*.png' -print0 | while IFS= read -r -d '' image; do
        mkdir -p "$out/$(dirname "$image")"
        cp "$image" "$out/$image"
    done)
else
    # The attachments keep SnapshotPreviews' file name (without .png) as
    # their name; xcresulttool adds an index and a UUID, removed here.
    echo "No exported snapshots; extracting the test attachments from the result bundle"
    xcrun xcresulttool export attachments --path "$result_bundle" --output-path "$work/attachments"
    python3 - "$work/attachments" "$out" <<'EOF'
import json, os, re, shutil, sys

source, out = sys.argv[1], sys.argv[2]
with open(os.path.join(source, "manifest.json")) as file:
    manifest = json.load(file)
for test in manifest:
    for attachment in test.get("attachments", []):
        exported = attachment["exportedFileName"]
        if not exported.lower().endswith(".png"):
            continue
        name = attachment.get("suggestedHumanReadableName") or exported
        name = re.sub(r"(_\d+)?_[0-9A-Fa-f-]{36}(?=\.png$)", "", name)
        if not name.endswith(".png"):
            name += ".png"
        target = os.path.join(out, name)
        os.makedirs(os.path.dirname(target), exist_ok=True)
        shutil.copyfile(os.path.join(source, exported), target)
        print(f"  {name}")
EOF
fi
count="$(find "$out" -name '*.png' | wc -l | tr -d ' ')"
echo "Rendered $count snapshots into $out"
[ "$count" -gt 0 ] || { echo "error: no snapshots were rendered" >&2; exit 1; }
