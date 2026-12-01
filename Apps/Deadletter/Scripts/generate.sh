#!/usr/bin/env bash
# Generates the Skip Fuse project for the app (Xcode and Gradle projects
# included) with `skip init`, then puts this directory's sources into it and
# adds DeadletterKit as a dependency. Needs macOS with Skip installed.
#
#   Apps/Deadletter/Scripts/generate.sh [output directory, default Apps/deadletter-app]
#
# With WITH_SNAPSHOT_TESTS=1 it also adds the DeadletterSnapshotTests target
# (Snapshots/DeadletterSnapshotTests.swift, on SnapshotPreviews), which
# Scripts/snapshots.sh runs. It is left out otherwise so the Android build
# never resolves SnapshotPreviews, which is Apple-only. WITH_ANDROID_SNAPSHOT_TESTS=1
# adds the Android equivalent, an instrumented test (see below).
set -euo pipefail

app_dir="$(cd "$(dirname "$0")/.." && pwd)"
apps_dir="$(dirname "$app_dir")"
out="${1:-$apps_dir/deadletter-app}"
parent="$(dirname "$out")"
name="$(basename "$out")"

rm -rf "$out"
mkdir -p "$parent"
icon="$apps_dir/../Assets/deadletter-icon.png"
(cd "$parent" && skip init --native-app --appid=dev.deadletter.Deadletter --icon "$icon" "$name" Deadletter)

module="$out/Sources/Deadletter"
echo "== generated template files"
find "$out" -path "$out/.build" -prune -o -type f -print | sed "s|$out/||" | sort
for file in "$out/Package.swift" "$module"/*.swift "$module/Skip/skip.yml"; do
    echo "== $file"
    cat "$file"
done

# The app's own sources. The template's ContentView is replaced by one that
# shows RootView, keeping the name the template's entry point uses.
cp "$app_dir"/Sources/Deadletter/*.swift "$module/"
cp "$app_dir/Sources/Deadletter/Skip/skip.yml" "$module/Skip/skip.yml"
cat > "$module/ContentView.swift" <<'EOF'
import SkipFuseUI

public struct ContentView: View {
    public init() {}

    public var body: some View {
        RootView()
    }
}
EOF

# DeadletterKit, relative to the generated package.
kit="$(python3 -c 'import os, sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' "$apps_dir/../Clients/DeadletterKit" "$out")"
snapshots="${WITH_SNAPSHOT_TESTS:-0}"
if [ "$snapshots" = 1 ]; then
    mkdir -p "$out/Tests/DeadletterSnapshotTests"
    cp "$app_dir/Snapshots/DeadletterSnapshotTests.swift" "$out/Tests/DeadletterSnapshotTests/"
fi
flags=()
[ "$snapshots" = 1 ] && flags+=(--snapshot-tests)
python3 "$app_dir/Scripts/patch_package.py" "$out/Package.swift" "$kit" ${flags[@]+"${flags[@]}"}

echo "== patched Package.swift"
cat "$out/Package.swift"

# With WITH_ANDROID_SNAPSHOT_TESTS=1, the instrumented test that renders the
# snapshot screens on an emulator (Snapshots/Android, run by
# Scripts/android-snapshots.sh), and the AndroidX test libraries it needs.
if [ "${WITH_ANDROID_SNAPSHOT_TESTS:-0}" = 1 ]; then
    tests="$out/Android/app/src/androidTest/kotlin/dev/deadletter/snapshots"
    mkdir -p "$tests"
    cp "$app_dir/Snapshots/Android/ScreenSnapshotTest.kt" "$tests/"
    cat >> "$out/Android/app/build.gradle.kts" <<'EOF'

// Added by Apps/Deadletter/Scripts/generate.sh for the snapshot test. The
// application IDs are spelled out because the Skip plugin applies the real
// one (from Skip.env) too late for the test APK, which otherwise targets
// a placeholder package instead of the app.
android {
    defaultConfig {
        applicationId = "dev.deadletter.Deadletter"
        testApplicationId = "dev.deadletter.Deadletter.test"
        testInstrumentationRunner = "androidx.test.runner.AndroidJUnitRunner"
    }
}

dependencies {
    androidTestImplementation("androidx.test:runner:1.6.2")
    androidTestImplementation("androidx.test:core:1.6.1")
    androidTestImplementation("androidx.test.ext:junit:1.2.1")
}
EOF
    echo "== patched Android/app/build.gradle.kts"
    cat "$out/Android/app/build.gradle.kts"
fi
