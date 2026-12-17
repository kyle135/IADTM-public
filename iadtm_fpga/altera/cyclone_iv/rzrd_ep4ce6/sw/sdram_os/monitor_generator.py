#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Generate EP4CE6 SDRAM monitor firmware and boot ROM module.

Stage-1 (boot ROM at 0x1FC0_0000):
- Copies stage-2 words into SDRAM at 0x0000_0000.
- Jumps via JR to 0x0000_0000.

Stage-2 (in SDRAM):
- Prints banner over UART.
- Performs basic SDRAM self-test.
- Runs command loop with commands:
  - R: read word
  - W: write word
  - J: jump
  - L: block load
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Tuple

REG = {
    "zero": 0,
    "at": 1,
    "v0": 2,
    "v1": 3,
    "a0": 4,
    "a1": 5,
    "a2": 6,
    "a3": 7,
    "t0": 8,
    "t1": 9,
    "t2": 10,
    "t3": 11,
    "t4": 12,
    "t5": 13,
    "t6": 14,
    "t7": 15,
    "s0": 16,
    "s1": 17,
    "s2": 18,
    "s3": 19,
    "s4": 20,
    "s5": 21,
    "s6": 22,
    "s7": 23,
    "t8": 24,
    "t9": 25,
    "k0": 26,
    "k1": 27,
    "gp": 28,
    "sp": 29,
    "fp": 30,
    "ra": 31,
}


def enc_r(rs: int, rt: int, rd: int, sh: int, fn: int) -> int:
    return ((rs & 31) << 21) | ((rt & 31) << 16) | ((rd & 31) << 11) | ((sh & 31) << 6) | (fn & 0x3F)


def enc_i(op: int, rs: int, rt: int, imm: int) -> int:
    return ((op & 0x3F) << 26) | ((rs & 31) << 21) | ((rt & 31) << 16) | (imm & 0xFFFF)


def enc_j(op: int, target: int) -> int:
    return ((op & 0x3F) << 26) | ((target >> 2) & 0x03FFFFFF)


@dataclass
class Asm:
    words: List[int]
    labels: Dict[str, int]
    fixups: List[Tuple[str, int, tuple]]

    def __init__(self) -> None:
        self.words = []
        self.labels = {}
        self.fixups = []

    def label(self, name: str) -> None:
        self.labels[name] = len(self.words)

    def emit(self, w: int) -> None:
        self.words.append(w & 0xFFFFFFFF)

    def lui(self, rt: str, imm: int) -> None:
        self.emit(enc_i(0x0F, 0, REG[rt], imm))

    def ori(self, rt: str, rs: str, imm: int) -> None:
        self.emit(enc_i(0x0D, REG[rs], REG[rt], imm))

    def andi(self, rt: str, rs: str, imm: int) -> None:
        self.emit(enc_i(0x0C, REG[rs], REG[rt], imm))

    def addiu(self, rt: str, rs: str, imm: int) -> None:
        self.emit(enc_i(0x09, REG[rs], REG[rt], imm))

    def lw(self, rt: str, off: int, rs: str) -> None:
        self.emit(enc_i(0x23, REG[rs], REG[rt], off))

    def sw(self, rt: str, off: int, rs: str) -> None:
        self.emit(enc_i(0x2B, REG[rs], REG[rt], off))

    def beq(self, rs: str, rt: str, target: str) -> None:
        idx = len(self.words)
        self.emit(0)
        self.fixups.append(("beq", idx, (rs, rt, target)))

    def bne(self, rs: str, rt: str, target: str) -> None:
        idx = len(self.words)
        self.emit(0)
        self.fixups.append(("bne", idx, (rs, rt, target)))

    def j(self, target: str) -> None:
        idx = len(self.words)
        self.emit(0)
        self.fixups.append(("j", idx, (target,)))

    def jal(self, target: str) -> None:
        idx = len(self.words)
        self.emit(0)
        self.fixups.append(("jal", idx, (target,)))

    def jr(self, rs: str) -> None:
        self.emit(enc_r(REG[rs], 0, 0, 0, 0x08))

    def sll(self, rd: str, rt: str, sh: int) -> None:
        self.emit(enc_r(0, REG[rt], REG[rd], sh, 0x00))

    def srl(self, rd: str, rt: str, sh: int) -> None:
        self.emit(enc_r(0, REG[rt], REG[rd], sh, 0x02))

    def addu(self, rd: str, rs: str, rt: str) -> None:
        self.emit(enc_r(REG[rs], REG[rt], REG[rd], 0, 0x21))

    def or_(self, rd: str, rs: str, rt: str) -> None:
        self.emit(enc_r(REG[rs], REG[rt], REG[rd], 0, 0x25))

    def nop(self) -> None:
        self.emit(0)

    def resolve(self) -> None:
        for kind, idx, args in self.fixups:
            if kind in ("beq", "bne"):
                rs, rt, target = args
                dst = self.labels[target]
                off = dst - (idx + 1)
                op = 0x04 if kind == "beq" else 0x05
                self.words[idx] = enc_i(op, REG[rs], REG[rt], off)
            else:
                (target,) = args
                op = 0x02 if kind == "j" else 0x03
                self.words[idx] = enc_j(op, self.labels[target] * 4)


