#!/usr/bin/env python3
"""Convert a supported iNES ROM into nes_cart_data.svh + a $readmemh PRG image.

CHR data still emits the pre-existing nes_chr_rom_data.svh / nes_chr_rom_init.svh
`include`-based format consumed directly by nes_vga_bg_test.sv; only PRG storage
has moved into the nes_cart/nes_mapper0/nes_prg_banks $readmemh-based path.
"""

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
        default=Path("../../hdl/nes_cart_data.svh"),
        help="Output cart-config svh file path",
    )
    parser.add_argument(
        "--manifest",
        type=Path,
        default=Path("../out/nes_rom_manifest.txt"),
        help="Output manifest file path",
    )
    return parser.parse_args()


def prg_addr_width(prg_banks: int) -> int:
    total_bytes = prg_banks * PRG_BANK_SIZE
    return max(14, (total_bytes - 1).bit_length())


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

    if mapper not in (0, 1, 2, 3):
        raise SystemExit(f"Only mapper 0 (NROM), 1 (MMC1), 2 (UxROM), and 3 (CNROM) are supported today, got mapper {mapper}")
    if mapper == 0 and prg_banks not in (1, 2):
        raise SystemExit(f"Mapper 0 supports 16KB/32KB PRG, got {prg_banks * 16}KB")
    if mapper in (1, 2, 3) and prg_banks not in (2, 4, 8, 16, 32):
        raise SystemExit(f"Mapper {mapper} supports 32KB through 512KB PRG in powers of two, got {prg_banks * 16}KB")

    prg_start = 16 + (512 if has_trainer else 0)
    prg_end = prg_start + prg_banks * PRG_BANK_SIZE

    if len(data) < prg_end:
        raise SystemExit("ROM file is truncated")

    prg_raw = bytearray(data[prg_start:prg_end])
    chr_start = prg_end
    chr_end = chr_start + chr_banks * CHR_BANK_SIZE
    if len(data) < chr_end:
        raise SystemExit("ROM file is truncated")
    chr_raw = bytes(data[chr_start:chr_end]) if chr_banks else b""

    if prg_banks == 1:
        bank_lo = bytes(prg_raw)
        bank_hi = bytes(prg_raw)
    else:
        bank_lo = bytes(prg_raw[:PRG_BANK_SIZE])
        bank_hi = bytes(prg_raw[PRG_BANK_SIZE:2 * PRG_BANK_SIZE])

    vector_bank = bank_hi if mapper == 0 else bytes(prg_raw[-PRG_BANK_SIZE:])

    # CPU vectors are always sourced from $FFFA-$FFFF in the fixed upper PRG region.
    nmi_lo = vector_bank[0x3FFA]
    nmi_hi = vector_bank[0x3FFB]
    reset_lo = vector_bank[0x3FFC]
    reset_hi = vector_bank[0x3FFD]
    irq_lo = vector_bank[0x3FFE]
    irq_hi = vector_bank[0x3FFF]

    reset_vector = (reset_hi << 8) | reset_lo
    nmi_vector = (nmi_hi << 8) | nmi_lo
    irq_vector = (irq_hi << 8) | irq_lo

    if mapper == 0:
        # nes_mapper0 wires only 14 CPU address bits into PRG storage (real NROM-128
        # hardware-mirrored wiring), so one 16KB bank is visible at both $8000-$BFFF
        # and $C000-$FFFF. Choose the bank containing the reset vector so the CPU
        # boots into real code either way.
        use_upper_exec_bank = reset_vector >= 0xC000
        exec_bank = bytearray(bank_hi if use_upper_exec_bank else bank_lo)

        # Always patch vectors from the true upper-bank vector table.
        exec_bank[0x3FFA:0x4000] = bank_hi[0x3FFA:0x4000]

        raw_prg = bytes(exec_bank)
        prg_image_banks = 1
        fixed_bank_note = f"Fixed 16KB execution bank selected: {'upper' if use_upper_exec_bank else 'lower'}"
        if len(raw_prg) != PRG_BANK_SIZE:
            raise SystemExit("Internal error: expected 16KB PRG execution bank")
    else:
        raw_prg = bytes(prg_raw)
        prg_image_banks = prg_banks
        fixed_bank_note = f"Mapper {mapper} fixed bank: {prg_banks - 1}"

    args.output.parent.mkdir(parents=True, exist_ok=True)

    prg_hex_output = args.output.with_name("nes_prg_data.hex")
    prg_hex_output.write_text(
        "\n".join(f"{byte:02X}" for byte in raw_prg) + "\n", encoding="ascii"
    )

    cart_lines = [
        "// Auto-generated cartridge configuration for nes_cart",
        f"// Source ROM: {args.input_nes.name}",
        f"// Mapper: {mapper}, PRG: {prg_banks * 16}KB, CHR: {chr_banks * 8}KB",
        f"// {fixed_bank_note}",
        f"`define NES_CART_MAPPER_NUM {mapper}",
        f"`define NES_CART_PRG_BANKS {prg_image_banks}",
        f"`define NES_CART_PRG_ADDR_WIDTH {prg_addr_width(prg_image_banks)}",
        f"`define NES_CART_CHR_BANKS {max(chr_banks, 1)}",
        f'`define NES_CART_PRG_INIT_FILE "{prg_hex_output.resolve().as_posix()}"',
    ]
    args.output.write_text("\n".join(cart_lines) + "\n", encoding="ascii")

    # CHR emission is unchanged from the pre-refactor tool: nes_vga_bg_test.sv still
    # owns CHR storage directly via an `include`d init block.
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
            chr_init_lines.append(f"        r_chr[16'h{addr:04X}] = 8'h{byte:02X};")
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
        f"chr_storage_banks={max(chr_banks, 1)}",
        f"prg_sha256={hashlib.sha256(raw_prg).hexdigest()}",
        f"chr_sha256={hashlib.sha256(chr_raw).hexdigest()}",
        f"nmi_vector=0x{nmi_vector:04X}",
        f"reset_vector=0x{reset_vector:04X}",
        f"irq_vector=0x{irq_vector:04X}",
        f"svh_output={args.output.resolve()}",
        f"prg_hex_output={prg_hex_output.resolve()}",
        f"chr_svh_output={chr_output.resolve()}",
        f"chr_init_svh_output={chr_init_output.resolve()}",
    ]

    args.manifest.parent.mkdir(parents=True, exist_ok=True)
    args.manifest.write_text("\n".join(manifest_lines) + "\n", encoding="ascii")

    print(f"Wrote {args.output}")
    print(f"Wrote {prg_hex_output} ({len(raw_prg)} bytes)")
    print(f"Wrote {chr_output}")
    print(f"Wrote {chr_init_output} ({len(chr_raw)} explicit entries)")
    print(f"Wrote {args.manifest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
