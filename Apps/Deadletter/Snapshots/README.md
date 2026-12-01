# UI snapshots

The app's screens are snapshot-tested on both platforms in this repository's own CI. The images and diffs never leave GitHub, and no hosted service is involved.

- **What's rendered:** the screens in `Sources/Deadletter/SnapshotScreens.swift` (`SnapshotScreen`). They use fixed sample data (`PreviewData`) and no network client, so each render comes out the same.
- **iOS:** each screen is rendered with the renderer from [SnapshotPreviews](https://github.com/getsentry/SnapshotPreviews), the open-source library. `Scripts/generate.sh` with `WITH_SNAPSHOT_TESTS=1` adds the `DeadletterSnapshotTests` target (`DeadletterSnapshotTests.swift`), which attaches each image to the test. `Scripts/snapshots.sh` runs it on one pinned simulator (iPhone 17 Pro) and extracts the PNGs. The test calls the renderer directly rather than subclassing SnapshotPreviews' `SnapshotTest`. `SnapshotTest` rotates the window to each preview's orientation first, and iOS 26 refuses that in a test runner without a host app, so every render failed.
- **Android:** `Scripts/android-snapshots.sh` sets the `debug.deadletter.snapshot` system property to a screen's name with adb and launches the app, so `RootView` shows just that screen. It then takes a screenshot, once for each screen. Only `adb shell` or root can set that property. CI builds the debug app for x86_64 on an Apple silicon Mac (Skip builds apps only on macOS). The script then runs on a Linux runner, on a Pixel 7 emulator (API 34, x86_64) with a fixed status bar, and collects the PNGs. GitHub's Mac runners can't run the emulator.
  - An instrumented test can't do this: Skip's test APK targets a placeholder package instead of the app, so it can't run inside the app's process.
- **Goldens:** `Goldens/iOS/` and `Goldens/Android/`, committed to git.

## On a pull request

The **Snapshots** workflow (`.github/workflows/snapshots.yml`) has one job per platform. Each renders the screens and compares them with that platform's goldens using `Scripts/compare_snapshots.py`:

- The job summary lists each changed, added and removed snapshot.
- The `snapshot-diffs-ios` and `snapshot-diffs-android` artifacts have a golden | rendered | diff image for each one, with changed pixels in red.
- The check fails if anything changed.

## Updating the goldens

If the changes are intended, open **Actions → Snapshots → Run workflow**, choose the branch, and run it. Both jobs render the screens on the same simulator and emulator and commit them to that branch as `Goldens/iOS` and `Goldens/Android`. That push doesn't start CI by itself (pushes made with the workflow's own token never do), so re-run the PR's **Snapshots** checks, or push another commit, to see them pass.

To add a screen, add a case to `SnapshotScreen` and its name to the list in `Scripts/android-snapshots.sh`, and optionally a `#Preview` for it in `Previews.swift`. Then run the workflow to record it. Both platforms name each image after the screen, for example `Inbox.png`.

## Notes

- **Same environment.** Goldens only match renders from the same simulator or emulator image, OS version and toolchain. After the runner image changes any of them, re-record the goldens.
- **Thresholds.** Changes below `compare_snapshots.py`'s thresholds are ignored: a 16/255 difference per channel, or 0.05% of a snapshot's pixels.
- **Why not Roborazzi or Paparazzi.** They render Compose on the JVM (Robolectric or layoutlib), but in Skip Fuse mode the views are driven by Swift compiled into native Android libraries, which only load on a real device or emulator.