def build_stage2() -> List[int]:
    a = Asm()

    a.label("start")
    a.lui("s0", 0x1000)
    a.addiu("s1", "s0", 0x0080)
    a.addiu("s2", "s0", 0x008C)
    a.addiu("s3", "s0", 0x0088)
    a.addiu("s4", "s0", 0x0090)

    for ch in b"IADTM BIOS\r\n":
        a.addiu("a0", "zero", ch)
        a.jal("uart_putc")
        a.nop()

    a.addiu("t0", "zero", 0x0200)
    a.lui("t1", 0xA5A5)
    a.ori("t1", "t1", 0x5A5A)
    a.sw("t1", 0, "t0")
    a.lw("t2", 0, "t0")
    a.bne("t1", "t2", "mem_fail")
    a.nop()

    a.lui("t1", 0x5AA5)
    a.ori("t1", "t1", 0xA55A)
    a.sw("t1", 0, "t0")
    a.lw("t2", 0, "t0")
    a.bne("t1", "t2", "mem_fail")
    a.nop()

    a.addiu("a0", "zero", ord("P"))
    a.jal("uart_putc")
    a.nop()
    a.j("cmd_loop")
    a.nop()

    a.label("mem_fail")
    a.addiu("a0", "zero", ord("F"))
    a.jal("uart_putc")
    a.nop()
    a.j("mem_fail")
    a.nop()

    a.label("cmd_loop")
    a.jal("uart_getc")
    a.nop()
    a.addiu("t0", "zero", ord("R"))
    a.beq("v0", "t0", "cmd_read")
    a.nop()
    a.addiu("t0", "zero", ord("W"))
    a.beq("v0", "t0", "cmd_write")
    a.nop()
    a.addiu("t0", "zero", ord("J"))
    a.beq("v0", "t0", "cmd_jump")
    a.nop()
    a.addiu("t0", "zero", ord("L"))
    a.beq("v0", "t0", "cmd_load")
    a.nop()
    a.addiu("a0", "zero", ord("?"))
    a.jal("uart_putc")
    a.nop()
    a.j("cmd_loop")
    a.nop()

    a.label("cmd_read")
    a.jal("recv_word")
    a.nop()
    a.addu("t0", "v0", "zero")
    a.lw("a0", 0, "t0")
    a.jal("send_word")
    a.nop()
    a.j("cmd_loop")
    a.nop()

    a.label("cmd_write")
    a.jal("recv_word")
    a.nop()
    a.addu("t0", "v0", "zero")
    a.jal("recv_word")
    a.nop()
    a.sw("v0", 0, "t0")
    a.addiu("a0", "zero", ord("K"))
    a.jal("uart_putc")
    a.nop()
    a.j("cmd_loop")
    a.nop()

    a.label("cmd_jump")
    a.jal("recv_word")
    a.nop()
    a.jr("v0")
    a.nop()

    a.label("cmd_load")
    a.jal("recv_word")
    a.nop()
    a.addu("t3", "v0", "zero")
    a.jal("recv_word")
    a.nop()
    a.addu("t0", "v0", "zero")
    a.label("load_loop")
    a.beq("t3", "zero", "load_done")
    a.nop()
    a.jal("recv_word")
    a.nop()
    a.sw("v0", 0, "t0")
    a.addiu("t0", "t0", 4)
    a.addiu("t3", "t3", -1)
    a.j("load_loop")
    a.nop()
    a.label("load_done")
    a.addiu("a0", "zero", ord("K"))
    a.jal("uart_putc")
    a.nop()
    a.j("cmd_loop")
    a.nop()

    a.label("uart_putc")
    a.sw("a0", 0, "s1")
    a.addiu("t0", "zero", 0x0100)
    a.sw("t0", 0, "s3")
    a.jr("ra")
    a.nop()

    a.label("uart_getc")
    a.label("getc_wait")
    a.lw("t0", 0, "s2")
    a.andi("t0", "t0", 0x0001)
    a.beq("t0", "zero", "getc_wait")
    a.nop()
    a.lw("v0", 0, "s4")
    a.andi("v0", "v0", 0x00FF)
    a.jr("ra")
    a.nop()

    a.label("recv_word")
    a.jal("uart_getc")
    a.nop()
    a.addu("t0", "v0", "zero")
    a.jal("uart_getc")
    a.nop()
    a.sll("v0", "v0", 8)
    a.or_("t0", "t0", "v0")
    a.jal("uart_getc")
    a.nop()
    a.sll("v0", "v0", 16)
    a.or_("t0", "t0", "v0")
    a.jal("uart_getc")
    a.nop()
    a.sll("v0", "v0", 24)
    a.or_("v0", "t0", "v0")
    a.jr("ra")
    a.nop()

    a.label("send_word")
    a.addu("t2", "a0", "zero")
    a.andi("a0", "t2", 0x00FF)
    a.jal("uart_putc")
    a.nop()
    a.srl("t2", "t2", 8)
    a.andi("a0", "t2", 0x00FF)
    a.jal("uart_putc")
    a.nop()
    a.srl("t2", "t2", 8)
    a.andi("a0", "t2", 0x00FF)
    a.jal("uart_putc")
    a.nop()
    a.srl("t2", "t2", 8)
    a.andi("a0", "t2", 0x00FF)
    a.jal("uart_putc")
    a.nop()
    a.jr("ra")
    a.nop()

    a.resolve()
    return a.words


