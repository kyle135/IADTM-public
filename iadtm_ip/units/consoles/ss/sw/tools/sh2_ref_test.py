#!/usr/bin/env python3
"""Self-test for sh2_ref.py (Saturn Gate 1 reference interpreter).

  * The legal opcode set of SH-2 and SH-1 mode, and each opcode's mnemonic, match GNU
    binutils' disassembler (sh-elf-objdump -m sh2 / -m sh) for all 65536 opcodes.
  * Programs assembled with sh-elf-as give the results the manual defines: division
    sequences against Python, delayed branches, exceptions, the SH1 switch, carries
    and overflows, MAC, stores on the bus, and the trace comparison.

Needs the sh-elf binutils (SH_CROSS, default /NAS/tools/sh-elf/bin/sh-elf-).
Run: python3 sh2_ref_test.py [-v]
"""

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

# Vector table: 0 PC, 1 SP, 4 illegal, 6 slot illegal, 9 address error, 11 NMI,
# 32 TRAPA #32, 40 an IRL interrupt. The exception handlers put their vector in r13 and
# sleep, except TRAPA's, which returns; the interrupt handlers add to r12 and return.
# They sit below 0x100 so that start stays at 0x112.
PRELUDE = """
        .text
        .long   start, {stack}, 0, 0, ill, 0, slot, 0, 0, adr, 0, nmi11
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


def irq_run(image, irl=None, nmi=(), points=None):
    mem = sh2_ref.Memory([(0, 0x10000)])
    mem.load(0, image)
    cpu = sh2_ref.SH2(mem)
    cpu.irl_schedule = dict(irl or {})
    cpu.nmi_schedule = set(nmi)
    if points is not None:
        cpu.replay_interrupts = True
        cpu.interrupt_points = {k: list(v) for k, v in points.items()}
    cpu.reset()
    assert cpu.run(1000) == "sleep"
    return cpu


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
            with open(img, "wb") as f:
                f.write(self.image)
            run = ["run", "--image", img, "--irl", "3:5:40", "--irl", "6:0:0"]
            self.assertEqual(sh2_ref.main(run + ["--trace", rtl]), 0)
            self.assertEqual(sh2_ref.main(run + ["--trace", ref, "--rtl-trace", rtl]), 0)
            self.assertEqual(sh2_ref.main(["compare", "--ref", ref, "--rtl", rtl]), 0)
            # without the IRL interrupt in the reference, the X streams differ
            self.assertEqual(sh2_ref.main(["run", "--image", img, "--trace", ref]), 0)
            self.assertEqual(sh2_ref.main(["compare", "--ref", ref, "--rtl", rtl]), 1)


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


if __name__ == "__main__":
    unittest.main()
