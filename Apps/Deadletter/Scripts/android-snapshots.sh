#!/usr/bin/env bash
# Renders the Android snapshot screens on the running emulator and copies
# the PNGs to an output directory. The project must have been generated with
# WITH_ANDROID_SNAPSHOT_TESTS=1 (Scripts/generate.sh).
#
#   Apps/Deadletter/Scripts/android-snapshots.sh <generated project> <output dir>
set -euo pipefail

project="$(cd "$1" && pwd)"
output="$2"
app_id="dev.deadletter.Deadletter"

adb wait-for-device
until [ "$(adb shell getprop sys.boot_completed | tr -d '\r')" = 1 ]; do sleep 2; done

# A fixed status bar (time, battery, signal, no notifications), so the
# screenshots don't change from run to run.
adb shell settings put global sysui_demo_allowed 1
demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" > /dev/null; }
demo enter
demo clock -e hhmm 0941
demo battery -e level 100 -e plugged false
demo network -e wifi show -e level 4 -e mobile hide
demo notifications -e visible false
# No animations, and the keyboard never covers a screen.
for setting in window_animation_scale transition_animation_scale animator_duration_scale; do
    adb shell settings put global "$setting" 0
done
adb shell settings put secure show_ime_with_hard_keyboard 0

echo "== building and installing the app and its test"
gradle -p "$project/Android" --no-daemon installDebug installDebugAndroidTest

runner="$(adb shell pm list instrumentation | tr -d '\r' | sed -n "s/^instrumentation:\(${app_id}[^ ]*\) (target=${app_id})$/\1/p" | head -n 1)"
[ -n "$runner" ] || { echo "no instrumentation found for $app_id" >&2; adb shell pm list instrumentation; exit 1; }

echo "== running $runner"
log="$(mktemp)"
adb shell am instrument -w -e class dev.deadletter.snapshots.ScreenSnapshotTest "$runner" | tee "$log"
if ! grep -q "^OK (" "$log"; then
    echo "the snapshot test failed" >&2
    exit 1
fi

rm -rf "$output"
mkdir -p "$output"
adb exec-out run-as "$app_id" tar -C files -cf - snapshots | tar -xf - -C "$output" --strip-components 1
count=$(find "$output" -name '*.png' | wc -l | tr -d ' ')
if [ "$count" = 0 ]; then
    echo "no snapshots were rendered" >&2
    exit 1
fi
echo "== $count snapshots in $output"
ls -l "$output"