def build_stage1(stage2_words: List[int]) -> List[int]:
    w: List[int] = []

    def emit(x: int) -> None:
        w.append(x & 0xFFFFFFFF)

    def lui(rt: str, imm: int) -> None:
        emit(enc_i(0x0F, 0, REG[rt], imm))

    def ori(rt: str, rs: str, imm: int) -> None:
        emit(enc_i(0x0D, REG[rs], REG[rt], imm))

    def sw(rt: str, off: int, rs: str) -> None:
        emit(enc_i(0x2B, REG[rs], REG[rt], off))

    def addiu(rt: str, rs: str, imm: int) -> None:
        emit(enc_i(0x09, REG[rs], REG[rt], imm))

    def jr(rs: str) -> None:
        emit(enc_r(REG[rs], 0, 0, 0, 0x08))

    def nop() -> None:
        emit(0)

    lui("s0", 0x0000)

    for i, word in enumerate(stage2_words):
        lui("t0", (word >> 16) & 0xFFFF)
        ori("t0", "t0", word & 0xFFFF)
        sw("t0", i * 4, "s0")

    addiu("t0", "zero", 0)
    jr("t0")
    nop()

    return w


def emit_boot_rom_sv(stage1_words: List[int], out_file: Path) -> None:
    lines = [
        "//---------------------------------------------------------------------------------------",
        "//  Auto-generated ROM image for EP4CE6 boot flow",
        "//  Stage-1 in boot ROM: copies stage-2 monitor into SDRAM and jumps to 0x0000_0000.",
        "//  Stage-2 in SDRAM: UART banner, SDRAM memtest, command loop (R/W/J/L).",
        "//---------------------------------------------------------------------------------------",
        "`default_nettype none",
        "module boot_rom_ahb (",
        "    input  wire [31:0] i_addr,",
        "    output logic [31:0] o_rdata",
        ");",
        "",
        "    always_comb begin",
        "        o_rdata = 32'h0000_0000;",
        "        if (i_addr[31:12] == 20'h1FC00) begin",
        "            unique case (i_addr[11:2])",
    ]

    for i, word in enumerate(stage1_words):
        lines.append(f"                10'h{i:03X}: o_rdata = 32'h{word:08X};")

    lines += [
        "                default: o_rdata = 32'h0000_0000;",
        "            endcase",
        "        end",
        "    end",
        "",
        "endmodule : boot_rom_ahb",
        "`default_nettype wire",
    ]

    out_file.write_text("\n".join(lines) + "\n", encoding="utf-8")


def write_word_dump(words: List[int], out_file: Path) -> None:
    with out_file.open("w", encoding="utf-8") as f:
        for i, w in enumerate(words):
            f.write(f"{i:04d}: {w:08X}\n")


def parse_args() -> argparse.Namespace:
    p = argparse.ArgumentParser(description="Generate SDRAM monitor and boot ROM image")
    p.add_argument("--boot-rom-out", type=Path, default=Path("../../hdl/boot_rom_ahb.sv"))
    p.add_argument("--out-dir", type=Path, default=Path("../out"))
    return p.parse_args()


def main() -> None:
    args = parse_args()
    script_dir = Path(__file__).resolve().parent

    boot_rom_out = (script_dir / args.boot_rom_out).resolve()
    out_dir = (script_dir / args.out_dir).resolve()
    out_dir.mkdir(parents=True, exist_ok=True)

    stage2 = build_stage2()
    stage1 = build_stage1(stage2)

    emit_boot_rom_sv(stage1, boot_rom_out)
    write_word_dump(stage2, out_dir / "stage2_words.txt")
    write_word_dump(stage1, out_dir / "stage1_words.txt")

    print(f"stage2_words={len(stage2)}")
    print(f"stage1_words={len(stage1)}")
    print(f"boot_rom_out={boot_rom_out}")
    print(f"out_dir={out_dir}")


if __name__ == "__main__":
    main()
