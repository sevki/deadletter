"""Compares rendered snapshots with the goldens and reports the UI diffs.

    python3 compare_snapshots.py <goldens dir> <rendered dir> <report dir>

Every PNG is matched by its path relative to its directory. An image has
changed when its size differs, or when more than THRESHOLD of its pixels
differ by more than TOLERANCE in any channel. That tolerance absorbs
anti-aliasing noise; the renders come from one pinned simulator, so real
changes are far above it.

For each changed, added or removed image the report directory gets a
side-by-side PNG (golden | rendered | diff, changed pixels in red), and
summary.md describes the run. The exit status is 1 when anything changed,
was added or was removed, and 0 otherwise, or when there are no goldens yet.
"""
import os
import sys
from pathlib import Path

from PIL import Image, ImageChops, ImageDraw

TOLERANCE = 16          # per-channel difference, 0-255
THRESHOLD = 0.0005      # fraction of pixels allowed to differ (0.05%)


def images(root: Path) -> dict[str, Path]:
    if not root.is_dir():
        return {}
    return {str(path.relative_to(root)): path for path in sorted(root.rglob("*.png"))}


def changed_mask(golden: Image.Image, rendered: Image.Image) -> tuple[Image.Image, float]:
    """A mask of the pixels that differ by more than TOLERANCE, and their share."""
    difference = ImageChops.difference(golden.convert("RGBA"), rendered.convert("RGBA"))
    channels = difference.split()
    peak = channels[0]
    for channel in channels[1:]:
        peak = ImageChops.lighter(peak, channel)
    mask = peak.point(lambda value: 255 if value > TOLERANCE else 0)
    changed = mask.histogram()[255]
    return mask, changed / (golden.width * golden.height)


def label(image: Image.Image, text: str) -> Image.Image:
    framed = Image.new("RGB", (image.width, image.height + 28), "white")
    framed.paste(image.convert("RGB"), (0, 28))
    ImageDraw.Draw(framed).text((8, 8), text, fill="black")
    return framed


def side_by_side(*panels: Image.Image) -> Image.Image:
    width = sum(panel.width for panel in panels) + 16 * (len(panels) - 1)
    height = max(panel.height for panel in panels)
    sheet = Image.new("RGB", (width, height), "white")
    x = 0
    for panel in panels:
        sheet.paste(panel, (x, 0))
        x += panel.width + 16
    return sheet


def report_name(name: str) -> str:
    return name.replace(os.sep, "__").replace(":", "_")


def main(goldens_dir: str, rendered_dir: str, report_dir: str) -> int:
    goldens, rendered = images(Path(goldens_dir)), images(Path(rendered_dir))
    report = Path(report_dir)
    report.mkdir(parents=True, exist_ok=True)

    changed, added, removed, unchanged = [], [], [], []
    for name in sorted(set(goldens) | set(rendered)):
        if name not in goldens:
            added.append(name)
            label(Image.open(rendered[name]), f"new: {name}").save(report / f"added__{report_name(name)}")
            continue
        if name not in rendered:
            removed.append(name)
            label(Image.open(goldens[name]), f"removed: {name}").save(report / f"removed__{report_name(name)}")
            continue
        golden, new = Image.open(goldens[name]), Image.open(rendered[name])
        if golden.size != new.size:
            changed.append((name, f"size {golden.width}x{golden.height} → {new.width}x{new.height}"))
            side_by_side(label(golden, "golden"), label(new, "rendered")).save(report / f"changed__{report_name(name)}")
            continue
        mask, share = changed_mask(golden, new)
        if share <= THRESHOLD:
            unchanged.append(name)
            continue
        highlight = Image.composite(Image.new("RGB", new.size, (230, 30, 30)), Image.blend(golden.convert("RGB"), Image.new("RGB", new.size, "white"), 0.7), mask)
        changed.append((name, f"{share:.2%} of pixels"))
        side_by_side(label(golden, "golden"), label(new, "rendered"), label(highlight, "diff")).save(report / f"changed__{report_name(name)}")

    lines = ["## UI snapshots", ""]
    if not goldens:
        lines += [
            f"No goldens yet, so nothing to compare: {len(rendered)} snapshots were rendered.",
            "Run the **Snapshots** workflow with *Run workflow* on this branch to record them.",
        ]
        status = 0
    else:
        lines.append(f"{len(unchanged)} unchanged, {len(changed)} changed, {len(added)} added, {len(removed)} removed.")
        if changed or added or removed:
            lines += [
                "",
                "Download the `snapshot-diffs` artifact for golden | rendered | diff images. If the changes are intended, "
                "run the **Snapshots** workflow with *Run workflow* on this branch to update the goldens.",
                "",
            ]
            lines += [f"- changed: `{name}` ({detail})" for name, detail in changed]
            lines += [f"- added: `{name}`" for name in added]
            lines += [f"- removed: `{name}`" for name in removed]
        status = 1 if changed or added or removed else 0
    summary = "\n".join(lines) + "\n"
    (report / "summary.md").write_text(summary)
    print(summary)
    return status


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    sys.exit(main(*sys.argv[1:]))
