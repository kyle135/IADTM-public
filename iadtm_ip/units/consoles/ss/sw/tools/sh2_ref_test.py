#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Self-test for sh2_ref.py (Saturn Gate 1 reference interpreter).

  * The legal opcode set of SH-2 and SH-1 mode, and each opcode's mnemonic, match GNU
    binutils' disassembler (sh-elf-objdump -m sh2 / -m sh) for all 65536 opcodes.
  * Programs assembled with sh-elf-as give the results the manual defines: division
    sequences against Python, delayed branches, exceptions, the SH1 switch, carries
    and overflows, MAC, stores on the bus, and the trace comparison.
  * The cache model (class Cache) against HM tables 8.3 and 8.4, worked by hand.

Needs the sh-elf binutils (SH_CROSS, default /NAS/tools/sh-elf/bin/sh-elf-).
Run: python3 sh2_ref_test.py [-v]
"""

import contextlib
import io
import os
import random
import struct
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sh2_ref  # noqa: E402

CROSS = os.environ.get("SH_CROSS", "/NAS/tools/sh-elf/bin/sh-elf-")
STACK = 0x8000

# Vector table: 0 PC, 1 SP, 2 manual-reset PC (the same start), 3 manual-reset SP
# (STACK - 0x100, so a test can tell the resets apart), 4 illegal, 6 slot illegal, 9 address error, 11 NMI,
# 32 TRAPA #32, 40 an IRL interrupt. The exception handlers put their vector in r13 and
# sleep, except TRAPA's, which returns; the interrupt handlers add to r12 and return.
# They sit below 0x100 so that start stays at 0x112.
PRELUDE = """
        .text
        .long   start, {stack}, start, {stack} - 0x100, ill, 0, slot, 0, 0, adr, 0, nmi11
        .fill   20, 4, 0
        .long   trap32
        .fill   7, 4, 0
        .long   irq40
irq40:  add     #1, r12
        rte
        nop
nmi11:  add     #16, r12
        rte
        nop
        .org    0x100
ill:    mov     #4, r13
        sleep
slot:   mov     #6, r13
        sleep
adr:    mov     #9, r13
        sleep
trap32: mov     #32, r13
        rte
        nop
start:
"""


def assemble(body, isa="sh2"):
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "t.s")
        with open(src, "w") as f:
            f.write(PRELUDE.format(stack=STACK) + body + "\n")
        obj, elf, binary = (os.path.join(tmp, n) for n in ("t.o", "t.elf", "t.bin"))
        for cmd in ([CROSS + "as", "-big", f"--isa={isa}", "-o", obj, src],
                    [CROSS + "ld", "-EB", "-Ttext", "0", "-e", "0", "-o", elf, obj],
                    [CROSS + "objcopy", "-j", ".text", "-O", "binary", elf, binary]):
            result = subprocess.run(cmd, capture_output=True, text=True)
            if result.returncode:
                raise AssertionError(f"{' '.join(cmd)} failed:\n{result.stderr}")
        with open(binary, "rb") as f:
            return f.read()


def run(image, sh1=False, max_steps=10000):
    mem = sh2_ref.Memory([(0, 0x10000)])
    mem.load(0, image)
    cpu = sh2_ref.SH2(mem, sh1=sh1)
    cpu.reset()
    status = cpu.run(max_steps)
    assert status == "sleep", f"program did not reach SLEEP ({status})"
    return cpu


def label_addr(image, marker):
    """Address of a 4-byte marker word placed in the program."""
    return image.index(struct.pack(">I", marker))


def literal(name, value):
    return f"        .align 2\n{name}: .long {value:#x}\n"


class DecodeAgainstBinutils(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.dis = {}
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "all.bin")
            with open(path, "wb") as f:
                f.write(b"".join(struct.pack(">H", i) for i in range(65536)))
            for arch in ("sh", "sh2"):
                out = subprocess.run([CROSS + "objdump", "-b", "binary", "-m", arch, "-EB",
                                      "-D", path], capture_output=True, text=True,
                                     check=True).stdout
                names = {}
                for line in out.splitlines():
                    parts = line.split("\t")
                    if len(parts) < 3 or not parts[0].strip().endswith(":"):
                        continue
                    addr = int(parts[0].strip()[:-1], 16)
                    names[addr // 2] = parts[2].split()[0]
                assert len(names) == 65536, (arch, len(names))
                cls.dis[arch] = names

    def check(self, sh1, arch):
        table = sh2_ref.decode_table(sh1)
        legal_mismatch, name_mismatch = [], []
        for op in range(65536):
            ours = table[op]
            theirs = self.dis[arch][op]
            if (ours is None) != (theirs == ".word"):
                legal_mismatch.append(f"{op:04x}: model {ours.mnemonic if ours else 'illegal'},"
                                      f" objdump {theirs}")
            elif ours is not None and ours.mnemonic != theirs:
                name_mismatch.append(f"{op:04x}: model {ours.mnemonic}, objdump {theirs}")
        self.assertEqual(legal_mismatch[:20], [], f"{len(legal_mismatch)} opcodes differ")
        self.assertEqual(name_mismatch[:20], [], f"{len(name_mismatch)} mnemonics differ")

    def test_sh2_opcodes(self):
        self.check(False, "sh2")

    def test_sh1_opcodes(self):
        self.check(True, "sh")

    def test_sh2_only_count(self):
        sh2 = sum(e is not None for e in sh2_ref.decode_table(False))
        sh1 = sum(e is not None for e in sh2_ref.decode_table(True))
        # DMULS.L, DMULU.L, MUL.L, MAC.L, BT/S, BF/S: 256 each; DT, BRAF, BSRF: 16 each
        self.assertEqual(sh2 - sh1, 6 * 256 + 3 * 16)


class Division(unittest.TestCase):
    def test_unsigned_64_by_32(self):
        rng = random.Random(1)
        cases = [(0, 7, 3), (2, 0, 3), (0xFFFFFFFE, 0xFFFFFFFF, 0xFFFFFFFF)]
        cases += [(lambda d: (rng.randrange(d), rng.getrandbits(32), d))(rng.randrange(1, 1 << 32))
                  for _ in range(20)]
        for hi, lo, d in cases:
            body = ("        mov.l   Lhi, r1\n        mov.l   Llo, r2\n        mov.l   Ld, r0\n"
                    "        div0u\n        .rept 32\n        rotcl   r2\n        div1    r0, r1\n"
                    "        .endr\n        rotcl   r2\n        sleep\n"
                    + literal("Lhi", hi) + literal("Llo", lo) + literal("Ld", d))
            cpu = run(assemble(body))
            self.assertEqual(cpu.r[2], ((hi << 32) | lo) // d, f"{hi:x}:{lo:x} / {d:x}")

    def test_unsigned_32_by_16(self):
        rng = random.Random(2)
        for _ in range(20):
            d = rng.randrange(1, 1 << 16)
            n = rng.randrange(d << 16)
            body = ("        mov.l   Ln, r1\n        mov.l   Ld, r0\n        shll16  r0\n"
                    "        div0u\n        .rept 16\n        div1    r0, r1\n        .endr\n"
                    "        rotcl   r1\n        extu.w  r1, r1\n        sleep\n"
                    + literal("Ln", n) + literal("Ld", d))
            self.assertEqual(run(assemble(body)).r[1], n // d, f"{n:x} / {d:x}")

    def test_signed_32_by_32(self):
        rng = random.Random(3)
        cases = [(7, 2), (-7, 2), (7, -2), (-7, -2), (0x7FFFFFFF, 1), (-0x7FFFFFFF, 3)]
        cases += [(rng.randrange(-2**31 + 1, 2**31), rng.choice([-1, 1]) * rng.randrange(1, 2**31))
                  for _ in range(20)]
        for n, d in cases:
            body = ("        mov.l   Ln, r2\n        mov.l   Ld, r0\n"
                    "        mov     r2, r3\n        rotcl   r3\n        subc    r1, r1\n"
                    "        xor     r3, r3\n        subc    r3, r2\n        div0s   r0, r1\n"
                    "        .rept 32\n        rotcl   r2\n        div1    r0, r1\n        .endr\n"
                    "        rotcl   r2\n        addc    r3, r2\n        sleep\n"
                    + literal("Ln", n & 0xFFFFFFFF) + literal("Ld", d & 0xFFFFFFFF))
            q = abs(n) // abs(d) * (1 if (n < 0) == (d < 0) else -1)
            self.assertEqual(sh2_ref.sx(run(assemble(body)).r[2], 32), q, f"{n} / {d}")


class Branches(unittest.TestCase):
    def test_delay_slots(self):
        body = """
        mov     #0, r1
        bsr     sub
        mov     #5, r1
        add     #1, r1
        sleep
