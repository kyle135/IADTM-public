#!/usr/bin/env python3
"""Prepare temporary NES RTL files for Verilator compatibility.

This helper does not modify checked-in RTL. It writes transformed copies into a
workspace-local temporary directory used by the NES simulation Make target.
"""

from __future__ import annotations

import argparse
from pathlib import Path


def flatten_rom_macro(rom_svh: Path, out_svh: Path) -> None:
    text = rom_svh.read_text(encoding="utf-8")
    marker = "`define NES_PRG_ROM_CASE_ITEMS"
    idx = text.find(marker)
    if idx < 0:
        raise RuntimeError(f"Could not find '{marker}' in {rom_svh}")

    body = text[idx + len(marker) :].splitlines()
    lines: list[str] = []
    for line in body:
        raw = line.rstrip()
        if not raw:
            continue
        if raw.endswith("\\"):
            raw = raw[:-1].rstrip()
        lines.append(raw)

    out_svh.write_text("\n".join(lines) + "\n", encoding="utf-8")


def patch_cpu_map(src: Path, out: Path, flat_rom_svh: Path) -> None:
    text = src.read_text(encoding="utf-8")
    text = text.replace(
        '`include "nes_prg_rom_data.svh"',
        f'`include "{flat_rom_svh.as_posix()}"',
    )
    text = text.replace("`NES_PRG_ROM_CASE_ITEMS\n", "")
    out.write_text(text, encoding="utf-8")


def patch_prg_rom(src: Path, out: Path, flat_rom_svh: Path) -> None:
    text = src.read_text(encoding="utf-8")
    text = text.replace('`include "nes_prg_rom_data.svh"\n', "")
    text = text.replace(
        "                `NES_PRG_ROM_CASE_ITEMS\n",
        f'                `include "{flat_rom_svh.as_posix()}"\n',
    )
    out.write_text(text, encoding="utf-8")


def patch_ppu_regs(src: Path, out: Path) -> None:
    text = src.read_text(encoding="utf-8")
    old = (
        "            if (r_ppu_inc_pending) begin\n"
        "                r_ppu_addr  <= f_ppu_addr_next(r_ppu_addr, o_ppu_ctrl[2]);\n"
        "                o_ppu_addr_hi <= {2'b00, f_ppu_addr_next(r_ppu_addr, o_ppu_ctrl[2])[13:8]};\n"
        "                o_ppu_addr_lo <= f_ppu_addr_next(r_ppu_addr, o_ppu_ctrl[2])[7:0];\n"
        "                r_ppu_inc_pending <= 1'b0;\n"
        "            end\n"
    )
    new = (
        "            if (r_ppu_inc_pending) begin\n"
        "                logic [13:0] v_ppu_addr_next;\n"
        "                v_ppu_addr_next = f_ppu_addr_next(r_ppu_addr, o_ppu_ctrl[2]);\n"
        "                r_ppu_addr  <= v_ppu_addr_next;\n"
        "                o_ppu_addr_hi <= {2'b00, v_ppu_addr_next[13:8]};\n"
        "                o_ppu_addr_lo <= v_ppu_addr_next[7:0];\n"
        "                r_ppu_inc_pending <= 1'b0;\n"
        "            end\n"
    )
    # Older RTL revisions require this transform for Verilator compatibility.
    # Newer revisions already use a precomputed next-address signal and should
    # pass through unchanged.
    if old in text:
        out.write_text(text.replace(old, new), encoding="utf-8")
    else:
        out.write_text(text, encoding="utf-8")


def patch_vga_bg(src: Path, out: Path) -> None:
    text = src.read_text(encoding="utf-8")
    text = text.replace("r_chr[idx] <=", "r_chr[idx] =")
    text = text.replace("r_nt[idx] <=", "r_nt[idx] =")
    text = text.replace("r_pal[idx] <=", "r_pal[idx] =")
    out.write_text(text, encoding="utf-8")


def main() -> int:
    ap = argparse.ArgumentParser(description="Prepare temporary NES RTL for Verilator")
    ap.add_argument("--src-root", required=True, help="Path to EP4CE6 NES project root")
    ap.add_argument("--rom-svh", required=True, help="Path to generated nes_prg_rom_data.svh")
    ap.add_argument("--workdir", required=True, help="Output directory for transformed files")
    args = ap.parse_args()

    src_root = Path(args.src_root).resolve()
    rom_svh = Path(args.rom_svh).resolve()
    workdir = Path(args.workdir).resolve()
    workdir.mkdir(parents=True, exist_ok=True)

    flat_rom = workdir / "nes_prg_rom_case_items_flat.svh"
    flatten_rom_macro(rom_svh, flat_rom)

    patch_cpu_map(src_root / "hdl/nes_cpu_map.sv", workdir / "nes_cpu_map.sv", flat_rom)
    patch_prg_rom(src_root / "hdl/nes_prg_rom.sv", workdir / "nes_prg_rom.sv", flat_rom)
    patch_ppu_regs(src_root / "hdl/nes_ppu_regs.sv", workdir / "nes_ppu_regs.sv")
    patch_vga_bg(src_root / "hdl/nes_vga_bg_test.sv", workdir / "nes_vga_bg_test.sv")
    (workdir / "nes_chr_rom_data.svh").write_text(
        (src_root / "hdl/nes_chr_rom_data.svh").read_text(encoding="utf-8"),
        encoding="utf-8",
    )
    (workdir / "nes_chr_rom_init.svh").write_text(
        (src_root / "hdl/nes_chr_rom_init.svh").read_text(encoding="utf-8"),
        encoding="utf-8",
    )

    print(f"Prepared Verilator sources in {workdir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
