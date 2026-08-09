#!/usr/bin/env python3
"""Convert an iNES mapper-0 ROM into nes_prg_rom_data.svh case entries."""

from __future__ import annotations

import argparse
import hashlib
from pathlib import Path

PRG_BANK_SIZE = 16 * 1024
CHR_BANK_SIZE = 8 * 1024


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input_nes", type=Path, help="Path to iNES ROM file")
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("../../hdl/nes_prg_rom_data.svh"),
        help="Output svh file path",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path("../out/nes_rom_manifest.txt"),
        help="Output manifest file path",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()
    data = args.input_nes.read_bytes()

    if len(data) < 16 or data[0:4] != b"NES\x1a":
        raise SystemExit("Input is not a valid iNES file")

    prg_banks = data[4]
    chr_banks = data[5]
    flags6 = data[6]
    flags7 = data[7]
    mapper = (flags6 >> 4) | (flags7 & 0xF0)
    has_trainer = bool(flags6 & 0x04)

    if mapper != 0:
        raise SystemExit(f"Only mapper 0 (NROM) is supported, got mapper {mapper}")
    if prg_banks not in (1, 2):
        raise SystemExit(f"Only 16KB/32KB PRG is supported, got {prg_banks * 16}KB")

    prg_start = 16 + (512 if has_trainer else 0)
    prg_end = prg_start + prg_banks * PRG_BANK_SIZE

    if len(data) < prg_end:
        raise SystemExit("ROM file is truncated")

    prg_raw = bytearray(data[prg_start:prg_end])
    chr_start = prg_end
    chr_end = chr_start + min(chr_banks, 1) * CHR_BANK_SIZE
    if len(data) < chr_end:
        raise SystemExit("ROM file is truncated")
    chr_raw = bytes(data[chr_start:chr_end]) if chr_banks else b""

    if prg_banks == 1:
        bank_lo = bytes(prg_raw)
        bank_hi = bytes(prg_raw)
    else:
        bank_lo = bytes(prg_raw[:PRG_BANK_SIZE])
        bank_hi = bytes(prg_raw[PRG_BANK_SIZE:2 * PRG_BANK_SIZE])

    # CPU vectors are always sourced from $FFFA-$FFFF (upper PRG bank region).
    nmi_lo = bank_hi[0x3FFA]
    nmi_hi = bank_hi[0x3FFB]
    reset_lo = bank_hi[0x3FFC]
    reset_hi = bank_hi[0x3FFD]
    irq_lo = bank_hi[0x3FFE]
    irq_hi = bank_hi[0x3FFF]

    reset_vector = (reset_hi << 8) | reset_lo
    nmi_vector = (nmi_hi << 8) | nmi_lo
    irq_vector = (irq_hi << 8) | irq_lo

    # The current FPGA PRG model is a mirrored fixed 16KB window.
    # Choose the 16KB execution bank based on the reset target range so the
    # first instructions are visible at CPU $8000.
    use_upper_exec_bank = reset_vector >= 0xC000
    exec_bank = bytearray(bank_hi if use_upper_exec_bank else bank_lo)

    # Always patch vectors from the true upper-bank vector table.
    exec_bank[0x3FFA:0x4000] = bank_hi[0x3FFA:0x4000]

    # Mirror selected execution bank into both halves for SVH generation.
    prg = exec_bank + exec_bank
    if len(prg) != 32 * 1024:
        raise SystemExit("Internal error: expected mirrored 32KB PRG image")

    raw_prg = bytes(prg)

    lines = []
    lines.append("// Auto-generated PRG ROM data table for nes_cpu_map::f_prg_rom_byte")
    lines.append(f"// Source ROM: {args.input_nes.name}")
    lines.append(f"// Mapper: {mapper}, PRG: {prg_banks * 16}KB, CHR: {chr_banks * 8}KB")
    lines.append(
        f"// Fixed 16KB execution bank selected: {'upper' if use_upper_exec_bank else 'lower'}"
    )
    lines.append("`define NES_PRG_ROM_CASE_ITEMS \\")

    for addr, byte in enumerate(prg):
        if byte != 0xEA:
            lines.append(f"    15'h{addr:04X}: f_prg_rom_byte = 8'h{byte:02X}; \\")

    if len(lines) == 4:
        lines.append("    /* ROM bytes are all 0xEA; defaults in function remain in effect. */")
    else:
        # Remove trailing line continuation on last emitted case item.
        lines[-1] = lines[-1][:-2]

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text("\n".join(lines) + "\n", encoding="ascii")

    chr_output = args.output.with_name("nes_chr_rom_data.svh")
    chr_init_output = args.output.with_name("nes_chr_rom_init.svh")
    chr_lines = []
    chr_lines.append("// Auto-generated CHR ROM data table for nes_vga_bg_test")
    chr_lines.append(f"// Source ROM: {args.input_nes.name}")
    chr_lines.append(f"// Mapper: {mapper}, PRG: {prg_banks * 16}KB, CHR: {chr_banks * 8}KB")
    chr_lines.append(f"`define NES_CHR_ROM_HAS_DATA {1 if chr_banks else 0}")
    chr_lines.append(f"`define NES_CART_MIRROR_VERTICAL {1 if bool(flags6 & 0x01) else 0}")
    chr_lines.append(f"`define NES_CART_FOUR_SCREEN {1 if bool(flags6 & 0x08) else 0}")
    if chr_banks:
        chr_lines.append("`define NES_CHR_ROM_INIT_FILE \"nes_chr_rom_init.svh\"")
        chr_init_lines = []
        chr_init_lines.append("// Auto-generated CHR ROM init block for nes_vga_bg_test")
        chr_init_lines.append(f"// Source ROM: {args.input_nes.name}")
        chr_init_lines.append("    begin")
        for addr, byte in enumerate(chr_raw):
            chr_init_lines.append(f"        r_chr[13'h{addr:04X}] = 8'h{byte:02X};")
        chr_init_lines.append("    end")
    else:
        chr_lines.append("`define NES_CHR_ROM_INIT_FILE \"nes_chr_rom_init.svh\"")
        chr_init_lines = [
            "// Auto-generated CHR ROM init block for nes_vga_bg_test",
            f"// Source ROM: {args.input_nes.name}",
            "    begin",
            "    end",
        ]

    chr_output.write_text("\n".join(chr_lines) + "\n", encoding="ascii")
    chr_init_output.write_text("\n".join(chr_init_lines) + "\n", encoding="ascii")

    manifest_lines = [
        "NES ROM Manifest",
        "================",
        f"source_file={args.input_nes.resolve()}",
        f"mapper={mapper}",
        f"prg_banks={prg_banks}",
        f"chr_banks={chr_banks}",
        f"trainer_present={int(has_trainer)}",
        f"mirroring_vertical={int(bool(flags6 & 0x01))}",
        f"four_screen_vram={int(bool(flags6 & 0x08))}",
        f"prg_image_bytes={len(raw_prg)}",
        f"chr_image_bytes={len(chr_raw)}",
        f"prg_sha256={hashlib.sha256(raw_prg).hexdigest()}",
        f"chr_sha256={hashlib.sha256(chr_raw).hexdigest()}",
        f"nmi_vector=0x{nmi_vector:04X}",
        f"reset_vector=0x{reset_vector:04X}",
        f"irq_vector=0x{irq_vector:04X}",
        f"svh_output={args.output.resolve()}",
        f"chr_svh_output={chr_output.resolve()}",
        f"chr_init_svh_output={chr_init_output.resolve()}",
    ]

    args.manifest.parent.mkdir(parents=True, exist_ok=True)
    args.manifest.write_text("\n".join(manifest_lines) + "\n", encoding="ascii")

    print(f"Wrote {args.output} ({len(lines)-4} explicit entries)")
    print(f"Wrote {chr_output} ({len(chr_lines)-4} explicit entries)")
    print(f"Wrote {chr_init_output} ({len(chr_raw)} explicit entries)")
    print(f"Wrote {args.manifest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