sub:    rts
        add     #10, r1
"""
        image = assemble(body)
        cpu = run(image)
        self.assertEqual(cpu.r[1], 16)
        pcs = [int(line.split()[1], 16) for line in cpu.trace if line.startswith("I")]
        start = 0x112
        # mov, bsr, slot mov, rts, slot add, add, sleep
        self.assertEqual(pcs, [start, start + 2, start + 4, start + 10, start + 12, start + 6,
                               start + 8])
        self.assertEqual(cpu.pr, start + 6)

    def test_bt_s_and_bf_s(self):
        body = """
        mov     #0, r1
        sett
        bt/s    1f
        add     #1, r1
        add     #100, r1
1:      clrt
        bt/s    2f
        add     #2, r1
        add     #4, r1
2:      sleep
"""
        # taken: slot runs (+1), skips +100; not taken: +2 runs as a normal instruction, +4
        self.assertEqual(run(assemble(body)).r[1], 7)

    def test_braf_bsrf_jmp(self):
        body = """
        mov     #(3f - 1f), r0
        braf    r0
        mov     #1, r1
1:      mov     #99, r1
        sleep
3:      mova    Lt, r0
        mov.l   @r0, r2
        jsr     @r2
        add     #2, r1
        sleep
        .align 2
Lt:     .long   tgt
tgt:    rts
        add     #4, r1
"""
        self.assertEqual(run(assemble(body)).r[1], 7)


class Exceptions(unittest.TestCase):
    def pushed(self, cpu):
        sp = cpu.r[15]
        return cpu.mem.read(sp, 4), cpu.mem.read(sp + 4, 4)   # PC, SR

    def test_general_illegal(self):
        image = assemble("        nop\n        .word 0xffff\n        sleep\n")
        cpu = run(image)
        self.assertEqual(cpu.r[13], 4)
        self.assertEqual(self.pushed(cpu), (0x114, 0xF0))
        self.assertIn(f"X 4 00000114 000000f0", cpu.trace)
        self.assertEqual(cpu.r[15], STACK - 8)

    def test_slot_illegal(self):
        image = assemble("        bra     1f\n        bra     1f\n1:      sleep\n")
        cpu = run(image)
        self.assertEqual(cpu.r[13], 6)
        self.assertEqual(self.pushed(cpu)[0], 0x116)          # the jump address (HM 4.5.3)

    def test_illegal_opcode_in_slot_is_slot_illegal(self):
        cpu = run(assemble("        bra     1f\n        .word 0xffff\n1:      sleep\n"))
        self.assertEqual(cpu.r[13], 6)

    def test_trapa_and_rte(self):
        body = """
        mov     #0, r12
        trapa   #32
        add     #1, r12
        sleep
