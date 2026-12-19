#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Gate V regression for iNES metadata, trainer extraction, and save images."""

from __future__ import annotations

import subprocess
import tempfile
import unittest
from pathlib import Path

SCRIPT = Path(__file__).with_name("nes_ines_to_cart.py")
PRG_BANK_SIZE = 16 * 1024


def make_rom(path: Path, mapper: int, prg_banks: int, flags: int = 0, chr_banks: int = 0) -> None:
    header = bytearray(b"NES\x1a")
    header.extend((prg_banks, chr_banks, ((mapper & 0x0F) << 4) | flags, mapper & 0xF0))
    header.extend(bytes(8))
    trainer = bytes([0xEE]) * 512 if flags & 0x04 else b""
    prg = bytearray([0x42]) * (prg_banks * PRG_BANK_SIZE)
    prg[-6:] = bytes((0x00, 0x80, 0x00, 0x80, 0x00, 0x80))
    path.write_bytes(bytes(header) + trainer + bytes(prg) + bytes(chr_banks * 8192))


class GateVConverterTest(unittest.TestCase):
    def run_converter(self, rom: Path, output: Path, manifest: Path, save: Path | None = None) -> subprocess.CompletedProcess[str]:
        command = ["python3", str(SCRIPT), str(rom), "--output", str(output), "--manifest", str(manifest)]
        if save is not None:
            command.extend(("--save-file", str(save)))
        return subprocess.run(command, capture_output=True, text=True, check=False)

    def test_metadata_trainer_and_battery_save(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            rom = root / "trainer_battery.nes"
            output = root / "nes_cart_data.svh"
            manifest = root / "manifest.txt"
            save = root / "game.sav"
            make_rom(rom, mapper=0, prg_banks=1, flags=0x0E)
            save.write_bytes(bytes((0xA5, 0x5A, 0xC3)))

            result = self.run_converter(rom, output, manifest, save)
            self.assertEqual(result.returncode, 0, result.stderr)
            config = output.read_text(encoding="ascii")
            self.assertIn("`define NES_CART_HAS_BATTERY 1", config)
            self.assertIn("`define NES_CART_HAS_TRAINER 1", config)
            self.assertIn("`define NES_CART_FOUR_SCREEN 1", config)
            self.assertIn("`define NES_CART_PRG_RAM_INIT 1", config)
            self.assertEqual((root / "nes_prg_data.hex").read_text(encoding="ascii").splitlines()[0], "42")
            save_lines = (root / "nes_prg_ram_data.hex").read_text(encoding="ascii").splitlines()
            self.assertEqual(save_lines[:3], ["A5", "5A", "C3"])
            self.assertEqual(save_lines[0x1000:0x1200], ["EE"] * 512)
            self.assertEqual(len(save_lines), 8192)
            manifest_text = manifest.read_text(encoding="ascii")
            self.assertIn("battery_present=1", manifest_text)
            self.assertIn("trainer_present=1", manifest_text)
            self.assertIn("four_screen_vram=1", manifest_text)

    def test_mapper7_is_supported(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            rom = root / "axrom.nes"
            make_rom(rom, mapper=7, prg_banks=2)
            result = self.run_converter(rom, root / "cart.svh", root / "manifest.txt")
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertIn("`define NES_CART_MAPPER_NUM 7", (root / "cart.svh").read_text(encoding="ascii"))

    def test_mapper9_sizes(self) -> None:
        # Punch-Out!! is 128 KB + 128 KB. The MMC2 has no larger banks and needs CHR ROM.
        for prg_banks, chr_banks, accepted in ((8, 16, True), (16, 16, False), (8, 32, False), (8, 0, False)):
            with self.subTest(prg=prg_banks, chr=chr_banks), tempfile.TemporaryDirectory() as temp_dir:
                root = Path(temp_dir)
                rom = root / "pxrom.nes"
                make_rom(rom, mapper=9, prg_banks=prg_banks, chr_banks=chr_banks)
                result = self.run_converter(rom, root / "cart.svh", root / "manifest.txt")
                self.assertEqual(result.returncode == 0, accepted, result.stderr)
                if accepted:
                    self.assertIn("`define NES_CART_MAPPER_NUM 9", (root / "cart.svh").read_text(encoding="ascii"))
                else:
                    self.assertIn("Mapper 9 supports", result.stderr)

    def test_save_requires_battery_flag(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            rom = root / "ordinary.nes"
            save = root / "game.sav"
            make_rom(rom, mapper=0, prg_banks=1)
            save.write_bytes(b"save")
            result = self.run_converter(rom, root / "cart.svh", root / "manifest.txt", save)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("requires the iNES battery-backed RAM flag", result.stderr)

    def test_unsupported_mapper_fails_explicitly(self) -> None:
        with tempfile.TemporaryDirectory() as temp_dir:
            root = Path(temp_dir)
            rom = root / "unsupported.nes"
            make_rom(rom, mapper=66, prg_banks=2)
            result = self.run_converter(rom, root / "cart.svh", root / "manifest.txt")
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Supported mappers are 0, 1, 2, 3, 4, 5, 7, and 9", result.stderr)


if __name__ == "__main__":
    unittest.main()
