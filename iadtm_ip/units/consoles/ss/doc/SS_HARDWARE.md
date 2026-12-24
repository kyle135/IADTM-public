# Sega Saturn — How the RTL Works

This describes the RTL as it stands, block by block. It grows with each gate; what the
machine contains and the plan are in [SS_SCOPE.md](SS_SCOPE.md); the gates in [SS_GATES.md](SS_GATES.md).

**State (Gate 1 in progress):** the structure is in place. `ss_map`, `ss_cbus`, the
MINIT/SINIT pulses and the two SH-2 cores are real logic; every other block has its full
port list and an idle body. The master SH-2 runs from reset; the slave stays in reset
until the SMPC's SSHON, which arrives with the SMPC at Gate 3.

## Top level (`ss`)

```
 hit_sh2 master ─┐                          ┌─ o_cmem_*  BIOS, WRAM-L, WRAM-H, backup RAM
 hit_sh2 slave  ─┼─ ss_cbus ─ ss_map ─┬─────┤
 ss_scu DMA     ─┘   (arbiter) (decode)│     ├─ ss_smpc
                                       │     ├─ MINIT/SINIT → FRT input capture pins
                                       │     └─ ss_scu ─┬─ A-bus ─┬─ ss_cdblock (CS2) ─ o_cdmem_*, o_sec_*
                                       │                │         └─ o_cart_* (CS0, CS1, dummy)
                                       │                └─ B-bus ─┬─ ss_scsp (+ mot_68000) ─ o_smem_*
                                       │                          ├─ ss_vdp1 ─ o_v1mem_*
                                       │                          └─ ss_vdp2 (VRAM, colour RAM inside)
```

Every memory except VDP2's leaves the core on a port, so a board decides where it lives
(the ZedBoard puts them in PS DDR; see the memory plan in SS_SCOPE.md section 4).

### The port handshake

Every bus and memory port in the core uses one cycle form: the requester raises `req`
with its address, write, byte enables and write data, and holds them all until `ready` is
high for one clock; read data is valid in that clock. A device may give `ready` in the
same clock it sees `req`. Byte enables are big-endian, as on the SH-2: bit 3 is D31-D24.

### Clocks

One fabric clock, `i_clk`, and clock enables from the board: `i_ce_sys` (the SH-2s, SCU
and VDP1, 26.8465 or 28.6364 MHz: `o_clk352` from the SMPC says which), `i_ce_dot` (VDP2),
`i_ce_scsp` (22.5792 MHz), `i_ce_68k` (the 68000's bus states: 22.5792 MHz, two to a
11.2896 MHz CPU clock, as `mot_68000` counts them) and `i_ce_smpc`. A clock
generator (`ss_clkgen`) comes with the first board build.

### Resets

`i_rst_n` resets everything. The SMPC holds the slave SH-2 (until SSHON) and the 68000
(until SNDON) in reset, and its SYSRES/CKCHG reset (`w_sys_reset`) resets the master too.

## `ss_map`: address decode

Combinational. The SH-2 external address is A26-A0; `ss_map` compares its 64 KB page
(A26-A16) with the window edges and gives a region code (`ss_defs.svh`) and the offset in
the window, with mirrors folded (only the address bits the device decodes are kept).
Unmapped space is `SS_RGN_NONE`: it answers at once, reads 0 and drops writes.

