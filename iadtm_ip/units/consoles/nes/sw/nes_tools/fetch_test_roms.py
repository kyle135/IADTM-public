#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Fetch the Gate X public test ROMs listed in gate_x_roms.tsv.

Each path is downloaded from the pinned commit of the nes-test-roms mirror
named in the manifest header and kept only if its SHA-256 matches. Files
already present with the right hash are left alone. The ROMs go to
sw/test_roms/ (git-ignored); nothing is executed.
"""
from __future__ import annotations

import argparse
import hashlib
import sys
import urllib.parse
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = "christopherpow/nes-test-roms"
COMMIT = "95d8f621ae55cee0d09b91519a8989ae0e64753b"


def read_manifest(path: Path) -> list[dict[str, str]]:
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip() or line.startswith("#"):
            continue
        rom_path, sha256, protocol, frames, suite = line.split("\t")[:5]
        rows.append({"path": rom_path, "sha256": sha256, "protocol": protocol,
                     "frames": frames, "suite": suite})
    return rows


def sha256_of(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--manifest", type=Path, default=HERE / "gate_x_roms.tsv")
    parser.add_argument("--dest", type=Path, default=HERE.parent / "test_roms")
    args = parser.parse_args()

    rows = read_manifest(args.manifest)
    failed = 0
    fetched = 0
    for row in rows:
        target = args.dest / row["path"]
        if target.is_file() and sha256_of(target) == row["sha256"]:
            continue
        url = (f"https://raw.githubusercontent.com/{REPO}/{COMMIT}/"
               + urllib.parse.quote(row["path"]))
        try:
            with urllib.request.urlopen(url, timeout=60) as response:
                data = response.read()
        except OSError as error:
            print(f"FAIL: {row['path']}: {error}")
            failed += 1
            continue
        digest = hashlib.sha256(data).hexdigest()
        if digest != row["sha256"]:
            print(f"FAIL: {row['path']}: SHA-256 {digest}, manifest {row['sha256']}")
            failed += 1
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
        fetched += 1
    print(f"test ROMs: {len(rows)} in manifest, {fetched} fetched, {failed} failed, in {args.dest}")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
