# CPU PROM Analysis (Gate 1, in progress)

First pass over `ip15prom.070-040x-008.bin` (Version 4.0, see [sources.md](sources.md)),
on 2026-11-24. "Confirmed" means read from the code below; "likely" means inferred from
strings or access patterns and still to be checked.

## Regenerating the disassembly

The listing is derived from SGI's code and is not stored here. With
[Capstone](https://www.capstone-engine.org/) 5 installed (`pip install capstone`):

```
python3 tools/disprom.py ip15prom.070-040x-008.bin out/
python3 tools/cmpdump.py ip15-capture.txt ip15prom.070-040x-008.bin
```

`disprom.py` writes `listing.s` (big-endian MIPS-I, CP0 registers by name, constants
built by `lui`/`ori`/`addiu` resolved, string references shown), `strings.txt`,
`fn_strings.txt` (the strings each function references) and `io_map.txt` (every
absolute load or store outside the PROM). Addresses reached through a computed base,
such as a device base passed in a register, do not appear in `io_map.txt`.

Totals: 30,483 of 32,768 words decode, 707 strings, about 370 called functions, 104
resolved absolute addresses.

## Layout

| Address | Contents |
| --- | --- |
| `0xBFC0_0000`-`0xBFC0_01FF` | Jump table, one `j`/`nop` pair every 8 bytes: the PROM entry points (unused ones go to `0xBFC0_027C`, which prints `ERROR: call to unimplemented prom routine`). The R3000 BEV vectors fall inside it: `0xBFC0_0100` (UTLB miss) jumps to `0xBFC0_0294`, `0xBFC0_0180` (general) to `0xBFC0_02F0`. |
| `0xBFC0_0200` | Reset code |
| ... | Code, then strings and tables from about `0xBFC1_3400` |

Both exception handlers first test Status.IsC (bit 16): with the cache isolated they go
to `0xBFC0_05E0`. Otherwise they read the CPU number from `0x1F00_0000[2:0]` and jump
through a per-CPU table in RAM at `0xB000_0500 + 128 * cpu` (offset `0x1C` for UTLB
miss, `0x20` for general exceptions), or to a PROM default if the entry is 0.

## Reset path to the banner

1. Status = `0x0040_0000` (BEV), Cause = 0.
2. LEDs = `0x00` (`fn_BFC00994`).
3. Board type (`fn_BFC0127C`). On an IP9 only, more set-up using `0x1F00_0000` bit 19,
   `0x1F00_0003` and `0x11FF_FFF0`.
4. `fn_BFC00B7C`: LEDs = `0x01`; `fn_BFC13620` initializes and tests DUART 0 channel A
   in loopback; prints the version string for the board type; LEDs = `0x02`; then the
   IO board set-up through `0x17F4_0000`-`0x17F4_0003` and `0x17FF_FFF0`, and the
   `Memory address pattern test from B0000000 to B0014000` (the PROM's own working RAM).

The banner needs only: PROM fetch, reads of `0x1F00_0000`, writes to `0x1F20_0001`, the
2681 at `0x1FA0_0000`, and the write-buffer flush read. No RAM, no TLB and no cache.
That is the smallest first target for Gate 10.

## Hardware map

| Physical | Access | Device | Status |
| --- | --- | --- | --- |
| `0x1FC0_0000`-`0x1FC1_FFFF` | fetch, `lw` | CPU PROM, 128 KB, repeated every 128 KB through `0x1FC7_FFFF` on a real board | Confirmed (capture) |
| `0x1F00_0000` | `lw` | CPU board status. [2:0] CPU number; bit 3 = 1 and bit 7 = 0 on an IP7 (board type, below); bits [11:8] are an IP5 bus-error code; bit 19 read at an IP9 reset | Confirmed |
| `0x1F00_0003` | `sb` | CPU board control byte (written 4 at an IP9 reset) | Likely |
| `0x1F08_0000` | `lw`, `sw` | Read to clear a latched bus error before each `badaddr` probe and by non-zero CPUs before choosing the console; the IP9 error text calls it `MPSR` (MP bus error status) | Likely |
| `0x1F10_0000` | `lbu` | Timer 0 interrupt acknowledge (read clears Cause IP4) | Confirmed |
| `0x1F18_0000` | `lbu` | Timer 1 interrupt acknowledge (read clears Cause IP6) | Confirmed |
| `0x1F20_0001` | `sb` | Diagnostic LEDs, active low (the PROM writes `~code`) | Confirmed |
| `0x1F40_FFF0`, `0x1F40_FFF1` | built | Unknown | Unknown |
| `0x1F60_0000`-`0x1F60_000C` | `sb` | 8254 interval timer: counter 0 `+0x0`, 1 `+0x4`, 2 `+0x8`, control `+0xC`. The test programs counter 2 = `0x400` (mode 2), counter 0 = `0x3C` and counter 1 = `0x24` (mode 2), then counts 60 Timer0 ticks on Cause IP4 (bit 12) and 100 Timer1 ticks on IP6 (bit 14), polling Cause with interrupts off | Confirmed |
| `0x1FA0_0000` | `sb`, `lbu` | **SCN2681 DUART 0**, one register every 16 bytes, byte at the lowest address. Channel A MR1A/MR2A `+0x00`, SRA/CSRA `+0x10`, CRA `+0x20`, RHRA/THRA `+0x30`; channel B from `+0x80`; IMR `+0x50`, OPCR `+0xD0`, set-output `+0xE0`. Driver name `s2681cons`; 9600 (`0xBB` to CSRA) and 19200 baud | Confirmed |
| `0x1F80_0000` | `sb`, `lbu` | SCN2681 DUART 2, same layout as DUART 0; tested in local loopback (`DUART2 channel A failed!` when absent) | Confirmed |
| `0x1C00_0000` | `lw` | Write-buffer flush: `fn_BFC1880C` reads it after every DUART write | Confirmed |
| `0x1C80_0000`-`0x1C8F_FFFF` | `sw` | On an IP7, `0x3000` written to all 65,536 words at `+4` of each 16 bytes right after the memory pattern test; an IP5 writes the same pattern to `0x1F40_0000`-`0x1F40_FFFF` instead. Likely the tag store of the MP (second-level) cache | Likely |
| `0x1700_0000` | `lw` | Graphics board probe (`badaddr` on `0x1700_0008`); absent on a serial-console system | Confirmed |
| `0x1E40_0000`-`0x1E40_00FF` | `lw`, `sw` | **Sync bus controller (SBC)**, base `0xBE40_0000` from the pointer at `0xBFC1_9A80`. The SBC test writes and reads back its registers (`Error: SBC reg address 0xbe400000, wrote 0x5, read back 0x0` when absent); early on the PROM polls `+0xFC` 50,000 times for a ready bit | Confirmed |
| `0x17F0_8007`, `0x17F0_8107`, `0x17F0_C007`, `0x17F0_C107` | `sb`, `lbu` | SCSI0 and SCSI1: one register pair each (address and data, as a WD33C93 is reached indirectly) | Likely |
| `0x17F6_0000`-`0x17F6_0038` | `lw`, `sw` | Eight IO board mode registers; the test writes `0x5A5A5A5A` and expects it back | Confirmed |
| `0x17FA_0000`, `0x17FB_0000` | `sw` | I/O map RAM: 4,096 entries written `0xA5A5` and read back (`Map location= 0x0 Expected=0xa5a5`); `0x17FB_0000` likely selects the entry | Likely |
| `0x17F0_0000`-`0x17FF_FFFF` | mixed | IO board and sync bus space. `0x17F2_8000` in the sync bus controller (SBC) VME interrupt test; `0x17F3_0000` bits [23:16] & `0x88` decide whether a non-zero CPU owns the console; `0x17F4_0000`-`_0003` written at reset; `0x17F4_8000`, `0x17F6_0000` in the SCSI reset-interrupt checks; `0x17FF_FFF0` read as a signed byte giving the IO board type (2 or 3 seen) | Likely |
| `0x1000_0000`- | `lw`, `sw` | Main memory (`0xB000_0000` kseg1). PROM variables at `0x1000_0400`-`0x1001_3FFF`; the per-CPU slots at `0x1000_0500`; the monitor is loaded at `0x1060_0000` | Confirmed |
| `0x0000_0000`- | `lw`, `sw` | The same memory as `0x1000_0000` (the MP cache test and the kseg0 exception vectors use it) | Confirmed in the model |
| `0x03FF_FFF0`, `0x11FF_FFF0` | `lw` | Top-of-range probes (`0xC3FF_FFF0` is kseg2, through the TLB) | Unknown |

### Board type

`fn_BFC0127C`, `fn_BFC03958` and `fn_BFC00B7C` read `0x1F00_0000` (the version string
loads sit in branch delay slots, so read them with that in mind):

| Test | Board | Return value |
| --- | --- | --- |
| bit 3 clear | IP5 | 3 |
| bit 3 set, `(v & 0x00F0_0088) != 0x88` | IP7 | 5 |
| `(v & 0x00F0_0088) == 0x88` | IP9 | 6 |

An IP7 reads bit 3 = 1 and bit 7 = 0. The reference model, given that, prints
`Version 4.0 IP7 OPT`; given bit 3 = 0 it prints the IP5 string. (The first version of
this table had IP5 and IP7 swapped.)

### Console selection

`fn_BFC00AAC`: CPU 0 always prints on DUART 0 at `0x1FA0_0000`. Another CPU prints
only if `((0x17F3_0000 >> 16) & 0x88) == 0x88`; otherwise its output is dropped.

### Device access helpers

`fn_BFC00730` (read byte), `fn_BFC00798` (read half), `fn_BFC00800` (read word),
`fn_BFC00868` (write byte), `fn_BFC008CC` (write half) and `fn_BFC00930` (write word)
take the address in `$a0` (and the value in `$a1`). Each clears Status.IsC around the
access if it is set, so device registers work while the cache is isolated.
`disprom.py` records calls to them in `io_map.txt` when `$a0` is a known constant.

### Probing absent hardware

`badaddr` (`fn_BFC03378`) reads `0x1F08_0000`, flushes the write buffer, makes the
access, then reads `0x1F00_0000`. On an IP5 it reports an error when bits [11:8] read
`0x5`; on an IP7 or IP9 its status test can never be true, so it always returns 0 ("no
error"). The PROM probes the graphics board (`0x1700_0008`, then the GM status at
`0x1E40_00FC`, base `0xBE40_0000` from a pointer table at `0xBFC1_9A80`) before any
exception handler is installed: the per-CPU frame pointer that the default handler
uses (`0xB000_4CD0 + 512 * cpu + 0x0C`) is set only later, by `fn_BFC0A7F0`.

So on an IP7 **a read of an absent address must complete without an exception**. In
the reference model, raising a bus error there sends the PROM into its default handler
with a null frame pointer; returning 0 or all ones lets it time out on the graphics
board (50,000 polls of `0x1E40_00FC`) and carry on to the serial console, as a
machine without graphics does. Which value the real bus returns, and whether it
also latches an error bit or interrupt, is still open.

### Multiprocessor start-up

All CPUs run the PROM from reset at the same time; each reads its number from
`0x1F00_0000[2:0]`. They talk through mailboxes in RAM, not hardware registers:

- Each CPU has a 128-byte slot at `0xB000_0500 + 128 * cpu` (`0x1000_0500` physical).
  Word 0 is `0xDEADBEEF`, word 1 a check word chosen so that the 32 words sum to
  `0xFFFF_FFFF` (`fn_BFC032B4` writes a slot, `fn_BFC03230` checks one). Word 2
  (`+0x08`) is the CPU number posted, `+0x0C` the master's acknowledgement, `+0x1C`
  and `+0x20` a UTLB-miss and a general exception vector (0 means the PROM default),
  `+0x2C`/`+0x30` cache sizes.
- The master (CPU 0) clears slots 0-7 to `-1` and prints `Looking for additional
  CPUs!`. It then scans slots 1-7 up to 2,000 times; a valid slot whose `+0x08` differs
  from `+0x0C` is a new CPU: it prints `CPU n recognized`, copies `+0x08` to `+0x0C` and
  rewrites the check word, waits a fixed delay and scans again until a scan finds
  nothing new.
- A slave prints `CPU n waiting for Master to test memory` (on its own console path,
  normally dropped), blinks its LEDs `0xFF`/`0x00` and polls its slot; when the slot is
  valid it jumps to an entry point from a table at `0xBFC1_A29C` (indexed by CPU).

The handshake is pure memory and timing loops, so it needs shared, coherent memory
at `0x1000_0000` and nothing else. The slaves' delay loops are counted in instructions.

### IO board device pointers

`fn_BFC063A0` fills a table in RAM that later code uses for the IO board's devices
(an IO3, type 3 at `0x17FF_FFF0`, to confirm):

| Table entry | Address | Use |
| --- | --- | --- |
| `0xB000_5D00`, `5D04` | `0x17FE_0000`, `0x17FE_8000` | `5D00` is read as `CLEARMASK` after SCSI resets |
| `5D08`; `5D0C`-`5D18` | `0x17F4_0000`; `0x17F4_0000`-`_0003` | Mode word; its four bytes |
| `5D1C`, `5D20`, `5D24` | `0x17FA_0000`, `0x17FB_0000`, `0x17F2_8000` | I/O map write, select, read |
| `5D28`/`5D2C`, `5D30`/`5D34` | `0x17F0_8007`/`0x17F0_C007`, `0x17F0_8107`/`0x17F0_C107` | SCSI0, SCSI1 register pairs |
| `5D38`, `5D3C` | `0x17F5_4000`, `0x17F5_8000` | Unknown |
| `5D40`, `5D44` | `0x17F3_0000`, `0x17F3_4000` | Unknown (`0x17F3_0000` decides a slave's console) |
| `5D48`, `5D4C` | `0x17F1_0000`, `0x17F1_3FF8` | Likely NVRAM, with clock registers at the top |
| `5D50`, `5D54` | `0x17F4_8000`, `0x17F4_C000` | Used in the SCSI reset-interrupt checks |
| `5D58` | `0xF` | Passed to the SBC routine `fn_BFC067A4` |
| `5D5C` | IO board type | 1, 2 or 3 |

## Running the PROM (reference model)

`tools/ip7sim.py` is the start of the Gate 2 reference model: a big-endian R3000
interpreter with the R3000 CP0 (KU/IE stack, `RFE`, 64-entry TLB, BEV vectors, Random,
cache isolation and swap), 64 KB tagged I- and D-caches, main memory at physical
`0x1000_0000` and `0x0`, an R3010 (round to nearest only), and the devices identified
so far. Other addresses are logged; a
read of an address no device answers returns 0, all ones or a bus error
(`--unmapped`).

```
python3 tools/ip7sim.py ip15prom.070-040x-008.bin --max 60000000 --unmapped zero \
    --io-log io.log --calls calls.txt --exc
python3 tools/iosummary.py io.log
```

`--io-log` writes every access outside RAM and the PROM, `--calls` the first entry into
each function, `--exc` each exception. It runs about 400,000 instructions a second.

## Diagnostics the PROM runs

From the capture and strings, in order: memory address pattern test (PROM RAM),
search for other CPUs, UART ports (DUART0 A/B, DUART2 A/B, so at least two DUARTs),
Timer/Clock (Timer0, Timer1), FPU (`FPU not found` is an error), sync bus controller
(VME interrupt pending and level registers), I/O mapper, interrupt vectors and mode
registers, SCSI controller (SCSI0 and SCSI1 ID registers and reset interrupts), data and
instruction caches (tag change flushes, isolation, parity detection, 1 instruction per
cycle from the I-cache), full memory test, MP caches, then sizing and clearing memory
(`MC2 Memory =`) and loading the monitor.

These checks are stricter than "a register exists": the cache test requires that bad
parity can be detected, and the I-cache test times execution. Gates 6 and 10-12 need
to pass each one or show that the PROM can skip it (for example a "no diagnostics"
switch).

## How far the PROM runs in the model

On 2026-11-24, and again on 2026-12-24 with the same output, `ip7sim.py --ram 8 --unmapped zero`, one CPU, 260 million instructions
(about ten minutes). The output matches the real board's capture line for line, up to
where the monitor would start:

```
Version 4.0 IP7 OPT Fri Apr 26 17:12:22 PDT 1991 SGI
Memory address pattern test from B0000000 to B0014000
Looking for additional CPUs!
Total of 1 CPUs running!
Testing all UART's ports                        PASSED.
Timer/Clock                                     PASSED.
Floating Point Unit                             PASSED.
Sync Bus Controller                             PASSED.
I/O Mapper, INT Vectors, MODE Regs              PASSED.
SCSI Controller                                 PASSED.
Data and Instruction Caches                     PASSED.
Full Memory Test                                PASSED.
MP Caches                                       PASSED.
Initialize local hardware!
CPU     LOCAL DIAG      1st CACHE       MEMORY          MP CACHES
0       Passed          Passed          Passed          Passed
Sizing and clearing 8 Mbytes of memory!   Initialize local hardware!
Loading Monitor ... Done!
Zero data from I/O prom
Bad I/O Prom's data
DBG:
```

- `SCSI Controller PASSED` means little: no SCSI chip is modelled, and reads of 0 pass.
  The model also prints `WARNING: No SCSI0 reset interrupt on SBC!` (and SCSI1),
  which the real board does not.
- The PROM stops because the **command monitor is not in the CPU PROM**. "Loading
  Monitor" fetches it from the IO board's PROM into `0xB060_0000` (physical
  `0x1060_0000`, cleared to 256 KB first) through `fn_BFC068C4`, which talks to the IO
  board through the SBC; `fn_BFC053EC` then checks it: non-zero, and starting with
  eight `j`/`nop` pairs whose `j` has high half `0x0818` (targets near `0x0060_0000`).
  The System Maintenance Menu and the `>>` prompt are in that image, so the IO board
  PROM (Gate 0) is now the next blocker.
- On a failure the PROM drops into a small debug monitor: `pon>` (power-on) or `DBG:`,
  on the console. That is useful for board bring-up.

## What the model had to get right

Each of these was found because a diagnostic failed until the model did it:

- **Absent reads complete** (see [Probing absent hardware](#probing-absent-hardware)).
- **Memory is at physical `0x1000_0000`, and physical `0x0` shows the same memory.**
  The PROM tests memory through `0xB000_0000`, and the MP cache test reaches the same
  words through `0xA000_0000`.
- **R3000 caches with real tags.** Direct-mapped, one-word lines, write-through. A
  cached store to a ROM address stays in the D-cache (the MP cache test keeps
  variables there).
- **Cache isolation (IsC) affects only cacheable accesses.** The PROM keeps its stack
  in kseg1 while the cache is isolated. The 4D/70's PROM needs the opposite, so it is a
  setting of each model, `ISOLATE_UNCACHED`; which of the two an R2000 or R3000 does, or
  whether the boards differ, is not known.
- **Status.CM follows the last D-cache load**, isolated or not: set on a miss, cleared
  on a hit.
- **Status.SwC swaps the caches for data accesses**, isolated or not.
- **CP0 Random counts down 63 to 8 once a cycle.** The I-cache test checks that two
  reads five instructions apart differ by 5 when running from the cache.
- **SBC:** read/write registers at `0x1E40_0000`; reading a level register (`+0x40` to
  `+0x7C`) clears the pending register `+0xD8`; reading `+0x80` clears `+0xC8`, `+0xA0`
  clears `+0xD0`.
- **IO board registers are bytes**: the mode word at `0x17F4_0000` is its four byte
  registers read together.
- **I/O map RAM:** write `index << 16 | value` to `0x17FA_0000`; select with
  `index << 16` to `0x17FB_0000`; read the value shifted left 12 at `0x17F2_8000`.
- **Timers:** Timer0 on Cause IP4, Timer1 on IP6, acknowledged by reading
  `0x1F10_0000` and `0x1F18_0000`.

## Corrections to the plan

- The console UART is an **SCN2681 DUART**, not a Z8530, and the PROM expects at least
  two DUARTs (DUART 0 at `0x1FA0_0000`, DUART 2 at `0x1F80_0000`).
- Absent addresses must not raise a bus error on reads (see
  [Probing absent hardware](#probing-absent-hardware)).
- The CPUs start together and find each other through RAM mailboxes; there is no
  run-control register to release them (unlike `mips32_1x4`'s `CORE_RUN`).
- The IO board has **two SCSI channels** (SCSI0, SCSI1).
- Main memory is at physical `0x1000_0000`, and physical `0x0` shows the same memory.
- The command monitor comes from the IO board PROM, not the CPU PROM.

## Next

- Find the IO board PROM (Gate 0) and model how `fn_BFC068C4` fetches it through the
  SBC, to reach the System Maintenance Menu and `>>`.
- Speed the model up: 260 million instructions take about ten minutes.
- Decode the SCSI register pairs and confirm the WD33C93.
- Run two CPUs in the model to exercise the mailbox start-up and `MP Caches`.
- Find the NVRAM and real-time clock, which the monitor's environment needs.
- Find what a read of an absent address really returns on an IP7.