| Region | Window | Mirror | Offset bits |
| --- | --- | --- | --- |
| BIOS | `0x000_0000`-`0x00F_FFFF` | 512 KB | A18-A0 |
| SMPC | `0x010_0000`-`0x017_FFFF` | 128 B | A6-A0 |
| Backup RAM | `0x018_0000`-`0x01F_FFFF` | 64 KB (32 KB on odd bytes) | A15-A0 |
| WRAM-L | `0x020_0000`-`0x03F_FFFF` | 1 MB | A19-A0 |
| MINIT / SINIT | `0x100_0000`-`0x17F_FFFF` / `0x180_0000`-`0x1FF_FFFF` | — | — |
| A-bus CS0 / CS1 / dummy | `0x200_0000`-`0x3FF_FFFF` / `0x400_0000`-`0x4FF_FFFF` / `0x500_0000`-`0x57F_FFFF` | none / none / — | A24-A0 / A23-A0 / — |
| A-bus CS2 (CD block) | `0x580_0000`-`0x58F_FFFF` | 1 MB | A19-A0 |
| Sound RAM / SCSP | `0x5A0_0000`-`0x5AF_FFFF` / `0x5B0_0000`-`0x5BF_FFFF` | 512 KB / 4 KB | A18-A0 / A11-A0 |
| VDP1 VRAM / FB / registers | `0x5C0_0000` / `0x5C8_0000` / `0x5D0_0000` (512 KB windows) | 512 KB / 256 KB / 32 B | A18-A0 / A17-A0 / A4-A0 |
| VDP2 VRAM / colour RAM / registers | `0x5E0_0000` (1 MB) / `0x5F0_0000` (512 KB) / `0x5F8_0000` (256 KB) | 512 KB / 4 KB / 512 B | A18-A0 / A11-A0 / A8-A0 |
| SCU | `0x5FE_0000`-`0x5FE_FFFF` | 256 B | A7-A0 |
| WRAM-H | `0x600_0000`-`0x7FF_FFFF` | 1 MB | A19-A0 |

The register mirror sizes are the smallest power of two that holds each device's
registers. Check them against the manuals when each device's registers are built.

## `ss_cbus`: C-bus arbiter

