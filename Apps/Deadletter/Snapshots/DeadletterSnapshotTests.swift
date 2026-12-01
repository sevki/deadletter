import SnapshottingTests

/// Renders every `#Preview` in the app (Sources/Deadletter/Previews.swift)
/// to a PNG. SnapshotPreviews adds one test per preview at runtime; with
/// TEST_RUNNER_SNAPSHOTS_EXPORT_DIR set, the images are written there.
/// Scripts/generate.sh adds this file to the generated project as the
/// DeadletterSnapshotTests target.
class DeadletterSnapshotTest: SnapshotTest {}
