"""Adds deadletter's dependencies to the Package.swift that `skip init` generates.

    python3 patch_package.py <Package.swift> <path to DeadletterKit> [--snapshot-tests]

- DeadletterKit (a local package) as a dependency of the Deadletter target.
- With --snapshot-tests: SnapshotPreviews, and a DeadletterSnapshotTests test
  target (Tests/DeadletterSnapshotTests) linking its SnapshotPreviewsCore and
  SnapshotPreferences products.
"""
import re
import sys


def patch(source: str, kit: str, snapshot_tests: bool) -> str:
    # The package-level `dependencies: [`: the first one after `products:`
    # (a target's own `dependencies:` comes later, under `targets:`).
    products = source.index("products:")
    start = source.index("dependencies: [", products) + len("dependencies: [")
    packages = f'\n        .package(path: "{kit}"),'
    if snapshot_tests:
        packages += '\n        .package(url: "https://github.com/getsentry/SnapshotPreviews.git", from: "0.9.4"),'
    source = source[:start] + packages + source[start:]

    target = re.search(r'\.target\(\s*name:\s*"Deadletter"\s*,\s*dependencies:\s*\[', source)
    if not target:
        raise SystemExit("could not find the Deadletter target's dependencies in Package.swift")
    source = source[:target.end()] + '\n            .product(name: "DeadletterKit", package: "DeadletterKit"),' + source[target.end():]

    if snapshot_tests:
        # The package-level `targets: [`, on a line of its own: not a
        # product's `targets: ["…"]`.
        targets = re.search(r'^\s*targets:\s*\[\s*$', source, re.MULTILINE)
        if not targets:
            raise SystemExit("could not find the package's targets list in Package.swift")
        source = (source[:targets.end()]
            + '\n        .testTarget(name: "DeadletterSnapshotTests", dependencies: ["Deadletter", '
            + '.product(name: "SnapshotPreviewsCore", package: "SnapshotPreviews"), '
            + '.product(name: "SnapshotPreferences", package: "SnapshotPreviews")]),'
            + source[targets.end():])
    return source


if __name__ == "__main__":
    path, kit = sys.argv[1], sys.argv[2]
    snapshot_tests = "--snapshot-tests" in sys.argv[3:]
    with open(path) as file:
        source = file.read()
    with open(path, "w") as file:
        file.write(patch(source, kit, snapshot_tests))