Three masters: 0 the SCU's DMA (its levels and its DSP's D0 transfers, which share the
port a cycle at a time), 1 the master SH-2, 2 the slave SH-2. When the bus is idle and
anyone asks, the lowest index wins, and the grant is held until that cycle's
`ready`. A new grant takes one idle clock. This is a placeholder for the real protocol
(the SH-2s' BREQ/BACK and the SCU holding the bus for DMA, Gate 3).

## MINIT and SINIT

A write anywhere in `0x100_0000`-`0x17F_FFFF` pulses the master SH-2's FRT input capture
pin (`i_fti`) for the clock of the write, and `0x180_0000`-`0x1FF_FFFF` the slave's. This
is how the two CPUs signal each other. The cycle finishes at once.

## SMPC data lanes

The SMPC's registers are bytes on odd addresses. A read returns the byte on both odd
lanes (D23-D16 and D7-D0); a write takes D23-D16 when byte enable 2 is set, otherwise
D7-D0.

## The SH-2s

Both are [`hit_sh2`](../../../cpu/hit_sh2/README.md), the Gate 1 core: every SH-2
instruction, delayed branches, exceptions, IRL and NMI interrupts, and of the on-chip
modules only the interrupt controller's ICR. It runs the SH-2's five-stage pipeline
with the manual's cycle counts, with no cache (Gate 2), so every fetch is a C-bus
cycle; the 32-bit fetch saves the second fetch of each pair. Neither CPU
has an interrupt source yet: `i_irl` is 0 until the SCU's interrupt controller
(Gate 4). The core's own checks are in its README; here, `ss_tb` boots the master
from a small BIOS.

## `ss_scsp`: the sound block

Gate 7 ([`SS_GATE7.md`](SS_GATE7.md)). Step 1: the sound CPU. `mot_68000` runs from sound
RAM, held in reset until the SMPC's SNDON and again at SNDOFF.

- **Its bus:** a cycle starts when /AS and a data strobe are low and ends with /DTACK as soon
  as the data is there. A20 = 0 is sound RAM, A20 = 1 the registers (manual 1.1, table 1.1).
  An interrupt acknowledge is answered with /VPA (an autovector, 24 + its level), from
  step 2.
- **Two masters:** sound RAM (one 16-bit port, `o_mem_*`) and the registers (an
  `ss_regfile`, still without behaviour) each go to the B-bus or the 68000: a free port to
  whichever asks, to the one not served last when both do. A B-bus longword is two sound
  RAM cycles, and a 68000 cycle may come between them. A port whose master's request goes
  away (SNDOFF in the middle of a cycle) is freed. From step 2 the registers have a third
  master, the SCSP's DMA, and sound RAM too (`ss_arb`, round-robin over three).

Step 2: `ss_scsp_ctl` gives the registers their timers, interrupts, DMA and MIDI flags.

- **Timers A, B and C** (H'418-H'41C) count once every 2^TxCTL samples (a sample is 512
  clocks of the 22.58 MHz enable). A write of TIMx starts the count there; the request comes
  when it reaches H'FF, and the count goes on from H'00, so every 256 × 2^TxCTL samples.
- **Interrupts.** Sources 0-10 as table 4.3 lists them (INT0-2N, MIDI in, DMA end, CPU,
  timers A-C, MIDI out, sample) set SCIPD and MCIPD; SCIRE and MCIRE reset them, and a 1
  written to bit 5 of SCIPD or MCIPD sets it. The 68000's level is the highest
  SCILV2-0 value among the enabled (SCIEB) pending sources, SCILV bit 7 covering sources
  7-10. The main side's request (MCIPD & MCIEB) goes to the SCU, where it is the sound
  request (bit 6, vector H'46).
- **DMA** (H'412-H'416): EX starts it; DTLG bytes move a word at a time between sound RAM
  at DMEA and the registers at DRGA, DI = 0 to the registers, DI = 1 to sound RAM. GA writes
  zeros without reading. EX reads 1 while it runs; the end sets source 4.
- **MIDI** (H'404): no MIDI port; MOEMP reads 1, the buffers empty, and source 9 (MIDI out
  empty) is always pending.

Our choices, marked VERIFY until a document or a console says otherwise:

| Choice | Why |
| --- | --- |
| A19 and A21-A23 are not decoded: sound RAM repeats at H'080000, the registers every 4 KB from H'100000, and both again every 2 MB | Table 1.1 gives only the two windows |
| No fixed wait states for the 68000; it waits only for the memory | The manual gives no access time for the 68000's side |
| Round-robin between the B-bus and the 68000 | The manual says both reach sound RAM, not in what order |
| The DMA shares the same round-robin, and takes no fixed time per word | The manual gives no DMA timing |
| A TIMx write starts that count, so the first request comes after 255 − TIMx counts, then every 256 | Table 4.30's longest time (TIMx 0) suggests 256 counts; whether a write's first period is 255 or 256 is not stated |
| The prescaler restarts when TIMx is written | Not stated |
| SCILV bit 7 serves sources 7-10 | Table 4.3 gives SCILV only 8 bits |
| A source's set wins over a SCIRE reset on the same clock | Not stated |
| MIDI out empties at once, so source 9 is always pending | There is no MIDI port on the console's board we copy |

## Blocks still idle

In `ss_scsp`, the slots, envelope, LFO and DSP (Gate 7 steps 3-5): those registers keep what
is written and nothing sounds. The other blocks are covered gate by gate in
[`SS_GATES.md`](SS_GATES.md).

## Checks

| Bench | What it checks |
| --- | --- |
| `ss_map_tb` | 235,513 addresses against a reference decode written as plain ranges: every 64 KB page at 16 offsets, both sides of every window edge, mirrors, 200,000 random addresses |
| `ss_cbus_tb` | 9,000 random cycles from three masters against a device with 0-5 clocks of wait: each cycle gets exactly one `ready` with the right address, data and owner; the device side holds still while waiting; priority at an idle bus; read data |
| `ss_tb` | The whole top elaborates with `mot_68000`. A 13-longword BIOS boots the master SH-2, which stores 0x12345678 to WRAM-H and loops (`master_boot`: exactly that one write, its PC in the loop, the slave still in reset); the cartridge, VDP1, sound, CD, sector and audio ports stay idle and the C-bus stays with the master for 20,000 clocks (`top_idle`); the video is one black pixel a dot clock (`top_video`) |
| `make sh2_trace` | `hit_sh2` alone against `sw/tools/sh2_ref.py`: 257 programs, directed and random (see the [`hit_sh2` README](../../../cpu/hit_sh2/README.md)) |
| `make top_lint` | Verilator `-Wall` over the whole design: no errors |
