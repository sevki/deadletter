# UI snapshots

The app's screens are snapshot-tested with [SnapshotPreviews](https://github.com/getsentry/SnapshotPreviews), the open-source library, run in this repository's own CI. The images and diffs never leave GitHub.

- **What's rendered:** every `#Preview` in `Sources/Deadletter/Previews.swift`. The previews use fixed sample data (`PreviewData`) and no network client, so each render comes out the same.
- **How:** `Scripts/generate.sh` with `WITH_SNAPSHOT_TESTS=1` adds the `DeadletterSnapshotTests` target (`DeadletterSnapshotTests.swift`, a `SnapshotTest` subclass) to the generated project. `Scripts/snapshots.sh` runs it on one pinned simulator (iPhone 17 Pro) and collects the PNGs.
- **Goldens:** `Goldens/`, committed to git.

## On a pull request

The **Snapshots** workflow (`.github/workflows/snapshots.yml`) renders the previews and compares them with `Goldens/` using `Scripts/compare_snapshots.py`:

- The job summary lists each changed, added and removed snapshot.
- The `snapshot-diffs` artifact has a golden | rendered | diff image for each one, with changed pixels in red.
- The check fails if anything changed.

## Updating the goldens

If the changes are intended, open **Actions → Snapshots → Run workflow**, choose the branch, and run it. It renders the snapshots on the same simulator and commits them to that branch as `Goldens/`. That push doesn't start CI by itself (pushes made with the workflow's own token never do), so re-run the PR's **Snapshots** check, or push another commit, to see it pass. To add a screen, add a `#Preview` to `Previews.swift`, then run the workflow to record it.

## Notes

- **iOS only.** SnapshotPreviews renders SwiftUI previews on Apple platforms, so the Android build is not snapshot-tested. Android would need its own tool, such as Roborazzi or Paparazzi on the generated Compose code.
- **Same environment.** Goldens only match renders from the same simulator model, iOS version and Xcode. After the runner image changes them, re-record the goldens.
- **Thresholds.** Changes below `compare_snapshots.py`'s thresholds are ignored: a 16/255 difference per channel, or 0.05% of a snapshot's pixels.
