#!/usr/bin/env python3
"""Increment the minor version (X.Y.Z -> X.(Y+1).0) in project.godot.

If --released-version is given, ensures the resulting version is strictly newer
than both the released version and the current project.godot version (making
release re-runs idempotent if main was already bumped).
"""

import argparse
import pathlib
import re
import sys

SEMVER_RE = re.compile(r"^v?(\d+)\.(\d+)\.(\d+)$")
VERSION_LINE_RE = re.compile(r'^(config/version=")([^"]+)(")$', re.MULTILINE)


def parse_semver(raw: str) -> tuple[int, int, int]:
    m = SEMVER_RE.match(raw.strip())
    if not m:
        raise ValueError(f"Expected semantic version X.Y.Z, got: {raw!r}")
    return (int(m.group(1)), int(m.group(2)), int(m.group(3)))


def next_minor(ver: tuple[int, int, int]) -> tuple[int, int, int]:
    return (ver[0], ver[1] + 1, 0)


def main() -> int:
    parser = argparse.ArgumentParser(description="Increment minor version in project.godot")
    parser.add_argument(
        "--project-file",
        default="project.godot",
        help="Path to project.godot (default: project.godot)",
    )
    parser.add_argument(
        "--released-version",
        default="",
        help="Optional released version/tag (e.g. v1.1.0 or 1.1.0) to ensure idempotent bumping",
    )
    parser.add_argument(
        "--dry-run",
        action="store_true",
        help="Print resulting version without modifying project.godot",
    )
    args = parser.parse_args()

    proj_path = pathlib.Path(args.project_file)
    text = proj_path.read_text(encoding="utf-8")
    m = VERSION_LINE_RE.search(text)
    if not m:
        print(f"ERROR: Could not find config/version=\"...\" in {proj_path}", file=sys.stderr)
        return 1

    current_str = m.group(2)
    current_ver = parse_semver(current_str)

    if args.released_version.strip():
        released_ver = parse_semver(args.released_version)
        target_ver = next_minor(released_ver)
        if current_ver >= target_ver:
            # Already bumped to target or newer — keep current version (idempotent)
            print(f"{current_ver[0]}.{current_ver[1]}.{current_ver[2]}")
            return 0
    else:
        target_ver = next_minor(current_ver)

    new_str = f"{target_ver[0]}.{target_ver[1]}.{target_ver[2]}"
    if not args.dry_run:
        updated = VERSION_LINE_RE.sub(rf"\g<1>{new_str}\g<3>", text, count=1)
        proj_path.write_text(updated, encoding="utf-8")

    print(new_str)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
