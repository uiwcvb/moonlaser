#!/usr/bin/env python3
"""Verify that installed MoonBit compiler meets minimum requirement: moonc >= 1.0.0-rc3."""

import re
import subprocess
import sys

MIN_VERSION = (1, 0, 0, 3)  # v1.0.0-rc3


def parse_moonc_version(output: str) -> tuple[tuple[int, int, int, int], str]:
    m = re.search(r"moonc\s+v?(\d+)\.(\d+)\.(\d+)(?:-rc(\d+))?", output)
    if not m:
        raise RuntimeError(f"Could not parse moonc version from:\n{output}")
    major, minor, patch = int(m.group(1)), int(m.group(2)), int(m.group(3))
    rc = int(m.group(4)) if m.group(4) is not None else 999999
    return (major, minor, patch, rc), m.group(0)


def main() -> int:
    res = subprocess.run(["moon", "version", "--all"], capture_output=True, text=True, check=True)
    ver, label = parse_moonc_version(res.stdout)
    if ver < MIN_VERSION:
        print(f"FAIL: {label} < required moonc v1.0.0-rc3", file=sys.stderr)
        return 1
    print(f"OK: {label} satisfies >= v1.0.0-rc3")
    return 0


if __name__ == "__main__":
    sys.exit(main())
