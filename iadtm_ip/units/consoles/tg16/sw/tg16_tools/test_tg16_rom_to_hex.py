#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Regression tests for deterministic HuCard image conversion."""

from __future__ import annotations

import hashlib
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest


CONVERTER = Path(__file__).with_name("tg16_rom_to_hex.py")


class Tg16RomToHexTests(unittest.TestCase):
    def run_converter(
        self, workdir: Path, payload: bytes, *options: str
    ) -> subprocess.CompletedProcess[str]:
        source = workdir / "input.pce"
        output = workdir / "output.hex"
        manifest = workdir / "manifest.txt"
        source.write_bytes(payload)
        return subprocess.run(
            [
                sys.executable,
                str(CONVERTER),
                str(source),
                "--output",
                str(output),
                "--manifest",
                str(manifest),
                *options,
            ],
            check=False,
            capture_output=True,
            text=True,
        )

    def test_auto_size_padding_and_manifest_are_deterministic(self) -> None:
        payload = bytes([0xA9, 0x5A, 0xEA])
        with tempfile.TemporaryDirectory() as temporary_directory:
            workdir = Path(temporary_directory)
            result = self.run_converter(workdir, payload)
            self.assertEqual(result.returncode, 0, result.stderr)

            lines = (workdir / "output.hex").read_text(encoding="ascii").splitlines()
            self.assertEqual(len(lines), 0x2000)
            self.assertEqual(lines[:4], ["A9", "5A", "EA", "00"])
            self.assertEqual(lines[-1], "00")

            manifest = (workdir / "manifest.txt").read_text(encoding="ascii")
            self.assertIn("image_bytes=3\n", manifest)
            self.assertIn("output_bytes=8192\n", manifest)
            self.assertIn(f"sha256={hashlib.sha256(payload).hexdigest()}\n", manifest)

    def test_oversize_requires_explicit_truncation(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            workdir = Path(temporary_directory)
            rejected = self.run_converter(workdir, b"\x01\x02\x03", "--size", "2")
            self.assertEqual(rejected.returncode, 2)
            self.assertIn("use --truncate to clip", rejected.stderr)

            accepted = self.run_converter(
                workdir, b"\x01\x02\x03", "--size", "2", "--truncate"
            )
            self.assertEqual(accepted.returncode, 0, accepted.stderr)
            self.assertEqual(
                (workdir / "output.hex").read_text(encoding="ascii"), "01\n02\n"
            )
            manifest = (workdir / "manifest.txt").read_text(encoding="ascii")
            self.assertIn("image_bytes=2\n", manifest)
            self.assertIn("output_bytes=2\n", manifest)

    def test_auto_size_rejects_images_larger_than_two_megabytes(self) -> None:
        with tempfile.TemporaryDirectory() as temporary_directory:
            result = self.run_converter(
                Path(temporary_directory), bytes(0x200001)
            )
            self.assertEqual(result.returncode, 2)
            self.assertIn("larger than --size 2097152", result.stderr)


if __name__ == "__main__":
    unittest.main()