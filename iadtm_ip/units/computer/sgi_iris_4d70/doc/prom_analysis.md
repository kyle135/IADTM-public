# IP4 CPU PROM Analysis

These notes come from the rev -009 PROM (Version 4D1-3.0, see [sources.md](sources.md))
running in [`tools/ip4sim.py`](../tools/ip4sim.py), read against a disassembly and MAME's
[`ip4.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/sgi/ip4.cpp).

```sh
mips-elf-objdump -D -b binary -m mips:3000 -EB --adjust-vma=0xBFC00000 ip4prom.070-009x-009.bin > ip4.s
```

## Reset

`0xBFC0_0000` jumps to `0xBFC0_0208`. The PROM sets Status to BEV only, clears Cause, reads
the error address (`0x1FA4_0000`, which clears it) and the switches (`0x1F9A_0002`). If the
SYSTEM ID byte (`0x1F80_0001`) has bit 1 clear and switch bit 0 is clear, it looks at bit 7
of NVRAM byte `0xB8`:

- clear: it sets the bit, writes CPU config `| 0x235` (bit 9, SIN, asserts VME SYSRESET)
  and spins at `0xBFC0_02B4` until the reset arrives;
- set: it clears the bit and goes on.

So every power-on resets the VME crate once, and the board itself with it. MAME handles
SIN as a soft reset; the model restarts the CPU and keeps RAM and NVRAM.

## Hardware Map

Every local I/O address the power-on tests and the monitor touch. Addresses are physical;
the PROM uses them through kseg1 (`0xBFxx_xxxx`). "Lane" is the byte of the 32-bit word
that carries an 8-bit register. All of them are in MAME's map.

| Address | Access | What | Notes |
| --- | --- | --- | --- |
| `0x0000_0000` | RAM | Main memory, 8 MB | Sizing reads past the end read 0 without a bus error. |
| `0x1F60_0000`, `0x1F60_0010` | W, lane 0 | SAA1099 data and control | The sound test writes tones; nothing reads back. |
| `0x1F80_0001` | R/W, lane 1 | SYSTEM ID PROM / FPU present | Bit 1 gates the reset above (MAME: 2 = no FPU). The ID test writes it and reads bit 0, a serial PROM; the model returns 0. |
| `0x1F84_0003`, `0x1F84_000B` | R/W, lane 3 | VME interrupt status and mask | |
| `0x1F88_0002` | R/W, 16-bit | CPU config | Bits 0-5 LEDs, 6-7 serial enables, 8 mailbox interrupt enable, 9 SIN (VME SYSRESET), 10 parity check, 11 VME slave enable, 12 VME arbiter, 13 write bad parity, 14 watchdog. The PROM writes `0x1CFF` or `0x0CFF` after reset. |
| `0x1F90_0002`, `0x1F92_0000-3F` | R/W, 16-bit | SCSI DMA address registers | |
| `0x1F94_0000` | W | SCSI DMA flush | |
| `0x1F98_0003` | R, lane 3 | Local I/O interrupt status, active low | 0 DUART 0, 1 DUART 1, 2 DUART 2, 4 SCSI, 6 VME mailbox, 7 ACFAIL. Any low bit raises CPU interrupt 1. |
| `0x1F9A_0002` | R, 16-bit | Switches | MAME: `0x84` skips the diagnostics. |
| `0x1FA0_0000` | R | Acknowledge timer 1 (CPU interrupt 4) | |
| `0x1FA2_0000` | R | Acknowledge timer 0 (CPU interrupt 2) | |
| `0x1FA4_0000` | R, 32-bit | Error address; acknowledge CPU interrupt 5 | The parity test checks it. |
| `0x1FA8_0000`, `0x1FA8_0004` | R | SCSI reset assert, release | |
| `0x1FAA_0000-3` | R/W | Clear parity error (per byte) | |
| `0x1FAA_0005` | R, lane 1 | Parity error register, active low in bits 7-4 | Bits 0-3: LAN, DMA, CPU, VME. |
| `0x1FAE_0000-1F` | R | ID PROM | Not dumped (MAME `NO_DUMP`); the model returns zeros. |
| `0x1FB0_0001`, `0x1FB0_0101` | R/W, lane 1 | WD33C93 address and data | Not modelled: "controller not present". |
| `0x1FB4_0000-C` | R/W, lane 0 | 8254 timer | Counter 2 divides 3.6864 MHz and clocks counters 0 and 1; counter 0 drives CPU interrupt 2, counter 1 interrupt 4. |
| `0x1FB8_0000-FF` | R/W, lane 0 | DUARTs 0-2, interleaved | Register r of DUART d at `0x1FB8_0000 + ((r << 2) \| d) << 2`. DUART 0 is keyboard and mouse, 1 is serial ports 0-1 (port 0 is the console), 2 is ports 2-3. |
| `0x1FBC_0000-1FFF` | R/W, lane 0 | NVRAM, 2 KB, one byte per word | Byte `0x7FF` is shared with the DS1215 clock. |
| `0x1FC0_0000-3_FFFF` | R | CPU PROM | |

VME windows (MAME): `0x1000_0000-1BFF_FFFF` and `0x2000_0000-2FFF_FFFF` A32 (AM 09),
`0x1C00_0000` A24 (AM 3D), `0x1D00_0000` A16 (AM 2D), `0x1D10_0000` A16 (AM 29),
`0x1DF0_0000` interrupt acknowledge, `0x1E00_0000` A24 (AM 39). A VME access with no card
answering takes a bus error; an unmapped local address does not.

## What the Model Had to Get Right

- **The soft reset.** Without it the PROM spins at `0xBFC0_02B4` forever.
- **DS1215 SmartWatch.** The Timer/Clock test reads the date through NVRAM byte `0x7FF`:
  a read resets the clock's pattern match, 64 writes of `C5 3A A3 5C C5 3A A3 5C` (bit 0,
  LSB first) open it, and 64 reads return hundredths, seconds, minutes, hours, day, date,
  month and year in BCD. With no clock the month is garbage, and the PROM walks off the
  end of its days-per-month table into a bus error at `0x1FC4_0000`.
- **VME slave access.** The VME test sets config bit 11 and reads and writes its own RAM
  through the A24 and A32 windows (`0x1E10_0000`, `0x2010_0000`), and writes the mailbox
  (`0x1D10_1000`). Without slave access these take bus errors and the test fails.
- **Bus errors only on VME.** The SYSTEM ID test writes `0x1F80_0001`, which MAME maps
  read-only; a bus error there stops the test.
- **Parity** (MAME's model): with config bit 13 set, RAM writes store bad parity; with
  bit 10 set, reading such a byte sets the parity error register, latches the word address
  and takes a bus error. MAME notes that its own parity test fails; this one passes.
- **Exception PC on FPU interrupts.** The R2010 reports exceptions on CPU interrupt 3
  (Cause bit 13), and the interrupt stops the FP instruction that raised it: EPC points
  at that instruction, and the PROM's handler steps over it (EPC + 4).

## FPU Test

The test (`0xBFC0_7DF0` onwards) runs FP operations in every rounding mode and with
different trap enables, and checks FCSR and result registers against a table at
`0xBFC2_5A40`. Its interrupt handler checks FCSR against the next table entry too. The
model passes it. MAME's notes record the 3.1 PROM's FPU test failing there, and the
first version of this model failed this one at entry 172. What the table establishes about the R2010, with the entries that show it:

- **Exceptions are interrupts.** Unimplemented (E), and any cause whose enable is set,
  drive CPU interrupt 3 (Cause bit 13). The interrupt stops the FP instruction that
  raised it: EPC points at it, and the handler steps over it (EPC + 4). A trapped
  operation writes no result. A disabled cause sets its flag and the result is written.
- **Causes.** Each operation clears the cause bits and sets its own.
- **Rounding.** Results are rounded in the FCSR mode; inexact sets I.
- **Overflow is hardware.** Infinity, or the largest finite number when the mode rounds
  away from infinity, with O and I (entries 1, 7, 170, 175).
- **Infinite operands are hardware** (IEEE 754): `-inf * x` gives an infinity and no
  cause bits (entry 173).
- **`cvt.w` out of range:** Unimplemented when the V enable is clear (entry 0, also in
  MAME's notes), Invalid when it is set (entry 85).
- **Unimplemented:** a tiny result, or a NaN or denormal operand (`c.lt.d` of a denormal,
  entry 169).
- **The sign of an exact zero** follows IEEE 754 (`0 * -x` is `-0`, entry 130).
- **The last-result latch.** The R2010 remembers the register pair and format of its most
  recent result. A `cvt.s` or `cvt.d` that reads that pair in the other format (single
  read as double, or double as single) is Unimplemented. This is presumably a
  forwarding path that cannot convert formats.
  - What sets it: arithmetic and conversions, even when they trap and write nothing.
  - What leaves it: moves (`mov`, `abs`, `neg`) and a compare that traps.
  - What clears it: a compare that completes.
  - Trap (172): `cvt.s.d` of a pair that `mul.s` wrote, with only a move and a trapped
    compare in between. Trap (174): `cvt.d.s` run twice in a row on one register.
  - No trap: a trapped `cvt.w.d` in between, which leaves a word latch (27); a completed
    `c.ole.d` in between (106); another conversion in between (207).

The last-result latch is inferred from these entries, not from a data sheet; an R2010
manual or a real IP4 would confirm it.

## Monitor

With zeroed NVRAM the PROM prints `nv ram checksum incorrect` and `nv ram not valid`,
finds no graphics board (`gfx: no keyboard`, `can't open gfx(0)`) and keeps serial port 0
as the console although the default is `console=g`. Its defaults, from `printenv`:
`netaddr=192.0.2.1`, `dbaud=9600`, `rbaud=1200`, `bootfile=dkip(0,0,8)sash`, `bootmode=m`,
`console=g`, `root=ips0d0s0`, `keybd=df`, `gfx=dead (No keyboard)`.

`help` lists `auto`, `boot`, `disable`, `dump`, `enable`, `fill`, `g`, `go`, `help`/`?`,
`init`, `load`, `p`, `printenv`, `setenv`, `sload`, `spin`, `test`, `unsetenv` and `warm`.
There is no `hinv` in 4D1-3.0.

## Still to Do

- The NVRAM layout and its checksum.
- The SYSTEM ID PROM's serial protocol at `0x1F80_0001`.
- The WD33C93, then a disk image.
- Run the rev -010 image.
