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
of `0x1FBC_00B8`, NVRAM byte 46 (`bootmode`, see [NVRAM](#nvram)):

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
| `0x1F80_0001` | R/W, lane 1 | SYSTEM ID PROM / FPU present | Bit 1 gates the reset above (MAME: 2 = no FPU). Bit 0 is the SYSTEM ID PROM, one bit per read; a write restarts it ([ID PROMs](#id-proms)). |
| `0x1F84_0003`, `0x1F84_000B` | R/W, lane 3 | VME interrupt status and mask | |
| `0x1F88_0002` | R/W, 16-bit | CPU config | Bits 0-5 LEDs, 6-7 serial enables, 8 mailbox interrupt enable, 9 SIN (VME SYSRESET), 10 parity check, 11 VME slave enable, 12 VME arbiter, 13 write bad parity, 14 watchdog. The PROM writes `0x1CFF` or `0x0CFF` after reset. |
| `0x1F90_0002`, `0x1F92_0000-3F` | R/W, 16-bit | SCSI DMA address registers | MAME: each byte the WD33C93 asks for goes to `dma_hi[page] << 12 \| dma_lo[11:0]`; `dma_lo` bit 15 set is SCSI to memory. `dma_lo` counts up within its 4 KB page and the page index steps on a wrap; writing `dma_lo` restarts at page 0. |
| `0x1F94_0000` | W | SCSI DMA flush | |
| `0x1F98_0003` | R, lane 3 | Local I/O interrupt status, active low | 0 DUART 0, 1 DUART 1, 2 DUART 2, 4 SCSI, 6 VME mailbox, 7 ACFAIL. Any low bit raises CPU interrupt 1. |
| `0x1F9A_0002` | R, 16-bit | Switches | MAME: `0x84` skips the diagnostics. |
| `0x1FA0_0000` | R | Acknowledge timer 1 (CPU interrupt 4) | |
| `0x1FA2_0000` | R | Acknowledge timer 0 (CPU interrupt 2) | |
| `0x1FA4_0000` | R, 32-bit | Error address; acknowledge CPU interrupt 5 | The parity test checks it. See [interrupt 5](#interrupt-5). |
| `0x1FA8_0000`, `0x1FA8_0004` | R | SCSI reset release, assert | A read of `0x1FA8_0004` resets the WD33C93 (master reset), which then raises a reset interrupt. |
| `0x1FAA_0000-3` | R/W | Clear parity error (per byte) | |
| `0x1FAA_0005` | R, lane 1 | Parity error register, bits 7-4 active low while an error is latched; 0 when clear | Bits 0-3: LAN, DMA, CPU, VME. See [rev -010](#other-revisions). |
| `0x1FAE_0000-1F` | R | ID PROM | 32 bytes, one per byte address ([ID PROMs](#id-proms)). Not dumped (MAME `NO_DUMP`); the model returns zeros unless given `--idprom`. |
| `0x1FB0_0001`, `0x1FB0_0101` | R/W, lane 1 | WD33C93 address (write) or auxiliary status (read), and register data | The PROM keeps both addresses in a table at `0xBFC2_7160`, with the DMA registers `0xBF92_0002` and `0xBF90_0002`. Its interrupt is local I/O bit 4. See [SCSI](#scsi). |
| `0x1FB4_0000-C` | R/W, lane 0 | 8254 timer | Counter 2 divides 3.6864 MHz and clocks counters 0 and 1; counter 0 drives CPU interrupt 2, counter 1 interrupt 4. |
| `0x1FB8_0000-FF` | R/W, lane 0 | DUARTs 0-2, interleaved | Register r of DUART d at `0x1FB8_0000 + ((r << 2) \| d) << 2`. DUART 0 is keyboard and mouse, 1 is serial ports 0-1 (port 0 is the console), 2 is ports 2-3. |
| `0x1FBC_0000-1FFF` | R/W, lane 0 | NVRAM, 2 KB, one byte per word | Byte `0x7FF` is shared with the DS1215 clock. Layout in [NVRAM](#nvram). |
| `0x1FC0_0000-3_FFFF` | R | CPU PROM | |

VME windows (MAME): `0x1000_0000-1BFF_FFFF` and `0x2000_0000-2FFF_FFFF` A32 (AM 09),
`0x1C00_0000` A24 (AM 3D), `0x1D00_0000` A16 (AM 2D), `0x1D10_0000` A16 (AM 29),
`0x1DF0_0000` interrupt acknowledge, `0x1E00_0000` A24 (AM 39). A VME access with no card
answering takes a bus error; an unmapped local address does not.

## Interrupt 5

CPU interrupt 5 (Cause bit 15) reports a write that took a bus error: the CPU has gone on by
then, so it cannot be an exception. Found by reading the 3.0 PROM and MAME:

- The exception report (`0xBFC1_10DC`) tests bit 15 of the saved Cause. If it is set, it prints
  `Write Bus Error Address: 0x%x` with the word at `0x1FA4_0000`. The memory error address of
  a parity error is printed on a line of its own, `Error Addr register`.
- `0xBFC0_E428`, which the memory sizing and cache tests call first, reads `0x1FA4_0000` to
  drop an old error and then sets Status to `0x8001`: interrupt 5 only, enabled.
- MAME's `ip4.cpp` connects VME BERR to CPU interrupt 5.

So in the model and the RTL a VME read that nothing answers is a data bus error exception, and
a write raises interrupt 5 with its word address. Both raised the exception before. The
three PROMs make no such write on the way to the prompt, so their runs do not test it. MAME
raises interrupt 5 for reads too; the PROM's wording says that is not how the board works.

## What the Model Had to Get Right

- **The soft reset.** Without it the PROM spins at `0xBFC0_02B4` forever.
- **DS1215 SmartWatch.** The Timer/Clock test reads the date through NVRAM byte `0x7FF`:
  a read resets the clock's pattern match, 64 writes of `C5 3A A3 5C C5 3A A3 5C` (bit 0,
  LSB first) open it, and 64 reads return hundredths, seconds, minutes, hours, day, date,
  month and year in BCD. With no clock the month is garbage, and the PROM walks off the
  end of its days-per-month table into a bus error at `0x1FC4_0000`.
- **The clock keeps the time written to it.** The PROM accepts a time only if every
  field is in range, the two-digit year included: 72-99, that is 1972-1999 (`0xBFC0_DD18`).
  The model's clock starts at host time, so the PROM sees year 26, resets the clock to
  1 January and prints `setting secs=0 min=0 hour=0 day=1 month=1 year=0`. A real DS1215
  then keeps that time and counts on from it. The model at first went back to host time
  at every read, so every read failed the check again. In 3.1's Run Diagnostics this
  became endless recursion: the console output path reads the clock, and the reset prints.
  The stack grew down over the I/O block table at `0xA000_AB48`, and `printf`'s file poll
  then called through a null file-system pointer. The model now keeps an offset from host
  time, set by every complete 64-bit write. `--rtc YYYY-MM-DD[THH:MM[:SS]]` starts the
  clock at a given time; with a 20th-century date the PROM never resets it.
- **VME slave access.** The VME test sets config bit 11 and reads and writes its own RAM
  through the A24 and A32 windows (`0x1E10_0000`, `0x2010_0000`), and writes the mailbox
  (`0x1D10_1000`). Without slave access these take bus errors and the test fails.
- **Bus errors only on VME.** The SYSTEM ID test writes `0x1F80_0001`, which MAME maps
  read-only; a bus error there stops the test.
- **Parity** (MAME's model): with config bit 13 set, RAM writes store bad parity; with
  bit 10 set, reading such a byte sets the parity error register, latches the word address
  and takes a bus error. MAME notes that its own parity test fails; this one passes.
- **Cache isolation covers kseg1.** With `SR.IsC` set, every load and store goes to the
  data cache, uncached addresses included (MAME's R2000/R3000 core does the same). The
  PROM flushes a disk buffer that it reached through kseg1 by isolating the cache and
  storing a byte to each word; when those stores reached memory they cleared the top
  byte of a pointer beside the buffer, and the first disk boot took a UTLB miss at
  `0xBFC1_C84C`. The 4D/340's PROM needs the opposite, so `ISOLATE_UNCACHED` in the shared
  core (`ip7sim.py`) is on for this model only.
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
- **Unimplemented:** a tiny result, or a denormal operand (`c.lt.d` of a denormal, entry
  169). NaN operands are [below](#where-core-and-model-differed).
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

### Where Core and Model Differed

Until 2026-12-25 `mips32_1` with `FPA_R2010 = 1` and `ip4sim.py` disagreed on the operands
below, which the PROM's test does not settle. Both now do what the last column says, chosen
from the documents listed under the table. `make verilator_r2010_check` compares them on
every operation it generates.

| Case | Core did | Model did | Documents | Both now |
|---|---|---|---|---|
| Invalid operation on infinities (inf - inf, 0 * inf, inf / inf), V trap off | E, no result | V, wrote a NaN | [A] table 6.9 gives E, and page 6-39 says the FPA "always signals an Unimplemented exception because it does not create the NaN" | E, no result |
| 0 / 0, V trap on | V | E | [A] table 6.9: V when the trap is enabled | V |
| Signalling NaN operand, V trap on | V | E | [A] table 6.9 gives V, but page 6-40 lists any NaN operand under E. **Not settled** | V |
| Quiet NaN operand in arithmetic, ABS, NEG or a compare | Passed it on, or compared as unordered | E | [A] page 6-40 lists "Not-a-Number (NaN) Operand" under E, and [B] counts "source quiet NaN" among the causes of floating-point interrupts. Against: the note in [A] table 6.9, "quiet NaN source produces quiet NaN result". **Not settled** | E |
| Quiet NaN in CVT.W or a signalling compare, V trap on | V | E | [A] page 6-39 lists both as invalid operations. **Not settled**, as above | V |
| MOV: Cause | Kept | Cleared | [C] page 6-14: the exception field is loaded by each floating-point operation "excluding loads, stores, and unformatted moves"; MOV.S and MOV.D are formatted. **Not settled** | Cleared |
| MOV of a NaN or denormal | Copied | E | [A] page 6-39: MOV "is not considered to be an arithmetic operation". Nothing found on denormals. **Not settled** | Copied |

- [A] IDT 79R3081 Hardware User's Manual, Rev 1.2, 1992: an R3010-class FPA, not an R2010.
- [B] MIPS RISC/os Programmer's Reference Manual, Volume II, `fpi(3)`, February 1989. It
  cites the R2010 architecture document, but covers the R2360 board too and does not say
  which unit raises which interrupt.
- [C] MIPS Assembly Language Programmer's Guide, May 1989: the architecture, not one chip.
  Page 6-17 also allows E for NaN operands, as an option.

All three are on bitsavers. None is the "R2010 Floating Point Coprocessor Architecture"
that [B] cites; that document, or a test on a real R2010, would settle the rows marked so.

## SCSI

`tools/scsi.py` models the WD33C93 a whole SCSI exchange at a time: a Select-and-Transfer
command (`0x08`/`0x09`) runs the target's command at once, moves the data through the
board's DMA a byte at a time as MAME's `scsi_drq` does, and leaves the status, phase
(`0x60`, command complete), transfer count and interrupt the way the chip does. Register
access follows MAME's `wd33c9x.cpp`: indirect addressing with auto-increment (not on the
Command, Data and Auxiliary Status registers), `OWN_ID` reading back the value written
(the CDB size), and one queued status per interrupt, cleared by reading `SCSI_STATUS`.
Targets are disk images in 512-byte blocks: INQUIRY, TEST UNIT READY, REQUEST SENSE,
READ CAPACITY, MODE SENSE, READ and WRITE (6 and 10), SEND DIAGNOSTIC and the other
no-data commands. A target that is absent times out (`0x42`).

What the PROM does with it, in order:

1. **Probe** (`0xBFC1_3CB0`): writes 0-6 to `OWN_ID` and reads each back. A mismatch is
   `sc0: controller not present`.
2. **Reset**: master reset through `0x1FA8_0004`, then a Reset command, and it waits for
   the reset interrupt. It then asserts that no interrupt is left (`scsi.c` line 522). The
   master reset has raised one interrupt already; as in MAME, the Reset command drops it,
   so only the command's own is seen.
3. **Settle**: `sleep(10)` (`0xBFC0_66E4`) so that drives can spin up: 71 million passes of
   the PROM's delay loop (`BGTZ v0,self` with `ADDIU v0,v0,-1` in the slot). The model
   finds that loop in the PROM and runs the passes at once, moving `v0` and the
   instruction count exactly as stepping would (and stopping at the next timer interrupt
   when interrupts are enabled).
4. **Scan**: IDs 7 down to 1, INQUIRY (5 bytes, then 36), five tries each, then a
   Disconnect. A disk gets SEND DIAGNOSTIC (self-test) and REQUEST SENSE.

```text
Starting SCSI tests:
Controller: 0  Disk ID: 1 (IADTM IP4 0001)Controller: 0  No SCSI devices found
```

The second half is the PROM's own: after a disk whose self-test passes it does not clear
its "nothing found" flag (it does for a failed self-test, a tape or an unknown device),
and the disk line has no newline. 4D1-3.1 dropped this test.

**Booting.** `boot -f dksc(0,ID,8)NAME` reads partition 8, the volume header, and looks
`NAME` up in its directory. The header is block 0: magic `0x0BE5_A941`, directory at
`0x48` (15 entries of name, first block, bytes), partition table at `0x138` (16 of
blocks, first block, type), and a checksum word at `0x1F8` that makes the first 127 words
sum to zero (`0xBFC1_FFC8`). The loader (`0xBFC0_3B80`) takes MIPS COFF: `f_magic` `0x160`,
a.out magic `0407`, `0410`, `0413` or `0443`, text at file offset 80 when there are no
section headers, and every segment in kseg0 or kseg1 at or above physical `0x1_8000`. It
reads the disk one block at a time into a 512-byte buffer and copies from there.
`tools/mkvh.py` builds such an image, and `tools/dkboot.S` is a test program for it:

```text
>> boot -f dksc(0,1,8)dkboot
12624+0+0 entry: 0x80100000

dkboot: loaded from SCSI disk by the WD33C93 and IP4 DMA
dkboot: 12 KB pattern read back from 25 blocks: good
exit(0) called
```

## NVRAM

The NVRAM is 2 KB, one byte in lane 0 of each word at `0x1FBC_0000`, so byte n is at
`0x1FBC_0000 + 4n`. The PROM's own offsets (in its variable table and its calls) are these
address offsets; the table below gives byte numbers.

| Byte | Size | What | Default |
| --- | --- | --- | --- |
| 0 | 16 | `netaddr` | `192.0.2.1` |
| 16 | 5 | `dbaud` | `9600` |
| 21 | 5 | `rbaud` | `1200` |
| 26 | 20 | `bootfile` | `dkip(0,0,8)sash` |
| 46 | 1 | `bootmode`; bit 7 is the reset flag (see [Reset](#reset)) | `m` |
| 47 | 1 | `console` | `g` |
| 48 | 1 | Flags: bit 1 set means the contents are valid | |
| 49 | 1 | Unused | |
| 50 | 20 | `root` | `ips0d0s0` |
| 70 | 10 | `keybd` | `df` |
| 80-`0x7FD` | | Unused by the PROM | |
| `0x7FE` | 1 | Checksum of bytes 0-`0x7FD` | |
| `0x7FF` | | The DS1215 clock's port, not NVRAM | |

**The table.** At `0xBFC2_4788`, sixteen bytes a variable: name, default string, address
offset and size, ended by a zero name. Variables with no NVRAM field (`gfx`, `DEBUG`,
`VERBOSE`, `UDPCKSUM`) are not in it.

**Reading and writing** (`0xBFC1_0BA0`, `0xBFC1_0BF0`). A read copies the field's bytes and
adds a NUL, so a value that fills its field has none in NVRAM. A write stores up to the
field's size, fills the rest with zeros and writes the new checksum. In the model, `setenv`
of an NVRAM variable writes its field (checksum good); `unsetenv` drops the variable from the
environment but leaves the field, so it is back after the next reset. Other variables live in
RAM only.

**Checksum** (`0xBFC1_0C9C`): start with `0xA5`; for each byte 0 to `0x7FD`, XOR it in and
rotate the result left one bit (in 8 bits). The NVRAM the model's PROM writes at a boot from
zeroed NVRAM decodes to the defaults above with a good checksum, and
[`tools/mknvram.py`](../tools/mknvram.py) builds the same 2 KB byte for byte.

**At start-up** (`0xBFC0_16E0`): if the flags byte lacks bit 1 the PROM prints
`nv ram not valid` (and `nv ram checksum incorrect` if the checksum is wrong too) and writes
every default to NVRAM; otherwise each variable comes from its field, or from its default
if the field is empty. It then sets the valid bit. If the clock's oscillator is stopped (day
register bit 5) it clears the flags byte, prints `initializing tod clock` and sets the clock.

**`bootmode`**, as the reset path (`0xBFC0_03F0`-`0xBFC0_04C4`) uses it:

| Value | At power-on |
| --- | --- |
| `d` | Runs every power-on test, as with invalid NVRAM, then the monitor. |
| `m` | Runs the console and memory tests only, then the monitor. |
| `c`, `w` | As `m`, then the `auto` command: `Autoboot: Waiting to load` `bootfile`, which can be stopped with CTRL-C. The reset path does not tell `c` from `w`. |
| `e` | Written by the PROM when a power-on test fails (with a checksum check); then as `m`. |

The reboot vector (`0xBFC0_0020`) skips the diagnostics too when NVRAM is valid and
`bootmode` is not `d`. Checked in the model from power-on, with `tools/mknvram.py` images and
a disk at ID 1: `m` reaches `>>` after three tests; `d` runs all twelve, which pass, the
NVRAM test included (it saves bytes 0-`0x7FD` and puts them back); `c` with
`bootfile=dksc(0,1,8)dkboot` boots the disk's program by itself, 17.4 million instructions
after power-on.

**`console`** picks the console devices: the routine at `0xBFC1_5D20`, called from the
I/O set-up at `0xBFC0_AF78`, opens each one with `enable` (`0xBFC1_5F10`). Only the first
letter counts; an empty field reads as the default, `g`. `tty(0)` is serial port 0 at
`dbaud` (default 9600), `tty(1)` is serial port 1 at `rbaud` (default 1200); the serial
driver (`0xBFC1_22E0`) takes those from the environment. The graphics driver sets a
"graphics alive" flag (`0xA000_A1A0`) and `gfx=alive` when it opens `gfx(0)`; with no
working board it prints `gfx: no keyboard` or `gfx: no working graphics hardware` and
leaves the flag clear.

| `console` | Devices enabled, in order |
| --- | --- |
| `g`, `G` (default) | `gfx(0)`; `tty(0)` too if the graphics did not come up. |
| `d` | `tty(0)` only. The graphics board is not opened at all. |
| `a` | `gfx(0)`, `tty(0)` and `tty(1)`. |
| `r` | `gfx(0)`, `tty(1)`, and `tty(0)` if the graphics did not come up. |
| Anything else | `gfx(0)`, and `tty(0)` if the graphics did not come up. |

The tests are a little untidy: for `r` and unknown letters with no graphics, `tty(0)` is
opened twice and the second `enable` prints `tty(0) is already enabled`. At most four
consoles can be enabled (a 40-byte entry each at `0xA000_3690`; a fifth gets
`too many consoles enabled`). If any are already enabled when the routine runs, as after
the monitor's `init`, it reopens those instead and ignores `console`; the monitor's
`enable` and `disable` commands change the list by hand. Rev -010 makes the same tests
(`0xBFC1_491C`).

Checked in the model (no graphics board) from power-on with `bootmode=m`, using
`ip4sim.py`'s report of output on the other serial channels: `g`, `G`, an empty field and
`x` print `gfx: no keyboard` and `can't open gfx(0)` and keep serial port 0; `x` and `r`
add `tty(0) is already enabled`; `a` and `r` also print the banner and `>>` on serial port 1;
`d` opens no graphics, prints neither message, and reaches `>>` in 10.3 million
instructions instead of 13.2.

## ID PROMs

The `Starting ID and SYSID PROM tests:` step (`0xBFC0_6730`, LED code `0x30`) reads two small
PROMs, prints each as text and in hex, and always passes: it checks nothing. Neither PROM
is dumped, so their contents are unknown. MAME maps the first as `NO_DUMP` and returns 0
for the second.

**ID PROM**, `0x1FAE_0000`-`1F`: 32 bytes, read with `lbu` from 32 consecutive byte
addresses into a buffer, then printed.

**SYSTEM ID PROM**, bit 0 of `0x1F80_0001`: a serial PROM of 256 bits.

```
sb   zero, 0x1F80_0001        any write: back to bit 0
256 x lbu  0x1F80_0001        bit 0 of each read = the next bit
        bit n  ->  byte n/8, bit n%8  (least significant bit of byte 0 first)
```

The PROM never clears the buffer it builds this in (32 bytes of stack at `sp+36`): it ORs
each 1 bit into whatever is there. So the printout is the PROM's contents ORed with bytes
left on the stack by earlier tests. In the model, with the SYSTEM ID PROM all zeros, those
bytes show through: `20 20 30 30 30 31 00 28`, printed as text `  0001`, which is part of
the SCSI disk's inquiry string from the test before. Reads before the write also take bits:
the reset path and the FPU check read the same byte for bit 1, which is why the test
restarts the PROM first.

The model (`--sysid FILE`, `--idprom FILE`, 32 bytes each) does what the test expects: a
write restarts the bit counter and each read of byte lane 1 returns the next bit in bit 0,
with the no-FPU flag in bit 1. Checked from a snapshot taken before the SCSI tests, once
with no images and once with test images: the ID PROM prints exactly as given, and every
SYSTEM ID byte printed is the image's byte ORed with the stale byte from the first run
(`S`, `0x53`, over `0x20` prints `s`). That confirms the bit order and the uncleared buffer.
Whether a read or a write at the hardware level clocks the PROM, and what happens after
bit 255, the test cannot show; the model wraps to bit 0.

## Monitor

With zeroed NVRAM the PROM prints `nv ram checksum incorrect` and `nv ram not valid`,
finds no graphics board (`gfx: no keyboard`, `can't open gfx(0)`) and, as `console=g`
does when the graphics do not come up, uses serial port 0 as the console
([`console`](#nvram)). Its defaults, from `printenv`:
`netaddr=192.0.2.1`, `dbaud=9600`, `rbaud=1200`, `bootfile=dkip(0,0,8)sash`, `bootmode=m`,
`console=g`, `root=ips0d0s0`, `keybd=df`, `gfx=dead (No keyboard)`.

`help` lists `auto`, `boot`, `disable`, `dump`, `enable`, `fill`, `g`, `go`, `help`/`?`,
`init`, `load`, `p`, `printenv`, `setenv`, `sload`, `spin`, `test`, `unsetenv` and `warm`.
There is no `hinv` in 4D1-3.0.

## Other Revisions

**Rev -008, 4D1-2.1** (10 November 1987, two months before -009). The model runs it
unchanged from power-on with no NVRAM image and a disk at ID 1. All twelve power-on tests
pass, the SCSI and ID PROM tests print as in -009, and the prompt comes 304.58 million
instructions after power-on (-009: 304.60 million). `help` lists the same commands.
What 3.0 added, from the strings and the variable table:

- `keybd` and its keyboard tables (`df`, `de`, `fr`, `uk`, `us`). 2.1 has no `keybd`
  variable and leaves NVRAM bytes 70-79 unused. The other fields, their defaults and
  their positions are the same.
- A register dump on an unexpected exception (`Registers (in hex):`).
- Errors for a missing or bad `bootfile` (`'bootfile' environment variable not defined`,
  `file not found`, `unable to read file`).
- `gfx: can't reset GM textport`; the BOOTP trace messages print addresses as strings.

The code traced in this document is the same in 2.1 apart from its addresses:
- the reset path's SYSRESET test;
- the `console` rule (`0xBFC1_5B18`, with the graphics-alive flag at `0xA000_A1D8`);
- the ID PROM test (`0xBFC0_6770`), the same 160 instructions apart from string addresses.

`tools/mknvram.py` writes `keybd=df` into bytes 70-79. 2.1 ignores those bytes but
includes them in the checksum, so an image from the tool is still valid there. Checked:
with `bootmode=m` and `console=d`, 2.1 takes the image as valid, runs three tests and
opens no graphics.

**Rev -010, 4D1-3.1** (8 December 1988). The model runs it from power-on with no NVRAM
image and a disk at ID 1. Ten power-on tests run and all pass: the nine 3.0 tests plus a
`SCSI controller` line in the same table. 3.1 still has the ID PROM and sound chip tests in
its strings, but they do not run at power-on. With invalid NVRAM it then prints
`Error-- keyboard not responding` and `Error-- cannot open console "gfx(0)"`.
It does not go straight to `>>`. It shows a menu, 97.0 million instructions after
power-on:

```
System Maintenance Menu

1) Start System
2) Install System Software
3) Run Diagnostics
4) Recover System
5) Enter Command Monitor

Option?
```

The menu is a table of name and handler pairs at `0xBFC2_C590`. In the model, option 5
prints `Command Monitor.  Type "exit" to return to the menu.` and gives the `>>` prompt.
`exit` brings the menu back. From the strings:
- option 1 boots `bootfile`;
- option 2 asks for a tape drive on a machine on the network (`bootp()`) or a local tape
  (`tpsc`, `tpqic`);
- option 3 loads `dbootfile` (default `/stand/ide`), the diagnostics program;
- option 4 boots with `initstate=3`.

**Option 3, Run Diagnostics**, tried in the model:
- With the defaults it prints `couldn't load dkip(0,0,8)sash` and `Unable to continue;
  press <enter> to return to menu`. The `dkip` probe takes a bus error, because there is
  no Interphase controller.
- With `bootfile=dksc(0,1,8)sash`, and a disk whose volume header holds the test program
  `dkboot` under the name `sash`, the PROM loads it. It prints `12624+0+0 entry:
  0x80100000` and enters it with `argc` 2 and the environment as the third argument:

  ```
  argv[0] = dksc(0,1,8)sash
  argv[1] = dksc(0,1,0)/stand/ide
  ```

  Option 3 runs `sash`, not `ide`. It passes `sash` the `bootfile` device with
  partition 0, the root file system, and `dbootfile` added. When the program returns,
  the menu comes back.

**Option 4, Recover System** (`0xBFC1_0920`), tried in the model:
- **Finding a tape** (`0xBFC1_0BA0`). Unless `notape` is set, the PROM first builds
  the hardware inventory and looks in it for a tape drive (class 6, `0xBFC0_FB9C`). It
  names one `tpqic(c,u)` (type 1) or `tpsc(c,u)` (type 3). The model has no tape drive,
  so it falls back to the prompt `Enter the name of the machine with the tape drive: `.
  `?` explains the prompt; an empty answer or Ctrl-D cancels. In the model the prompt
  comes about 64 million instructions after the option is chosen; the scan is slow.
- **The network path.** Given `server`, it asks `Insert the installation tape, then
  press <enter>: ` and then runs `boot -f bootp()server:/dev/tape --m initstate=3`.
  It looks for the tape file `sash.IP4`.
- **What happens in the model.** The Ethernet probes all take bus errors: VME A24
  `0xDE1000` and `0xDC1000` (`0x1EDE_1000`, `0x1EDC_1000`) and A16 `0x3006` and `0x3106`
  (`0x1D00_3006`, `0x1D00_3106`). The PROM has drivers for a `CMC ethernet controller`
  (the ENP-10) and an `SGI ethernet controller`. Which probe belongs to which board is not
  traced. It prints `couldn't load bootp()server:/dev/tape(sash.IP4)` and `Unable to
  continue; press <enter> to return to menu: `.

Options 1 and 2 have not been tried. Option 2's strings show the same tape prompts.

What 3.1 adds over 3.0:
- **Commands:** the monitor gains `hinv`, `cp` and the `dev` device test.
- **NVRAM:** two fields after `keybd`, in the table at `0xBFC2_9D40`. The earlier fields
  keep their places.

  | Byte | Size | What | Default |
  | --- | --- | --- | --- |
  | 80 | 4 | `monitor` | `60` |
  | 84 | 1 | `sync_on_green` | `y` |

- **Variables kept in memory only:** `path` (`dkip(0,0,8)`), `cpufreq` (`12`) and
  `dbootfile`.

`tools/mknvram.py` leaves bytes 80-84 as zeros. The checksum still covers them, so its
images remain valid. Checked: with `bootmode=m` and `console=d`, 3.1 takes the image as
valid, opens no graphics and reaches the menu at 93.8 million instructions. With
`bootmode=m`, 3.1 shows the menu where 3.0 shows `>>`.

**The parity register when clear.** 3.1 has one new check in each byte, halfword and
word parity sub-test: before writing bad parity, it clears all four lanes and requires the
whole byte at `0x1FAA_0005` to read 0. 3.0 masks the same read to bits 3-0.
After a trap, all three revisions expect the byte bits active low. For example, 0x70 after
a bad byte 0: -009 reads this from a table (`70 B0 D0 E0`), and -010 computes it as
`~(80 40 20 10)`. So the model reads bits 7-4 inverted only while an error is latched,
and reads 0 once the register is cleared. Before this change, 3.1 failed `Parity
mechanism`. -009 and -008 still pass it. 3.1 also has its exception handler copy the
register into RAM (`0xA000_AB40`); the sub-tests check the lanes from that copy.

## Still to Do

- What the two ID PROMs hold, and what IRIX reads from them: no dump is known.
- SCSI: a real `sash` and `fx` from an IRIX 3.x disk or CD-ROM (`--cdrom`, ID 4). The
  WD33C93's step-by-step commands (Select without transfer, Transfer Info) are stubs
  (Transfer Info answers Invalid Command), and DMA across a 4 KB page is modelled but
  nothing has used it yet: an IRIX driver may need both.
- Rev -010's menu: options 1 and 2 untried. Option 3 needs a real `sash` and an EFS root
  holding `/stand/ide`. Option 4 needs a tape drive with `sash.IP4`, either a SCSI tape
  (not modelled) or an Ethernet board for `bootp()`.
