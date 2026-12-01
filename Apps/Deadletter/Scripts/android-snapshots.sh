#!/usr/bin/env bash
# Renders the Android snapshot screens on the running emulator and copies
# the PNGs to an output directory. For each screen (SnapshotScreen in
# Sources/Deadletter/SnapshotScreens.swift) it sets the
# debug.deadletter.snapshot system property to the screen's name, starts
# the app, which then shows just that screen, and takes a screenshot.
#
# The APK is a debug build for the emulator's ABI, e.g. built on a Mac for
# an x86_64 emulator:
#
#   SKIP_EXPORT_ARCHS=x86_64 gradle -p Apps/deadletter-app/Android assembleDebug
#
#   Apps/Deadletter/Scripts/android-snapshots.sh <app.apk> <output dir>
set -euo pipefail

app_apk="$1"
output="$2"
app_id="dev.deadletter.Deadletter"
# Keep in step with SnapshotScreen's cases.
screens=("Sign in" "Mailboxes" "Inbox" "Inbox, empty" "Message" "Reply")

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

echo "== installing the app"
adb install -r -t "$app_apk"
activity="$(adb shell cmd package resolve-activity --brief "$app_id" | tr -d '\r' | tail -n 1)"
echo "launcher activity: $activity"
case "$activity" in */*) ;; *) echo "no launcher activity for $app_id" >&2; exit 1 ;; esac

rm -rf "$output"
mkdir -p "$output"
adb logcat -c
for screen in "${screens[@]}"; do
    echo "== $screen"
    # setprop takes one argument: quote the value for the device's shell.
    adb shell "setprop debug.deadletter.snapshot '$screen'"
    adb shell am start -W -S -n "$activity" > /dev/null
    # Let the first composition, layout and any animations finish.
    sleep 5
    adb exec-out screencap -p > "$output/$screen.png"
done
adb shell setprop debug.deadletter.snapshot "''"
adb shell am force-stop "$app_id"

for image in "$output"/*.png; do
    if [ ! -s "$image" ]; then
        echo "empty screenshot: $image; the app's log:" >&2
        adb logcat -d -t 300 >&2 || true
        exit 1
    fi
done
echo "== ${#screens[@]} snapshots in $output"
ls -l "$output"
