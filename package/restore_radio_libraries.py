#!/usr/bin/env python3
"""Resolve generated MG24 radio archives against the matching SDK Git LFS store."""

import argparse
import re
import shutil
import subprocess
from pathlib import Path


def restore_variant(core: Path, variant_subdir: str) -> None:
    sdk = core / ".deps/simplicity_sdk"
    variant = core / "variants/xiao_mg24" / variant_subdir
    if not variant.is_dir():
        raise SystemExit(f"Variant directory not found: {variant}")

    listing = subprocess.check_output(
        ["git", "-c", f"safe.directory={sdk}", "-C", str(sdk), "lfs", "ls-files", "--long"],
        text=True,
    )
    by_oid = {}
    for line in listing.splitlines():
        match = re.match(r"^([0-9a-f]{64}) [*-] (.+)$", line)
        if match:
            by_oid[match.group(1)] = match.group(2)

    missing_locally = []
    to_copy = []
    for archive in sorted(variant.glob("lib*.a")):
        head = archive.read_bytes()[:160]
        match = re.search(rb"oid sha256:([0-9a-f]{64})", head)
        if not match:
            continue
        oid = match.group(1).decode()
        if oid not in by_oid:
            if archive.name in {"libcmsis-nn.a", "libtflm.a"}:
                continue
            raise SystemExit(f"No matching SDK LFS object for {archive.name}: {oid}")
        obj_file = sdk / ".git/lfs/objects" / oid[:2] / oid[2:4] / oid
        to_copy.append((archive, oid, obj_file))
        if not obj_file.exists():
            missing_locally.append(by_oid[oid])

    if missing_locally:
        subprocess.run(
            ["git", "-c", f"safe.directory={sdk}", "-C", str(sdk),
             "lfs", "fetch", "-I", ",".join(missing_locally)],
            check=True,
        )

    for archive, oid, obj_file in to_copy:
        if not obj_file.exists():
            raise SystemExit(f"Git LFS did not fetch {archive.name}: {oid}")
        shutil.copyfile(obj_file, archive)
        print(f"[{variant_subdir}] Restored {archive.name}: {archive.stat().st_size} bytes")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "variants",
        nargs="+",
        help="Variant subdirectory names under variants/xiao_mg24/ (e.g. matter_ftd matter_sit matter_lit)",
    )
    args = parser.parse_args()
    core = Path(__file__).resolve().parents[1]
    for subdir in args.variants:
        restore_variant(core, subdir)


if __name__ == "__main__":
    main()