"""
        cpu = run(assemble(body))
        self.assertEqual((cpu.r[13], cpu.r[12], cpu.r[15], cpu.sr), (32, 1, STACK, 0xF0))
        self.assertIn("X 32 00000116 000000f0", cpu.trace)

    def test_address_error(self):
        body = "        mov     #2, r1\n        mov.l   @r1, r2\n        sleep\n"
        cpu = run(assemble(body))
        self.assertEqual(cpu.r[13], 9)
        self.assertEqual(self.pushed(cpu)[0], 0x116)          # VERIFY 1: next instruction


class ManualChecks(unittest.TestCase):
    """Behaviour checked against the manuals (see sh2_ref.py's docstring for sources)."""

    @staticmethod
    def pushed_pc(cpu):
        return cpu.mem.read(cpu.r[15], 4)

    def test_pc_relative_in_a_delay_slot_uses_target_plus_2(self):
        # PM 6.33/6.36: in a slot, PC = branch destination + 2. Raw opcodes, since the
        # assembler would compute the displacement from the slot's own address.
        body = """
        bra     t1
        .word   0xc700          ! mova @(0,pc),r0
        nop
        .align  2
t1:     bra     t2
        .word   0x9100          ! mov.w @(0,pc),r1
        nop
        .align  2
        nop
t2:     bra     t3
        .word   0xd200          ! mov.l @(0,pc),r2
        nop
        .align  2
t3:     sleep
"""
        cpu = run(assemble(body))
        ipcs = [int(l.split()[1], 16) for l in cpu.trace if l.startswith("I")]
        t1, t2, t3 = ipcs[2], ipcs[4], ipcs[6]          # each branch's target
        self.assertEqual(cpu.r[0], (t1 + 2) & ~3)
        # t2 + 2 holds the next slot's opcode, 0xd200, sign-extended by MOV.W
        self.assertEqual(cpu.r[1], sh2_ref.sx(cpu.mem.read(t2 + 2, 2), 16) & 0xFFFFFFFF)
        self.assertEqual(cpu.r[1], 0xFFFFD200)
        self.assertEqual(cpu.r[2], cpu.mem.read((t3 + 2) & ~3, 4))

    def test_address_error_lets_the_instruction_complete(self):
        # HM 4.3.2: handling starts after the instruction completes; the PC pushed is
        # the next instruction's. Faulting read = 0 (model's choice, VERIFY C).
        body = "        mov     #2, r1\n        mov     #-1, r2\n        mov.l   @r1+, r2\n        sleep\n"
        cpu = run(assemble(body))
        self.assertEqual((cpu.r[13], cpu.r[1], cpu.r[2]), (9, 6, 0))
        self.assertEqual(self.pushed_pc(cpu), 0x118)

    def test_faulting_store_and_mac_second_operand(self):
        body = """
        mova    Ld, r0
        mov     r0, r1          ! aligned
        mov     r0, r2
        add     #1, r2          ! odd: the second operand read faults
        mov     #9, r3
        mov.w   r3, @r2         ! faulting store first: no S record
        sleep
        .align  2
Ld:     .long   0x00020003
"""
        cpu = run(assemble(body))
        self.assertEqual(cpu.r[13], 9)
        self.assertFalse([l for l in cpu.trace if l.startswith("S") and "f" != l.split()[2]])
        body = body.replace("mov.w   r3, @r2         ! faulting store first: no S record",
                            "mac.w   @r2+, @r1+")
        cpu = run(assemble(body))
        self.assertEqual(cpu.r[13], 9)
        ld = next(int(l.split()[2], 16) for l in cpu.trace if l.startswith("R 0 "))
        self.assertEqual((cpu.r[1], cpu.r[2]), (ld + 2, ld + 3))   # both incremented

    def test_address_error_in_a_slot_waits_and_pushes_the_target(self):
        # HM 4.6.1: no address error between a delayed branch and its slot; the slot
        # completes and the PC pushed is the branch target
        body = "        mov     #2, r1\n        bra     1f\n        mov.l   @r1, r2\n        nop\n1:      sleep\n"
        cpu = run(assemble(body))
        self.assertEqual(cpu.r[13], 9)
        self.assertEqual(self.pushed_pc(cpu), 0x11a)

    def test_sh1_mach_is_10_bits(self):
        # PM 6.28: LDS to MACH keeps 10 bits on the SH-1, bit 9 copied upward
        body = """
        mov.l   La, r0
        lds     r0, mach
        sts     mach, r1
        mov.l   Lb, r0
        lds     r0, mach
        sts     mach, r2
        sleep
""" + literal("La", 0x12345) + literal("Lb", 0x1FF)
        image = assemble(body, isa="sh")
        self.assertEqual((run(image, sh1=True).r[1], run(image, sh1=True).r[2]), (0xFFFFFF45, 0x1FF))
        self.assertEqual((run(image).r[1], run(image).r[2]), (0x12345, 0x1FF))

    def test_sh1_mac_w_is_42_bits(self):
        # PM 6.31: S = 0 is 16 x 16 + 42 -> 42 bits on the SH-1, 64 bits on the SH-2
        body = """
        mov     #0x7f, r0
        shll    r0
        shll    r0
        add     #3, r0          ! 0x1ff
        lds     r0, mach
        mov     #-1, r0
        lds     r0, macl
        mova    Lone, r0
        mov     r0, r1
        mov     r0, r2
        mac.w   @r1+, @r2+      ! + 1 * 1
        sts     mach, r3
        sts     macl, r4
        sleep
        .align  2
Lone:   .word   1
"""
        image = assemble(body, isa="sh")
        self.assertEqual((run(image).r[3], run(image).r[4]), (0x200, 0))
        self.assertEqual((run(image, sh1=True).r[3], run(image, sh1=True).r[4]), (0xFFFFFE00, 0))

    def test_mac_w_saturation_mach_bit_0_on_sh1_only(self):
        # PM 6.31 pseudocode: MACH |= 1 on overflow, SH-1 only (VERIFY A)
        body = """
        mova    Ld, r0
        mov     r0, r1
        mov     r0, r2
        mov.l   Lbig, r3
        lds     r3, macl
        mov     #0x10, r3
        lds     r3, mach
        mov     #2, r3
        ldc     r3, sr          ! S = 1
        mac.w   @r1+, @r2+      ! 0x7ffffff0 + 0x7fff * 0x7fff overflows
        sts     mach, r5
        sts     macl, r6
        sleep
        .align  2
Ld:     .word   0x7fff
        .align  2
Lbig:   .long   0x7ffffff0
"""
        image = assemble(body, isa="sh")
        self.assertEqual((run(image).r[5], run(image).r[6]), (0x10, 0x7FFFFFFF))
        self.assertEqual((run(image, sh1=True).r[5], run(image, sh1=True).r[6]), (0x11, 0x7FFFFFFF))

    def test_mac_l_saturates_at_48_bits(self):
        # PM 6.29 text: S = 1 uses the low 48 bits of MAC, range FFFF8000:00000000 to
        # 00007FFF:FFFFFFFF (VERIFY B)
        def mac_l(mach, macl, a, b):
            body = f"""
        mova    La, r0
        mov     r0, r1
        mova    Lb, r0
        mov     r0, r2
        mov.l   Lh, r3
        lds     r3, mach
        mov.l   Ll, r3
        lds     r3, macl
        mov     #2, r3
        ldc     r3, sr
        mac.l   @r1+, @r2+
        sts     mach, r5
        sts     macl, r6
        sleep
        .align  2
La:     .long   {a & 0xFFFFFFFF:#x}
Lb:     .long   {b & 0xFFFFFFFF:#x}
Lh:     .long   {mach:#x}
Ll:     .long   {macl:#x}
"""
            cpu = run(assemble(body))
            return cpu.r[5], cpu.r[6]
        neg15 = (0xFFFFFFFF, 0xFFFFFFF1)
        self.assertEqual(mac_l(*neg15, -3, 5), (0xFFFFFFFF, 0xFFFFFFE2))     # -15 - 15
        self.assertEqual(mac_l(0x00007FFF, 0xFFFFFFF0, 0x100, 1), (0x00007FFF, 0xFFFFFFFF))
        self.assertEqual(mac_l(0, 0, -0x80000000, 0x7FFFFFFF), (0xFFFF8000, 0))
        self.assertEqual(mac_l(0x12340000, 5, 1, 1), (0, 6))     # MACH bits 31-16 ignored


class Sh1Switch(unittest.TestCase):
    SH2_ONLY = ["dt r0", "mul.l r0,r1", "dmuls.l r0,r1", "dmulu.l r0,r1",
                "mac.l @r0+,@r1+", "braf r0", "bsrf r0", "bt/s 1f", "bf/s 1f"]

    def test_sh2_only_instructions_trap_in_sh1(self):
        for ins in self.SH2_ONLY:
            body = f"        nop\n        {ins}\n        nop\n1:      sleep\n"
            image = assemble(body)
            cpu = run(image, sh1=True)
            self.assertEqual(cpu.r[13], 4, ins)
            self.assertEqual(cpu.mem.read(cpu.r[15], 4), 0x114, ins)

    def test_sh2_only_instruction_in_slot_is_slot_illegal(self):
        cpu = run(assemble("        bra     1f\n        dt      r0\n1:      sleep\n"), sh1=True)
        self.assertEqual(cpu.r[13], 6)
        cpu = run(assemble("        bra     1f\n        dt      r0\n1:      sleep\n"))
        self.assertEqual(cpu.r[13], 0)                        # SH-2: dt runs in the slot

    def test_sh1_program_same_in_both_modes(self):
        body = """
        mov     #3, r0
1:      add     #-1, r0
        cmp/eq  #0, r0
        bf      1b
        mov     #7, r1
        mov     #-5, r2
        muls.w  r1, r2
        sts     macl, r3
        sleep
"""
        image = assemble(body, isa="sh")
        a, b = run(image), run(image, sh1=True)
        self.assertEqual(a.trace, b.trace)
        self.assertEqual(a.r[3], (-35) & 0xFFFFFFFF)


class Arithmetic(unittest.TestCase):
    def test_carry_chain_and_overflow(self):
        body = """
        mov.l   La, r1
        mov.l   Lb, r2
        mov     #1, r3
        mov     #0, r4
        clrt
        addc    r1, r1          ! ffffffff + ffffffff -> fffffffe, T = 1
        addc    r4, r3          ! 1 + 0 + 1 = 2, T = 0
        mov.l   Lmax, r5
        mov     #1, r6
        addv    r6, r5          ! 7fffffff + 1 overflows
        movt    r7
        mov     #0, r8
        mov     #1, r9
        clrt
        subc    r9, r8          ! 0 - 1 -> ffffffff, T = 1
        movt    r10
        mov     #0, r11
        negc    r11, r11        ! 0 - 0 - T(1) = ffffffff, T = 1
        sleep
""" + literal("La", 0xFFFFFFFF) + literal("Lb", 0) + literal("Lmax", 0x7FFFFFFF)
        c = run(assemble(body))
        self.assertEqual((c.r[1], c.r[3], c.r[5], c.r[7]), (0xFFFFFFFE, 2, 0x80000000, 1))
        self.assertEqual((c.r[8], c.r[10], c.r[11], c.t), (0xFFFFFFFF, 1, 0xFFFFFFFF, 1))

    def test_moves_and_bytes(self):
        body = """
        mov.l   Lv, r1
        swap.b  r1, r2
        swap.w  r1, r3
        mov.l   Lw, r4
        mov     r4, r5
        xtrct   r1, r5
        cmp/str r1, r4          ! bytes 0x34 equal -> T = 1
        movt    r6
        mov.w   Lh, r7          ! sign-extended
        mov     #-1, r8
        extu.b  r8, r9
        exts.w  r7, r10
        sleep
""" + literal("Lv", 0x12345678) + literal("Lw", 0xAA34BBCC) + "Lh:     .word   0x8001\n"
        c = run(assemble(body))
        self.assertEqual((c.r[2], c.r[3]), (0x12347856, 0x56781234))
        self.assertEqual((c.r[5], c.r[6]), (0x5678AA34, 1))
        self.assertEqual((c.r[7], c.r[9], c.r[10]), (0xFFFF8001, 0xFF, 0xFFFF8001))

    def test_mac_w_and_saturation(self):
        body = """
        mova    Ldata, r0
        mov     r0, r1
        mov     r0, r2
        clrmac
        mac.w   @r1+, @r2+      ! 0x7fff * 0x7fff
        mac.w   @r1+, @r2+      ! + (-2) * (-2)
        sts     mach, r3
        sts     macl, r4
        mova    Ldata, r0
        mov     r0, r1
        mov.l   Lbig, r5
        lds     r5, macl
        mov     #0, r5
        lds     r5, mach
        mov     #2, r6
        ldc     r6, sr          ! S = 1
        mov     r0, r2
        mac.w   @r1+, @r2+      ! 7ffffff0 + 3fff0001 saturates
        sts     macl, r7
        sleep
        .align 2
Ldata:  .word   0x7fff, 0xfffe
Lbig:   .long   0x7ffffff0
"""
        c = run(assemble(body))
        self.assertEqual((c.r[3], c.r[4]), (0, 0x7FFF * 0x7FFF + 4))
        self.assertEqual(c.r[7], 0x7FFFFFFF)

    def test_dmuls_and_tas(self):
        body = """
        mov     #-3, r1
        mov.l   Lv, r2
        dmuls.l r1, r2
        sts     mach, r3
        sts     macl, r4
        mova    Lb, r0
        mov     r0, r5
        tas.b   @r5             ! byte was 0 -> T = 1, now 0x80
        movt    r6
        mov.b   @r5, r7
        sleep
""" + literal("Lv", 0x40000000) + "Lb:     .long   0\n"
        c = run(assemble(body))
        p = (-3 * 0x40000000) & 0xFFFFFFFFFFFFFFFF
        self.assertEqual((c.r[3], c.r[4]), (p >> 32, p & 0xFFFFFFFF))
        self.assertEqual((c.r[6], c.r[7]), (1, 0xFFFFFF80))


GCC_CRT = """
        .section .vectors,"ax"
        .long   _start, 0x8000
        .text
        .global _start
_start: mov.l   Lmain, r0
        jsr     @r0
        nop
        sleep
        .align 2
Lmain:  .long   _main
"""

GCC_PROGRAM = """
volatile int in[6] = {-1000003, 7, (int)4000000000u, 12345, -123456789, 987654321};
volatile int out[4];
int main(void) {
    int a = in[0], b = in[1];
    unsigned c = in[2], d = in[3];
    long long p = (long long)in[4] * (long long)in[5] * 3;
    out[0] = a / b;
    out[1] = c % d + c / d;
    out[2] = (int)(p >> 32);
    out[3] = (int)p;
    return 0;
}
"""


@unittest.skipUnless(os.path.exists(CROSS + "gcc"), "sh-elf-gcc not built")
class GccProgram(unittest.TestCase):
    def test_libgcc_division_and_64bit_multiply(self):
        """libgcc's __sdivsi3/__udivsi3 (DIV0S, DIV0U, DIV1 sequences) and DMULS.L."""
        with tempfile.TemporaryDirectory() as tmp:
            crt, src, elf, binary = (os.path.join(tmp, n) for n in
                                     ("crt.s", "t.c", "t.elf", "t.bin"))
            with open(crt, "w") as f:
                f.write(GCC_CRT)
            with open(src, "w") as f:
                f.write(GCC_PROGRAM)
            subprocess.run([CROSS + "gcc", "-m2", "-mb", "-O2", "-ffreestanding", "-nostdlib",
                            "-Wl,-Ttext=0x100,--section-start=.vectors=0,-e,_start",
                            "-o", elf, crt, src, "-lgcc"], check=True, capture_output=True)
            subprocess.run([CROSS + "objcopy", "-j", ".vectors", "-j", ".text", "-j", ".data",
                            "-O", "binary", elf, binary], check=True)
            nm = subprocess.run([CROSS + "nm", elf], check=True, capture_output=True,
                                text=True).stdout
            out = next(int(l.split()[0], 16) for l in nm.splitlines() if l.endswith(" _out"))
            with open(binary, "rb") as f:
                cpu = run(f.read())
        got = [sh2_ref.sx(cpu.mem.read(out + 4 * i, 4), 32) for i in range(4)]
        p = (-123456789 * 987654321 * 3) & 0xFFFFFFFFFFFFFFFF
        self.assertEqual(got, [int(-1000003 / 7), 4000000000 % 12345 + 4000000000 // 12345,
                               sh2_ref.sx(p >> 32, 32), sh2_ref.sx(p, 32)])
        used = {sh2_ref.decode_table(False)[int(l.split()[2], 16)].mnemonic
                for l in cpu.trace if l[0] == "I"}
        self.assertTrue({"div0s", "div0u", "div1", "dmuls.l"} <= used, sorted(used))


# For the interrupt tests: I = 0 from instruction #3 on (after the LDC), then NOPs.
# Instruction #k is at 0x112 + 2k: #3 = 0x118 (first NOP), #4 = 0x11a, ...
IRQ_BODY = """
        mov     #0, r12
        mov     #0, r0
        ldc     r0, sr
        .rept   8
        nop
        .endr
        sleep
"""


def irq_run(image, irl=None, nmi=(), points=None, module=None, vecmd=True, nmi_pin=None):
    """vecmd: set ICR.VECMD after reset, as if the program had, so IRL interrupts use
    the scheduled (external) vector; the IRL tests below rely on vector 40."""
    mem = sh2_ref.Memory([(0, 0x10000)])
    mem.load(0, image)
    cpu = sh2_ref.SH2(mem)
    cpu.irl_schedule = dict(irl or {})
    cpu.nmi_schedule = set(nmi)
    cpu.nmi_pin_schedule = dict(nmi_pin or {})
    for step, source, on in (module or ()):
        cpu.module_schedule.setdefault(step, []).append((source, on))
    if points is not None:
        cpu.replay_interrupts = True
        cpu.interrupt_points = {k: list(v) for k, v in points.items()}
    cpu.reset()
    if vecmd:
        cpu.intc["icr"] |= sh2_ref.ICR_VECMD
    assert cpu.run(1000) == "sleep"
    return cpu


def intc_program(writes, nops=8):
    """A program that writes 16-bit INTC registers [(address, value)], lowers SR.I to
    0 with LDC, then runs NOPs and sleeps. Returns (image, first): instruction #first
    is the first NOP, so the first boundary that accepts an interrupt is #first + 1
    (the one before #first follows the LDC). Instruction #k is at 0x112 + 2k."""
    lines = ["        mov     #0, r12"]
    for k, _ in enumerate(writes):
        lines += [f"        mov.l   La{k}, r1", f"        mov.w   Lv{k}, r0",
                  "        mov.w   r0, @r1"]
    lines += ["        mov     #0, r0", "        ldc     r0, sr"]
    lines += ["        nop"] * nops + ["        sleep", "        .align  2"]
    lines += [f"La{k}:   .long   {a:#x}" for k, (a, _) in enumerate(writes)]
    lines += [f"Lv{k}:   .word   {v:#x}" for k, (_, v) in enumerate(writes)]
    return assemble("\n".join(lines) + "\n"), 1 + 3 * len(writes) + 2


ICR, IPRA, IPRB, VCRA, VCRC, VCRD, VCRWDT = (0xFFFFFEE0, 0xFFFFFEE2, 0xFFFFFE60,
                                            0xFFFFFE62, 0xFFFFFE66, 0xFFFFFE68, 0xFFFFFEE4)


class Interrupts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.image = assemble(IRQ_BODY)

    def test_irl_waits_out_ldc_then_enters_and_returns(self):
        # IRL 5 rises before #3, right after LDC lowered I: not accepted there (VERIFY
        # 7), taken before #4; it drops before #6, inside the handler
        cpu = irq_run(self.image, irl={3: (5, 40), 6: (0, 0)})
        self.assertEqual(cpu.r[12], 1)
        x = [l for l in cpu.trace if l.startswith("X")]
        self.assertEqual(x, ["X 40 0000011a 00000000 irl5"])
        k = cpu.trace.index(x[0])
        self.assertEqual(cpu.trace[k + 1:k + 5], [
            f"S {STACK - 4:08x} f 00000000 0000011a",
            f"S {STACK - 8:08x} f 0000011a 0000011a",
            f"R 15 {STACK - 8:08x} 0000011a",
            "R sr 00000050 0000011a"])
        ipcs = [int(l.split()[1], 16) for l in cpu.trace if l.startswith("I")]
        self.assertEqual(ipcs[3:8], [0x118, 0xA4, 0xA6, 0xA8, 0x11A])   # handler, back
        self.assertEqual((cpu.sr, cpu.r[15]), (0, STACK))

    def test_irl_not_above_mask_is_not_taken(self):
        cpu = irq_run(assemble("        mov #0, r12\n        nop\n        nop\n        sleep\n"),
                      irl={0: (15, 40)})                     # I = 15 from reset
        self.assertEqual(cpu.r[12], 0)
        self.assertFalse([l for l in cpu.trace if l.startswith("X")])

    def test_nmi_ignores_the_mask(self):
        cpu = irq_run(assemble("        mov #0, r12\n        nop\n        nop\n        sleep\n"),
                      nmi={1})
        self.assertEqual(cpu.r[12], 16)
        self.assertIn("X 11 00000114 000000f0 nmi", cpu.trace)
        self.assertIn("R sr 000000f0 00000114", cpu.trace)

    def test_replay_matches_free_run(self):
        free = irq_run(self.image, irl={3: (5, 40), 6: (0, 0)})
        with tempfile.TemporaryDirectory() as tmp:
            rtl = os.path.join(tmp, "rtl.trace")
            with open(rtl, "w") as f:
                f.write("\n".join(free.trace) + "\n")
            points = sh2_ref.interrupt_points(rtl)
            self.assertEqual(points, {4: [(40, "irl", 5)]})
            bare = irq_run(self.image, points=points)            # no pin schedule
            self.assertEqual(bare.trace, free.trace)
            pins = irq_run(self.image, irl={3: (5, 40), 6: (0, 0)}, points=points)
            self.assertEqual((pins.trace, pins.irq_latency, pins.irq_missed),
                             (free.trace, [0], []))
            ref = os.path.join(tmp, "ref.trace")
            with open(ref, "w") as f:
                f.write("\n".join(pins.trace) + "\n")
            self.assertEqual(sh2_ref.compare_traces(ref, rtl), [])

    def test_replay_records_latency(self):
        # the RTL takes it two boundaries after the pins allow it
        cpu = irq_run(self.image, irl={3: (5, 40), 9: (0, 0)},
                      points={6: [(40, "irl", 5)]})
        self.assertEqual((cpu.irq_latency, cpu.irq_missed), ([2], []))
        self.assertIn("X 40 0000011e 00000000 irl5", cpu.trace)

    def test_replay_records_missed(self):
        cpu = irq_run(self.image, irl={3: (5, 40), 6: (0, 0)}, points={})
        self.assertEqual(cpu.irq_missed, [(6, 0x11E, 2)])

    def test_replay_errors(self):
        cases = {
            "level not above SR.I": dict(points={2: [(40, "irl", 5)]}),     # I still 15
            "right after LDC": dict(points={3: [(40, "irl", 5)]}),
            "vector differs from the pins": dict(irl={3: (5, 40)}, points={4: [(41, "irl", 5)]}),
            "level differs from the pins": dict(irl={3: (5, 40)}, points={4: [(40, "irl", 6)]}),
        }
        for name, kwargs in cases.items():
            with self.assertRaises(sh2_ref.ModelError, msg=name):
                irq_run(self.image, **kwargs)

    def test_replay_between_branch_and_slot_is_an_error(self):
        image = assemble("        mov #0, r0\n        ldc r0, sr\n        nop\n"
                         "        bra 1f\n        nop\n1:      nop\n        sleep\n")
        irq_run(image, points={5: [(40, "irl", 5)]})          # after the slot: fine
        with self.assertRaises(sh2_ref.ModelError):
            irq_run(image, points={4: [(40, "irl", 5)]})      # between bra and its slot

    def test_two_interrupts_at_one_boundary(self):
        # NMI and IRL both due: NMI first; IRL 5 is masked by I = 15 until NMI's RTE
        cpu = irq_run(self.image, irl={4: (5, 40), 8: (0, 0)}, nmi={4})   # drops in its handler
        x = [l.split()[-1] for l in cpu.trace if l.startswith("X")]
        self.assertEqual((x, cpu.r[12]), (["nmi", "irl5"], 17))

    def test_command_line(self):
        with tempfile.TemporaryDirectory() as tmp:
            img, ref, rtl = (os.path.join(tmp, n) for n in ("t.bin", "ref.trace", "rtl.trace"))
            image, first = intc_program([(ICR, 1)])          # VECMD = 1: external vector
            with open(img, "wb") as f:
                f.write(image)
            run = ["run", "--image", img, "--irl", f"{first}:5:40", "--irl", f"{first + 3}:0:0"]
            self.assertEqual(sh2_ref.main(run + ["--trace", rtl]), 0)
            self.assertEqual(sh2_ref.main(run + ["--trace", ref, "--rtl-trace", rtl]), 0)
            self.assertEqual(sh2_ref.main(["compare", "--ref", ref, "--rtl", rtl]), 0)
            # without the IRL interrupt in the reference, the X streams differ
            self.assertEqual(sh2_ref.main(["run", "--image", img, "--trace", ref]), 0)
            self.assertEqual(sh2_ref.main(["compare", "--ref", ref, "--rtl", rtl]), 1)


class ModuleInterrupts(unittest.TestCase):
    def test_intc_registers(self):
        regs = [ICR, IPRA, VCRWDT, IPRB, VCRA, 0xFFFFFE64, VCRC, VCRD]
        body = "".join(f"        mov.l   La{k}, r1\n        mov.w   r0, @r1\n        mov.w   @r1, r{k + 2}\n"
                       for k in range(len(regs)))
        body = "        mov     #-1, r0\n" + body + """
        mov.l   Ldma, r1
        mov.l   r0, @r1         ! VCRDMA0, 32-bit
        mov.l   @r1, r10
        mov.l   Ldiv, r1
        mov.l   r0, @r1         ! VCRDIV keeps 16 bits
        mov.l   @r1, r11
        mov.l   La1, r1
        mov     #0, r0
        mov.b   r0, @r1         ! IPRA high byte only
        mov.w   @r1, r12
        sleep
        .align  2
""" + "".join(f"La{k}:   .long   {a:#x}\n" for k, a in enumerate(regs)) + \
            "Ldma:   .long   0xffffffa0\nLdiv:   .long   0xffffff0c\n"
        cpu = run(assemble(body))
        got = [cpu.r[k + 2] & 0xFFFF for k in range(len(regs))]
        self.assertEqual(got, [0x8101, 0xFFF0, 0x7F7F, 0xFF00, 0x7F7F, 0x7F7F, 0x7F7F, 0x7F00])
        self.assertEqual((cpu.r[10], cpu.r[11], cpu.r[12] & 0xFFFF), (0xFF, 0xFFFF, 0x00F0))
        self.assertFalse([l for l in cpu.trace if l.startswith("S")])   # not bus stores

    def test_unmodeled_registers_and_sizes_stop_the_run(self):
        for body in ("        mov.l   L, r1\n        mov.w   @r1, r0\n        sleep\n"
                     "        .align  2\nL:      .long   0xfffffe10\n",     # FRT: Gate 2
                     "        mov.l   L, r1\n        mov.w   @r1, r0\n        sleep\n"
                     "        .align  2\nL:      .long   0xffffffa0\n"):    # VCRDMA0 word
            with self.assertRaises(sh2_ref.ModelError):
                run(assemble(body))

    def test_table_4_6_onchip_accesses_are_address_errors(self):
        # each faulting access completes (read 0, write dropped), then vector 9 with
        # the address after it saved; r0 = 0x55 shows a dropped read did not load
        for op, addr in (("mov.b   @r1, r0", 0xFFFFFFA0),      # byte in FFFFFF00-FFFFFFFF
                         ("mov.l   @r1, r0", 0xFFFFFE60),      # long in FFFFFE00-FFFFFEFF
                         ("mov.l   r0, @r1", 0xFFFFFE10),      # (FRT: the error comes first)
                         ("tas.b   @r1", 0xFFFFFEE0)):         # TAS.B on chip
            body = (f"        mov     #0x55, r0\n        mov.l   L, r1\n        {op}\n"
                    f"        sleep\n        .align  2\nL:      .long   {addr:#x}\n")
            cpu = run(assemble(body))
            self.assertEqual((cpu.r[13], cpu.mem.read(cpu.r[15], 4), cpu.r[0] & 0xFF),
                             (9, 0x118, 0 if op.startswith("mov.b") or op.startswith("mov.l   @")
                              else 0x55), op)
            stores = [l.split()[1] for l in cpu.trace if l.startswith("S")]
            self.assertEqual(stores, [f"{STACK - 4:08x}", f"{STACK - 8:08x}"], op)

    def test_word_and_byte_onchip_accesses_are_not_errors(self):
        # ICR word, ICR byte (FFFFFE00-FEFF), VCRDIV word (FFFFFF00-FFFF)
        for op, addr in (("mov.w   @r1, r0", 0xFFFFFEE0), ("mov.b   @r1, r0", 0xFFFFFEE0),
                         ("mov.w   @r1, r0", 0xFFFFFF0C)):
            body = (f"        mov     #0, r13\n        mov.l   L, r1\n        {op}\n"
                    f"        sleep\n        .align  2\nL:      .long   {addr:#x}\n")
            self.assertEqual(run(assemble(body)).r[13], 0, op)

    def test_fetch_from_onchip_area_is_an_address_error(self):
        body = "        mov.l   L, r1\n        jmp     @r1\n        nop\n        sleep\n" \
               "        .align  2\nL:      .long   0xfffffe00\n"
        cpu = run(assemble(body))
        self.assertEqual((cpu.r[13], cpu.mem.read(cpu.r[15], 4)), (9, 0xFFFFFE00))

    def test_module_interrupt_uses_ipr_level_and_vcr_vector(self):
        # FRT level 5 (IPRB bits 11-8), overflow vector 40 (VCRD bits 14-8)
        image, first = intc_program([(IPRB, 0x0500), (VCRD, 40 << 8)])
        cpu = irq_run(image, module=[(0, "frt-ovi", True), (first + 3, "frt-ovi", False)])
        pc = 0x112 + 2 * (first + 1)
        self.assertEqual(cpu.r[12], 1)
        self.assertEqual([l for l in cpu.trace if l.startswith("X")],
                         [f"X 40 {pc:08x} 00000000 frt-ovi"])
        self.assertIn(f"R sr 00000050 {pc:08x}", cpu.trace)

    def test_level_0_masks_a_module(self):
        image, first = intc_program([(VCRD, 40 << 8)])             # IPRB still 0
        self.assertEqual(irq_run(image, module=[(0, "frt-ovi", True)]).r[12], 0)

    def test_priority_order(self):
        def order(writes, irl=None, module=()):
            image, first = intc_program(writes, nops=12)
            cpu = irq_run(image, irl=irl, module=module)
            return [l.split()[-1] for l in cpu.trace if l.startswith("X")]
        frt5 = [(IPRB, 0x0500), (VCRC, (40 << 8) | 40), (VCRD, 40 << 8)]
        # same level: FRT OCI before OVI (table 5.4); each drops inside its handler
        image, first = intc_program(frt5, nops=12)
        got = order(frt5, module=[(0, "frt-ovi", True), (0, "frt-oci", True),
                                  (first + 3, "frt-oci", False), (first + 6, "frt-ovi", False)])
        self.assertEqual(got, ["frt-oci", "frt-ovi"])
        # same level: IRL before a module
        got = order(frt5, irl={0: (5, 40), first + 3: (0, 0)},
                    module=[(0, "frt-ovi", True), (first + 6, "frt-ovi", False)])
        self.assertEqual(got, ["irl5", "frt-ovi"])
        # a higher module level beats IRL
        frt6 = [(IPRB, 0x0600)] + frt5[1:]
        got = order(frt6, irl={0: (5, 40), first + 6: (0, 0)},
                    module=[(0, "frt-ovi", True), (first + 3, "frt-ovi", False)])
        self.assertEqual(got, ["frt-ovi", "irl5"])

    def test_irl_auto_vectors(self):
        # HM table 5.3: levels 15/14 -> 71, 13/12 -> 70, ..., 3/2 -> 65, 1 -> 64
        cpu = sh2_ref.SH2(sh2_ref.Memory([(0, 4)]))
        self.assertEqual([cpu.irl_vector(l, 99) for l in range(15, 0, -1)],
                         [71, 71, 70, 70, 69, 69, 68, 68, 67, 67, 66, 66, 65, 65, 64])
        cpu.intc["icr"] |= sh2_ref.ICR_VECMD
        self.assertEqual(cpu.irl_vector(5, 99), 99)
        # in a program: VECMD = 0, IRL 5 takes vector 66 (VBR moved so 66 -> irq40)
        body = """
        mova    Lvt, r0
        add     #-128, r0
        add     #-128, r0
        add     #-8, r0
        ldc     r0, vbr         ! VBR + 66 * 4 = Lvt
        mov     #0, r12
        mov     #0, r0
        ldc     r0, sr
        .rept   6
        nop
        .endr
        sleep
        .align  2
Lvt:    .long   irq40
"""
        cpu = irq_run(assemble(body), irl={0: (5, 0), 10: (0, 0)}, vecmd=False)
        self.assertEqual(cpu.r[12], 1)
        self.assertEqual([l.split()[1] for l in cpu.trace if l.startswith("X")], ["66"])

    def test_replay(self):
        image, first = intc_program([(IPRB, 0x0500), (VCRD, 40 << 8)])
        sched = [(0, "frt-ovi", True), (first + 3, "frt-ovi", False)]
        free = irq_run(image, module=sched)
        with tempfile.TemporaryDirectory() as tmp:
            rtl = os.path.join(tmp, "rtl.trace")
            with open(rtl, "w") as f:
                f.write("\n".join(free.trace) + "\n")
            points = sh2_ref.interrupt_points(rtl)
        self.assertEqual(points, {first + 1: [(40, "frt-ovi", None)]})
        self.assertEqual(irq_run(image, points=points).trace, free.trace)
        pins = irq_run(image, points=points, module=sched)
        self.assertEqual((pins.trace, pins.irq_latency), (free.trace, [0]))
        bad = {
            "wrong vector": {first + 1: [(41, "frt-ovi", None)]},
            "level 0 (IPR not yet written)": {1: [(40, "frt-ovi", None)]},
            "not requested": {first + 1: [(40, "frt-oci", None)]},
        }
        for name, pts in bad.items():
            with self.assertRaises(sh2_ref.ModelError, msg=name):
                irq_run(image, points=pts, module=sched if name == "not requested" else None)

    def test_command_line(self):
        image, first = intc_program([(IPRB, 0x0500), (VCRD, 40 << 8)])
        with tempfile.TemporaryDirectory() as tmp:
            img, trace = os.path.join(tmp, "t.bin"), os.path.join(tmp, "t.trace")
            with open(img, "wb") as f:
                f.write(image)
            self.assertEqual(sh2_ref.main(["run", "--image", img, "--trace", trace,
                                           "--module", "0:frt-ovi:1",
                                           "--module", f"{first + 3}:frt-ovi:0"]), 0)
            with open(trace) as f:
                self.assertIn(" frt-ovi", f.read())


def icr_program(nmie=False):
    """Reads ICR into r2 (#2), runs NOPs, reads it into r3 (#5 + 2 x nmie) and
    sleeps; with nmie, first writes ICR = NMIE (#2, #3) and then reads it. Instruction
    #k is at 0x112 + 2k."""
    lines = ["        mov     #0, r12", "        mov.l   Licr, r1"]
    if nmie:
        lines += ["        mov.w   Lnmie, r0", "        mov.w   r0, @r1"]
    lines += ["        mov.w   @r1, r2", "        nop", "        nop",
              "        mov.w   @r1, r3", "        sleep", "        .align  2",
              "Licr:   .long   0xfffffee0", "Lnmie:  .word   0x0100"]
    return assemble("\n".join(lines) + "\n")


class NmiPin(unittest.TestCase):
    """ICR.NMIL reads the NMI pin; ICR.NMIE picks the edge that requests NMI (HM 5.3.1)."""

    def test_falling_edge_requests_nmi_and_nmil_follows(self):
        cpu = irq_run(icr_program(), nmi_pin={3: 0}, vecmd=False)
        self.assertEqual(cpu.r[12], 16)
        self.assertIn("X 11 00000118 000000f0 nmi", cpu.trace)
        self.assertEqual((cpu.r[2], cpu.r[3]), (0xFFFF8000, 0))

    def test_default_pin_is_high_and_unchanged(self):
        cpu = irq_run(icr_program(), vecmd=False)
        self.assertEqual((cpu.r[12], cpu.r[2], cpu.r[3]), (0, 0xFFFF8000, 0xFFFF8000))

    def test_low_at_reset_is_no_edge_and_rising_is_ignored_with_nmie_0(self):
        cpu = irq_run(icr_program(), nmi_pin={0: 0, 3: 1}, vecmd=False)
        self.assertEqual((cpu.r[12], cpu.r[2], cpu.r[3]), (0, 0, 0xFFFF8000))
        self.assertFalse([l for l in cpu.trace if l.startswith("X")])

    def test_rising_edge_with_nmie_1(self):
        # the write sets NMIE and cannot set NMIL: the pin is low, so ICR reads 0x0100;
        # the pin rises before #5 (NMI), then falls before #6 (ignored now)
        cpu = irq_run(icr_program(nmie=True), nmi_pin={0: 0, 5: 1, 6: 0}, vecmd=False)
        self.assertEqual((cpu.r[12], cpu.r[2], cpu.r[3]), (16, 0x100, 0x100))
        self.assertEqual([l for l in cpu.trace if l.startswith("X")],
                         ["X 11 0000011c 000000f0 nmi"])

    def test_reset_loads_nmil_from_the_pin(self):
        cpu = sh2_ref.SH2(sh2_ref.Memory([(0, 0x100)]))
        cpu.nmi_pin_schedule = {0: 0}
        cpu.reset()
        self.assertEqual(cpu.intc["icr"], 0)
        cpu.nmi_pin_schedule = {}
        cpu.reset()
        self.assertEqual(cpu.intc["icr"], sh2_ref.ICR_NMIL)

    def test_pin_low_at_reset_is_a_manual_reset(self):
        # HM 4.2: PC and SP from vectors 2 and 3; SR.I = 15 and VBR = 0 as at power-on
        mem = sh2_ref.Memory([(0, 0x100)])
        mem.load(0, struct.pack(">4L", 0x10, 0x80, 0x20, 0x40))
        cpu = sh2_ref.SH2(mem)
        cpu.vbr, cpu.sr = 0x44, 0
        cpu.nmi_pin_schedule = {0: 0}
        cpu.reset()
        self.assertEqual((cpu.pc, cpu.r[15], cpu.sr, cpu.vbr, cpu.reset_kind),
                         (0x20, 0x40, 0xF0, 0, "manual"))
        cpu.nmi_pin_schedule = {3: 0}                 # low only later: power-on
        cpu.reset()
        self.assertEqual((cpu.pc, cpu.r[15], cpu.reset_kind), (0x10, 0x80, "power-on"))

    def test_manual_reset_runs_from_vectors_2_and_3(self):
        cpu = irq_run(icr_program(), nmi_pin={0: 0}, vecmd=False)
        self.assertEqual((cpu.reset_kind, cpu.r[15], cpu.r[2]), ("manual", STACK - 0x100, 0))

    def test_pin_alone_does_not_make_replay_check_requests(self):
        # an IRL the bench does not schedule still replays when only the pin is given
        cpu = irq_run(assemble(IRQ_BODY), points={4: [(40, "irl", 5)]}, nmi_pin={9: 1})
        self.assertIn("X 40 0000011a 00000000 irl5", cpu.trace)

    def test_replayed_nmi_with_the_pin_matches_free_run(self):
        free = irq_run(icr_program(), nmi_pin={3: 0}, vecmd=False)
        cpu = irq_run(icr_program(), nmi_pin={3: 0}, vecmd=False,
                      points={3: [(11, "nmi", 15)]})
        self.assertEqual(cpu.trace, free.trace)
        self.assertEqual(cpu.r[3], 0)

    def test_replayed_late_nmi_from_the_pin_is_latency_not_missed(self):
        # the Saturn nmi program's case: the runner passes only --nmi-pin, and the RTL
        # takes the NMI one boundary after the pin allows it
        cpu = irq_run(icr_program(), nmi_pin={3: 0}, vecmd=False,
                      points={4: [(11, "nmi", 15)]})
        self.assertEqual((cpu.irq_latency, cpu.irq_missed), ([1], []))
        self.assertIn("X 11 0000011a 000000f0 nmi", cpu.trace)

    def test_replayed_nmi_must_match_the_pin(self):
        # the pin schedule makes NMI a checked source: an NMI the pin never asked for
        with self.assertRaises(sh2_ref.ModelError):
            irq_run(icr_program(), nmi_pin={0: 1, 9: 1}, vecmd=False,
                    points={4: [(11, "nmi", 15)]})

    def test_cli_option(self):
        args = ["--nmi-pin", "3:0"]
        self.assertEqual(sh2_ref._nmi_pin("3:0"), (3, 0))
        with self.assertRaises(Exception):
            sh2_ref._nmi_pin("3:2")
        with tempfile.TemporaryDirectory() as tmp:
            img, out = os.path.join(tmp, "t.bin"), os.path.join(tmp, "t.trace")
            with open(img, "wb") as f:
                f.write(icr_program())
            with contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(sh2_ref.main(["run", "--image", img, "--trace", out] + args), 0)
            with open(out) as f:
                self.assertIn("X 11 00000118 000000f0 nmi", f.read())


# For the SLEEP tests: I = 0 after the LDC (#2), SLEEP is #3 at 0x118, then #4 copies
# r12 to r5 and #5 sleeps again. The IRL handler is three instructions.
SLEEP_BODY = """
        mov     #0, r12
        mov     #0, r0
        ldc     r0, sr
        sleep
        mov     r12, r5
        sleep
"""


class SleepWake(unittest.TestCase):
    """SLEEP waits for an acceptable interrupt (PM 6.59, HM 14.3.2)."""

    @classmethod
    def setUpClass(cls):
        cls.image = assemble(SLEEP_BODY)

    def test_irl_pending_at_sleep_wakes_it_at_once(self):
        # requested from reset; the LDC holds it off before #3, so SLEEP runs first
        cpu = irq_run(self.image, irl={0: (5, 40), 7: (0, 0)})
        self.assertEqual([l for l in cpu.trace if l[0] == "X"], ["X 40 0000011a 00000000 irl5"])
        k = [l[0] for l in cpu.trace].index("X")
        self.assertEqual(cpu.trace[k - 1], "I 00000118 001b")         # right after SLEEP
        self.assertEqual((cpu.r[12], cpu.r[5], cpu.pc), (1, 1, 0x11e))

    def test_scheduled_irl_arrives_during_sleep(self):
        # the count stops at 4 while asleep; the change at 5 arrives then
        cpu = irq_run(self.image, irl={5: (5, 40), 7: (0, 0)})
        self.assertEqual([l for l in cpu.trace if l[0] == "X"], ["X 40 0000011a 00000000 irl5"])
        self.assertEqual((cpu.r[12], cpu.r[5]), (1, 1))

    def test_nmi_wakes_and_returns_after_sleep(self):
        cpu = irq_run(self.image, nmi={20})
        self.assertEqual([l for l in cpu.trace if l[0] == "X"], ["X 11 0000011a 00000000 nmi"])
        self.assertEqual(cpu.r[5], 16)

    def test_masked_request_does_not_wake(self):
        # no LDC: I stays 15, so an IRL 5 cannot wake the CPU and the run ends
        cpu = irq_run(assemble("        mov #0, r12\n        sleep\n        mov #7, r12\n"),
                      irl={3: (5, 40)})
        self.assertFalse([l for l in cpu.trace if l[0] == "X"])
        self.assertEqual((cpu.r[12], cpu.steps), (0, 2))

    def test_unscheduled_sleep_still_ends_the_run(self):
        cpu = irq_run(self.image)
        self.assertEqual((cpu.steps, cpu.pc), (4, 0x11a))

    def test_replay_wakes_where_the_rtl_did(self):
        free = irq_run(self.image, irl={5: (5, 40), 7: (0, 0)})
        points = {4: [(40, "irl", 5)]}
        bare = irq_run(self.image, points=points)
        self.assertEqual(bare.trace, free.trace)
        pins = irq_run(self.image, irl={5: (5, 40), 7: (0, 0)}, points=points)
        self.assertEqual(pins.trace, free.trace)
        # the RTL ended at the SLEEP (no X at 4): so does the model, schedule or not
        ended = irq_run(self.image, irl={5: (5, 40), 7: (0, 0)}, points={})
        self.assertEqual(ended.steps, 4)


class BusAndTrace(unittest.TestCase):
    def test_store_lanes_and_cache_through(self):
        body = """
        mov.l   La, r1
        mov     #0x5a, r0
        mov.b   r0, @r1         ! byte at ...1: lane 2
        mov.l   Lb, r2
        mov.w   r0, @r2         ! word at ...2 through the cache-through area: lanes 1-0
        mov.l   r0, @-r15
        sleep
""" + literal("La", 0x2001) + literal("Lb", 0x20002002)
        c = run(assemble(body))
        stores = [line.split()[1:4] for line in c.trace if line.startswith("S")]
        self.assertEqual(stores, [["00002000", "4", "005a0000"],
                                  ["00002000", "3", "0000005a"],
                                  [f"{STACK - 4:08x}", "f", "0000005a"]])

    def test_compare(self):
        cpu = run(assemble("        mov #1, r1\n        mov.l r1, @-r15\n        sleep\n"))
        with tempfile.TemporaryDirectory() as tmp:
            ref = os.path.join(tmp, "ref.trace")
            with open(ref, "w") as f:
                f.write("\n".join(cpu.trace) + "\n")

            def failures(lines):
                rtl = os.path.join(tmp, "rtl.trace")
                with open(rtl, "w") as f:
                    f.write("\n".join(lines) + "\n")
                return sh2_ref.compare_traces(ref, rtl)

            self.assertEqual(failures(cpu.trace), [])
            # the RTL may run past SLEEP in I and R, without the optional pc fields
            extra = [" ".join(l.split()[:4]) if l[0] == "S" else
                     " ".join(l.split()[:3]) if l[0] == "R" else l for l in cpu.trace]
            self.assertEqual(failures(extra + ["I 00000200 0009", "R 1 00000000"]), [])
            bad_r = [l.replace("R 1 00000001", "R 1 00000002") for l in cpu.trace]
            self.assertTrue(failures(bad_r)[0].startswith("R stream"))
            no_s = [l for l in cpu.trace if not l.startswith("S")]
            self.assertTrue(failures(no_s)[0].startswith("S stream"))

    def test_command_line(self):
        image = assemble("        mov #1, r1\n        sleep\n")
        with tempfile.TemporaryDirectory() as tmp:
            img = os.path.join(tmp, "t.bin")
            with open(img, "wb") as f:
                f.write(image)
            trace = os.path.join(tmp, "t.trace")
            self.assertEqual(sh2_ref.main(["run", "--image", img, "--trace", trace]), 0)
            self.assertEqual(sh2_ref.main(["run", "--image", img, "--trace", trace, "--sh1"]), 0)
            self.assertEqual(sh2_ref.main(["compare", "--ref", trace, "--rtl", trace]), 0)



class CacheModel(unittest.TestCase):
    """sh2_ref.Cache against HM tables 8.3 and 8.4, worked by hand."""

    @staticmethod
    def line(k):
        return 0x00030200 + k * 0x400                # entry H'20

    def setUp(self):
        self.mem = sh2_ref.Memory([(0, 0x100000)])
        for k in range(8):
            for w in range(4):
                self.mem.write(self.line(k) + 4 * w, 4, 0xC0DE0000 + k * 0x100 + w)
        self.c = sh2_ref.Cache()
        self.c.write_ccr(sh2_ref.CCR_CP)
        self.c.write_ccr(sh2_ref.CCR_CE)

    def ways(self):
        return [self.c.tag[w][0x20] if self.c.valid[w][0x20] else None for w in range(4)]

    def test_fill_order_and_lru(self):
        for k in range(4):
            self.assertEqual(self.c.read(self.mem, self.line(k), 4, False), 0xC0DE0000 + k * 0x100)
        tags = [self.line(k) >> 10 for k in range(8)]
        self.assertEqual(self.ways(), [tags[3], tags[2], tags[1], tags[0]])
        self.assertEqual(self.c.lru[0x20], 0)
        self.c.read(self.mem, self.line(2) + 12, 4, False)           # hit way 1
        self.assertEqual(self.c.lru[0x20], 0x20)
        self.c.read(self.mem, self.line(4), 4, False)                # way 3
        self.c.read(self.mem, self.line(5), 4, False)                # way 2
        self.assertEqual(self.ways(), [tags[3], tags[2], tags[5], tags[4]])
        self.assertEqual(self.c.lru[0x20], 0x3E)

    def test_purged_way_is_not_preferred(self):
        for k in range(4):
            self.c.read(self.mem, self.line(k), 4, False)
        self.c.read(self.mem, self.line(2), 4, False)                # LRU H'20
        self.c.area_write(0x40000000 | self.line(1), 4, 0)          # purge way 2
        self.assertIsNone(self.ways()[2])
        self.c.read(self.mem, self.line(5), 4, False)
        self.assertEqual(self.ways()[3], self.line(5) >> 10)          # way 3, by the LRU
        self.assertIsNone(self.ways()[2])

    def test_two_way_mode_and_stale_line(self):
        self.c.write_ccr(sh2_ref.CCR_CP)
        self.c.write_ccr(sh2_ref.CCR_TW | sh2_ref.CCR_CE)
        for k in range(3):
            self.c.read(self.mem, self.line(k), 4, False)
        self.assertEqual(self.ways(), [None, None, self.line(1) >> 10, self.line(2) >> 10])
        self.assertEqual(self.c.lru[0x20], 0x1F)
        self.mem.write(self.line(2), 4, 0x22222222)                  # behind the cache
        self.assertEqual(self.c.read(self.mem, self.line(2), 4, False), 0xC0DE0200)

    def test_od_and_id(self):
        self.c.write_ccr(sh2_ref.CCR_OD | sh2_ref.CCR_CE)
        self.c.read(self.mem, self.line(0), 4, False)
        self.c.read(self.mem, self.line(1), 2, True)                 # a fetch fills
        self.assertEqual(self.ways(), [None, None, None, self.line(1) >> 10])
        self.c.write_ccr(sh2_ref.CCR_ID | sh2_ref.CCR_CE)
        self.c.read(self.mem, self.line(2), 2, True)
        self.assertEqual(self.ways(), [None, None, None, self.line(1) >> 10])

    def test_address_array(self):
        self.c.read(self.mem, self.line(0), 4, False)
        self.c.write_ccr(0xC0 | sh2_ref.CCR_CE)                     # W = way 3
        self.assertEqual(self.c.area_read(0x60000200, 4),
                         (self.line(0) & 0x1FFFFC00) | (0x0B << 4) | 4)
        self.c.area_write(0x60000000 | (self.line(7) & 0x1FFFFC00) | 0x200, 4, 0)
        self.assertIsNone(self.ways()[3])                            # V (A2) = 0



class DmacModel(unittest.TestCase):
    """SH2's DMAC: whole transfers at a register write, as dmac.S checks on the RTL."""
    SRC, DST = 0x00020000, 0x00030000
    AUTO_LONG = 0x5A01                      # DM, SM incrementing, longword, AR, DE

    def setUp(self):
        self.cpu = sh2_ref.SH2(sh2_ref.Memory([(0, 0x100000)]))
        for i in range(8):
            self.cpu.mem.write(self.SRC + 4 * i, 4, 0x10203040 + i * 0x01010101)

    def channel(self, c, sar, dar, tcr, chcr):
        for k, v in enumerate((sar, dar, tcr, chcr)):
            self.cpu.wr(0xFFFFFF80 + 16 * c + 4 * k, 4, v)

    def writes(self):
        return [line for line in self.cpu.trace if line.startswith("D")]

    def test_whole_transfer_at_dme(self):
        self.channel(0, self.SRC, self.DST, 3, self.AUTO_LONG)
        self.assertEqual(self.writes(), [])                         # DME = 0
        self.cpu.wr(sh2_ref.DMAOR, 4, 1)
        self.assertEqual(self.writes(), ["D 0 00030000 4 10203040", "D 0 00030004 4 11213141",
                                         "D 0 00030008 4 12223242"])
        self.assertEqual(self.cpu.rd(0xFFFFFF88, 4), 0)              # TCR
        self.assertEqual(self.cpu.rd(0xFFFFFF8C, 4), self.AUTO_LONG | 2)   # TE

    def test_te_clears_only_after_a_read_of_1(self):
        self.cpu.wr(sh2_ref.DMAOR, 4, 1)
        self.channel(0, self.SRC, self.DST, 1, self.AUTO_LONG)
        self.cpu.wr(0xFFFFFF8C, 4, 0)
        self.assertEqual(self.cpu.rd(0xFFFFFF8C, 4), 2)
        self.cpu.wr(0xFFFFFF8C, 4, 0)
        self.assertEqual(self.cpu.rd(0xFFFFFF8C, 4), 0)

    def test_round_robin_starts_with_channel_1(self):              # VERIFY N
        self.channel(0, self.SRC, self.DST, 2, 0x1A01)              # DM fixed
        self.channel(1, self.SRC + 16, self.DST, 2, 0x1A01)
        self.cpu.wr(sh2_ref.DMAOR, 4, 9)                            # PR, DME
        self.assertEqual([w.split()[1] for w in self.writes()], ["1", "0", "1", "0"])
        self.assertEqual(self.cpu.mem.read(self.DST, 4), 0x11213141)

    def test_16_byte_unit_with_tcr_6(self):                         # VERIFY O, HM 9.3.8
        self.cpu.wr(sh2_ref.DMAOR, 4, 1)
        self.channel(0, self.SRC, self.DST, 6, 0x5E01)
        self.assertEqual(len(self.writes()), 6)
        self.assertEqual(self.cpu.rd(0xFFFFFF80, 4), self.SRC + 32)
        self.assertEqual(self.cpu.rd(0xFFFFFF84, 4), self.DST + 32)

    def test_misaligned_source_owes_vector_10(self):
        self.cpu.wr(sh2_ref.DMAOR, 4, 1)
        self.channel(0, self.SRC + 2, self.DST, 2, self.AUTO_LONG)
        self.assertEqual(self.writes(), ["D 0 00030000 4 00000000"])  # read gave 0
        self.assertEqual(self.cpu.dma_ae_owed, 1)
        self.assertEqual(self.cpu.rd(sh2_ref.DMAOR, 4), 5)           # AE stopped it
        self.assertEqual(self.cpu.rd(0xFFFFFF88, 4), 1)

    def test_dreq_edge_moves_one_unit(self):
        self.cpu.wr(sh2_ref.DMAOR, 4, 1)
        self.channel(1, self.SRC, self.DST, 2, 0x5841)              # DS: falling edge
        self.assertEqual(self.writes(), [])
        self.cpu._dreq_pin(1, 0)
        self.assertEqual(len(self.writes()), 1)
        self.cpu._dreq_pin(1, 1)
        self.assertEqual(len(self.writes()), 1)
        self.assertEqual(self.cpu.rd(0xFFFFFF98, 4), 1)

    def test_nmi_sets_nmif(self):
        self.cpu._nmi_request()
        self.assertEqual(self.cpu.rd(sh2_ref.DMAOR, 4), 2)
        self.channel(0, self.SRC, self.DST, 1, self.AUTO_LONG)
        self.cpu.wr(sh2_ref.DMAOR, 4, 3)
        self.assertEqual(self.writes(), [])


if __name__ == "__main__":
    unittest.main()
