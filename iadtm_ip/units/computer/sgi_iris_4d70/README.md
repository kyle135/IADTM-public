# SGI Professional IRIS 4D/70 (IP4)

**Status:** Planning. Gates 0-2 are under way: a Python reference model runs the CPU PROM
through its power-on tests, all of which pass, to the command monitor's `>>` prompt, and
boots a program from a SCSI disk image. The core and board are chosen (Gate 3) and the core
has its R3000 caches and bus errors in simulation (Gate 4); of the board's own chips,
the serial chip, the timer, the local I/O registers, the NVRAM with its clock, the
memory controller with parity and the SCSI (WD33C93, disks, DMA) have RTL (Gate 6),
simulated only. The work is tracked as [`FEAT-088`](../../../../ISSUES.md).

The 4D/50 and 4D/70 are single-processor VME machines: one R2000 with an R2010 FPU on an
IP4 CPU board, which also carries the memory, three SCN2681 DUARTs, an 8254 timer, a
WD33C93 SCSI controller, NVRAM with a DS1215 clock, an SAA1099 sound chip and the VME
interface. The 4D/70 runs at 12.5 MHz, the 4D/50 at 8 MHz.

This unit exists because the [4D/340](../sgi_iris_4d340/README.md) (`FEAT-045`) is
blocked: its command monitor is in an IO board PROM that has not been found. The IP4 keeps
its whole monitor in the CPU PROM, which we have, and MAME emulates it, so it can be
checked. The R3000 work (big-endian core, CP0, TLB, caches, FPU) is shared between them.

## Reference Material

| What | Where | Notes |
| --- | --- | --- |
| CPU PROM | Kept outside the repository; see [`doc/sources.md`](doc/sources.md) | Four 64 KB byte-lane EPROMs, `070-0093` to `070-0096`. Rev -008 is Version 4D1-2.1 (November 1987), rev -009 is 4D1-3.0 (January 1988), rev -010 is 4D1-3.1 (December 1988). The model runs -009, and -008 and -010 too ([revisions](doc/prom_analysis.md#other-revisions)). |
| Emulator | MAME [`src/mame/sgi/ip4.cpp`](https://github.com/mamedev/mame/blob/master/src/mame/sgi/ip4.cpp) | The address map the model uses. Its NVRAM image is not in hand; `tools/mknvram.py` builds one. |
| Ethernet board PROMs | [`doc/sources.md`](doc/sources.md#cmc-ethernet-board) | `070-0131/0132-002`: a 68000 board by Communication Machinery Corporation, 1984. Probably the VME Ethernet the PROM boots from; not confirmed. |
| Manuals | [bitsavers.org/pdf/sgi/iris4d](https://bitsavers.org/pdf/sgi/iris4d/) | |
| Operating system | Not in this repository | IRIX 3.x for IP4. |

## Reference Model

[`tools/ip4sim.py`](tools/ip4sim.py) is the IP4 board on top of the 4D/340 model's R3000
core ([`../sgi_iris_4d340/tools/ip7sim.py`](../sgi_iris_4d340/tools/ip7sim.py)). It adds
the IP4 address map, the soft reset, the DS1215 clock, VME slave access to the board's
own RAM, parity checking, an R2010 FPU with exact rounding and the R2010's own
rules for what it leaves to software, and a WD33C93 SCSI controller with disk and CD-ROM
images ([`tools/scsi.py`](tools/scsi.py)) behind the board's SCSI DMA. Serial port 0
(DUART 1 channel A) is the console, on stdout. At the end of a run it reports what the PROM sent on
the other serial channels (serial port 1 with `console=a` or `r`).

```sh
python3 tools/ip4sim.py ip4prom.070-009x-009.bin --max 200000000 --stop-on '>> '
# save the state at the prompt, then try commands without the 30-minute boot:
python3 tools/ip4sim.py ip4prom.070-009x-009.bin --max 200000000 --save mon.pkl --save-on '>> '
python3 tools/ip4sim.py ip4prom.070-009x-009.bin --load mon.pkl --max 400000000 --input 'printenv\r'
```

`--disk [ID=]IMAGE` attaches a disk image (ID 1 unless given, as in MAME; repeatable),
`--cdrom [ID=]IMAGE` a read-only CD-ROM (ID 4), and `--scsi-log` reports each WD33C93
command and DMA transfer. [`tools/mkvh.py`](tools/mkvh.py) builds a disk with an SGI
volume header, and [`tools/dkboot.S`](tools/dkboot.S) is a small program to boot from it:

```sh
mips-elf-gcc -march=r3000 -mno-abicalls -G0 -EB -c tools/dkboot.S -o dkboot.o
mips-elf-ld -EB -Ttext=0x80100000 -e _start -N dkboot.o -o dkboot.elf
mips-elf-objcopy -O binary -j .text -j .data dkboot.elf dkboot.bin
python3 tools/mkvh.py disk.img --size 64 --coff dkboot=dkboot.bin@0x80100000
python3 tools/ip4sim.py ip4prom.070-009x-009.bin --disk disk.img --max 400000000 --save mon.pkl --save-on '>> '
python3 tools/ip4sim.py ip4prom.070-009x-009.bin --load mon.pkl --max 345000000 \
    --input 'boot -f dksc(0,1,8)dkboot\r'
```

```text
>> boot -f dksc(0,1,8)dkboot
12624+0+0 entry: 0x80100000

dkboot: loaded from SCSI disk by the WD33C93 and IP4 DMA
dkboot: 12 KB pattern read back from 25 blocks: good
exit(0) called
```

[`tools/mknvram.py`](tools/mknvram.py) builds a valid NVRAM image (`--nvram`) from the
defaults and `--set NAME=VALUE`, and decodes one with `--show`
([layout](doc/prom_analysis.md#nvram)). With `bootmode=c` the PROM runs only the console and
memory tests and boots `bootfile` by itself, 17.4 million instructions from power-on:

```sh
python3 tools/mknvram.py nvram.bin --set bootmode=c --set 'bootfile=dksc(0,1,8)dkboot'
python3 tools/ip4sim.py ip4prom.070-009x-009.bin --nvram nvram.bin --disk disk.img --max 30000000
```

```text
Autoboot: Waiting to load dksc(0,1,8)dkboot (CTRL-C to abort, RETURN to expedite) ... loading
```

`bootmode=d` runs every power-on test (the listing below) and `m` goes to `>>` after the
first three. `--idprom FILE` and `--sysid FILE` (32 bytes each) give the two ID PROMs
contents ([ID PROMs](doc/prom_analysis.md#id-proms)); without them they read as zeros.
The DS1215 clock starts at host time; the PROMs accept only 1972-1999, so they reset it
to 1 January and print `setting secs=0 ...`, and it keeps the time they write.
`--rtc YYYY-MM-DD[THH:MM[:SS]]` starts it at a given time instead.

The prompt comes after 304.6 million instructions, about 15 minutes: the model runs about 85,000
instructions a second, but runs the passes of the PROM's delay loop at once (the SCSI test alone
sleeps 10 seconds, 143 million instructions).
What the PROM prints, from power-on (rev -009, 8 MB, no NVRAM image, no graphics, a disk at ID 1):

```text
Starting power-on tests:
Console DUART                   PASSED.
Memory walking bit              PASSED.
Memory address uniqueness       PASSED.
Parity mechanism                PASSED.
Data and Instruction Caches     PASSED.
CPU Address Translation (TLB)   PASSED.
VME interface                   PASSED.
Non-Volatile memory             PASSED.
Timer/Clock                     PASSED.
DUARTs 0, 1, and 2              PASSED.
Local I/O Interrupt             PASSED.
Floating Point Unit             PASSED.
Starting SCSI tests:
Controller: 0  Disk ID: 1 (IADTM IP4 0001)Controller: 0  No SCSI devices found
Starting ID and SYSID PROM tests:
...
Starting Sound Chip test:
    Test freq gen # 0 1 2 3 4 5
nv ram checksum incorrect
nv ram not valid
gfx: no keyboard
can't open gfx(0)

Monitor Version 4D1-3.0 PROM IP4 OPT Mon Jan  4 12:19:34 PST 1988 SGI
Memory size: 8388608 (0x800000) bytes
Icache size: 65536 (0x10000) bytes
Dcache size: 32768 (0x8000) bytes
>>
```

At the prompt, with the state saved there:

```text
>> printenv
netaddr=192.0.2.1
dbaud=9600
rbaud=1200
bootfile=dkip(0,0,8)sash
bootmode=m
console=g
root=ips0d0s0
keybd=df
gfx=dead (No keyboard)
```

Every power-on test passes. The SCSI line runs on and ends in `No SCSI devices found`
although it found the disk; that is the PROM's own doing ([SCSI](doc/prom_analysis.md#scsi)).
What the model had to get right, including the R2010 rules the
FPU test pins down, is in [`doc/prom_analysis.md`](doc/prom_analysis.md).

## Plan

The gates follow the [4D/340 plan](../sgi_iris_4d340/README.md#plan), without its
multiprocessor and IO board gates. Don't skip ahead: a PROM that seems to boot on
hardware that is only roughly right fails again at a later gate.

| Gate | Name | Milestone | Depends on |
| --- | --- | --- | --- |
| 0 | Source material | PROMs and IRIX media in hand, identified | - |
| 1 | PROM analysis | Hardware map of everything the PROM touches | 0 |
| 2 | Reference model | The model reaches `>>` and every power-on test passes | 1 |
| 3 | Core and board decision | CPU core and target board chosen, logic budget | 1 |
| 4 | Big-endian R3000 core | Exceptions, `RFE`, TLB and caches match the model | 2, 3 |
| 5 | R2010 FPU | Every check of the PROM's FPU test passes | 4 |
| 6 | System top level | `sgi_iris_4d70` lints with every block | 4 |
| 7 | PROM console | Power-on tests and banner on the serial port, in simulation | 6 |
| 8 | Monitor | `>>` prompt, `help`, `printenv`, in simulation | 7 |
| 9 | Board | `>>` prompt on the board's UART | 5, 8 |
| 10 | SCSI | The PROM lists and reads a disk and CD-ROM image on an SD card | 9 |
| 11 | Standalone boot | `sash` and `fx` run from the disk image | 10 |
| 12 | IRIX | IRIX 3.x installed and multiuser on the serial console | 11 |
| 13 | Ethernet | IRIX on the network | 12 |
| 14 | Sign-off | Regression entries and long-run stability | 12 |

### Gate 0 - Source material

- [x] The rev -008, -009 and -010 CPU PROMs identified: images, byte lanes, versions and hashes
      in [`doc/sources.md`](doc/sources.md). The flat 256 KB images interleave the four
      chips, `070-0093` in bits 31-24.
- [ ] The rev -010 chips for lanes 0-2 as separate dumps (only the flat image and
      `070-0096-010` are in hand).
- [x] An NVRAM image, or the PROM's defaults recorded: `tools/mknvram.py` builds one from the
      defaults the PROM writes (MAME's own image is not in hand).
- [ ] IRIX 3.x for IP4.

### Gate 1 - PROM analysis

- [x] Disassembly: `mips-elf-objdump -D -b binary -m mips:3000 -EB --adjust-vma=0xBFC00000`.
- [x] The reset path, including the one-time VME SYSRESET
      ([`doc/prom_analysis.md`](doc/prom_analysis.md#reset)).
- [x] Every address the power-on tests touch is mapped
      ([hardware map](doc/prom_analysis.md#hardware-map)).
- [x] The NVRAM layout, checksum and `bootmode` values ([NVRAM](doc/prom_analysis.md#nvram)).
- [x] The console selection rule: `console` `g`, `d`, `a` or `r` and the graphics
      fallback ([NVRAM](doc/prom_analysis.md#nvram)).
- [x] The ID PROM and the serial SYSTEM ID PROM: how the PROM reads them
      ([ID PROMs](doc/prom_analysis.md#id-proms)); their contents are not dumped.

### Gate 2 - Reference model

- [x] `tools/ip4sim.py` reaches `>>` from power-on.
- [x] Every power-on test passes, the FPU's included ([what it took](doc/prom_analysis.md#fpu-test)).
- [x] The monitor answers at the prompt: `help` lists its commands and `printenv` shows
      the defaults it uses with invalid NVRAM. The 3.0 monitor has no `hinv`.
- [x] The WD33C93 with a disk image, for Gate 10's reference: the SCSI tests find the
      disk, and the monitor boots a program from its volume header
      ([SCSI](doc/prom_analysis.md#scsi)).

### Gate 3 - Core and board decision

- [x] Core: `mips32_1` in its [R3000A mode](../../cpu/mips32_1/README.md#67-r3000a-mode), with
      `BIG_ENDIAN`, `TLB_ENABLE`, `FPU_ENABLE`, `FPA_R2010` and `R3K_CACHES` set (2026-12-21), and
      `FP_CMP_STAGE` for timing (2026-12-22).
- [x] Board: the QMTECH EP4CGX150, starting at 25 MHz (2026-12-21).
- [x] Logic and block RAM budget from a Quartus build (`make quartus_fit`, Quartus 18.0, commit
      `1729d0a`, 2026-12-22). The whole system, routed, on the EP4CGX150DF27I7: 49,461 of
      149,760 logic elements (33%) and 166 of 720 M9K blocks (23%). It meets 25 MHz with each
      of three placement seeds: 29.90 to 30.44 MHz at the slow 100C corner, setup slack at
      least 6.553 ns, hold slack at least 0.153 ns. Only the clock is a real pin there; the
      board image (Gate 9) has the real pins and I/O timing.

### Gate 4 - Big-endian R3000 core

- [x] A directed program passes on that build in simulation, from uncached and cached code:
      exceptions, `RFE`, TLB, caches (isolate, swap, parity), bus errors and interrupts
      (`make verilator_r3000_check` in `mips32_1`).
- [x] Its trace matches the Gate 2 model on our own programs, on the whole board in simulation
      (`make trace_check`, 2026-12-24). [`tools/ip4_trace.py`](tools/ip4_trace.py) steps `ip4sim.py`
      along the RTL's trace and compares every PC, instruction, register write, store and
      exception. Two kinds of program run: the test PROM (1.8 million instructions, most of them
      polling), and random ones ([`tools/trace_random.py`](tools/trace_random.py), about 37,000
      instructions each) with faults of every kind, TLB misses, aliased and isolated cache accesses
      and interrupts throughout; 24 seeds pass. What depends on time (where interrupts land, status
      registers, Random) is taken from the RTL, so this does not check it; the script's header
      lists it all. It found two bugs in the core, both fixed: an overflow exception
      taken at the wrong instruction (`BUG-102`), and the first half of an unaligned load lost when
      the second half misses the TLB (`BUG-103`). It also corrected the model: BadVAddr after a
      parity error and on `LWL`/`LWR`, `SWL`/`SWR` faults, Cause.BD after a branch not taken,
      `LWC2`/`SWC2`, Index.P, and bit 7 of the DUARTs' input port.
- [x] The same trace with SGI's PROM and its short set of power-on tests (NVRAM `bootmode=m`), on the
      core of `a0c9cb7a` (2026-12-24): 4D1-3.0 (17.3 million instructions) and 4D1-2.1 (16.8 million) match
      the model from power-on through `help`, `printenv` and a boot of `dkboot` from the SCSI disk.
      No exception or interrupt is taken on that path. To repeat it, give the bench
      `+TRACE=<file>` (a FIFO will do) and run `tools/ip4_trace.py` on it.
- [x] The same with every power-on test, on the core of `e8f70ccc`: 4D1-3.1 (2026-12-24, 69.6 million
      instructions, 976 exceptions, one interrupt), through its menu, `help`, `printenv` and a disk boot.
- [x] The same with 4D1-3.0 (2026-12-24): 104.7 million instructions, 976 exceptions, one interrupt, from
      power-on to `>>`. The session ends there; the disk boot of 3.0 is in the short trace above.
- [x] The same with 4D1-2.1 (2026-12-24): 104.7 million instructions, 976 exceptions, one interrupt, from
      power-on to its prompt; its disk boot is in the short trace above too.
- [x] The PROM's cache and TLB tests pass on the core, in the whole board (Gate 6,
      `make prom_check`). They needed these changes to it: `BC0F`, which the PROM uses to wait for
      the write buffer (`BC0_ENABLE`), and byte and halfword stores that invalidate the word in
      the data cache, as the PROM's test expects (`r3000_caches`, `R2000`).

### Gate 5 - R2010 FPU

- [x] The last-result latch that sends some `cvt.s` and `cvt.d` to software
      ([FPU test](doc/prom_analysis.md#fpu-test)): `FPA_R2010 = 1` in `mips32_1`, checked
      against the model on random programs (`make verilator_r2010_check`).
- [x] The core and the model agree on NaNs, invalid operations and MOV, where they differed
      until 2026-12-25 ([table](doc/prom_analysis.md#where-core-and-model-differed)).
      `make verilator_r2010_check` and `make trace_check` compare them on these operands.
- [ ] What a real R2010 does with NaN operands and MOV: the documents found lean one way
      without settling it. The R2010 architecture document or a real R2010 would.
- [x] The PROM's FPU test passes on the core (Gate 6, `make prom_check`).

### Gate 6 - System top level

- [x] The serial chip, [`scn2681`](../../peripheral/scn2681/README.md), and the timer,
      [`i8254`](../../peripheral/i8254/README.md), each pass their own bench in simulation.
      SGI's PROM passes its serial port and timer tests on them (below).
- [x] The local I/O registers, with the interrupt status and the timer interrupt latches:
      [`hdl/ip4_lio.sv`](hdl/ip4_lio.sv). `make lio_check` replays random accesses and interrupt
      events that [`tools/lio_vectors.py`](tools/lio_vectors.py) runs on `ip4sim.py`, and checks
      every read, the CPU config and the CPU interrupt lines (3 seeds, 60,000 steps). Where it
      goes beyond the model:
      - The DUARTs' interrupt lines drive local I/O bits 0-2, as in MAME's map. The model
        drives them too since 0.21; `make top_check` compares the two. On the way to the
        prompt the three PROMs keep every mask written at 0 and poll instead.
      - `i_err` raises CPU interrupt 5 with an error address: a VME write that nothing answers
        (`ip4_vme`). The PROM names this address "Write Bus Error Address" in its exception
        report ([interrupt 5](doc/prom_analysis.md#interrupt-5)).
      - A read of `0x1FA8_0004` gives the WD33C93 an 8-clock master reset, and `0x1FA8_0000`
        does nothing. The model treats the first as an instant reset too.
      - The timers set their interrupt latches on a rising edge of the 8254's `OUT0` and `OUT1`.
      - SIN's board reset clears the CPU config and the interrupt latches, as the model's
        does; the local I/O status follows its sources and is not cleared.
- [x] The NVRAM with its DS1215 clock: [`hdl/ip4_nvram.sv`](hdl/ip4_nvram.sv). `make nvram_check`
      replays NVRAM reads and writes, clock sessions (the recognition pattern, sometimes broken
      by a wrong bit or a read; then 64 reads, 64 writes or a mix) and time passing, made by
      [`tools/nvram_vectors.py`](tools/nvram_vectors.py) on `ip4sim.py` with its clock's host time
      held. 3 seeds, about 278,000 reads, each matching. Start and written times are chosen near the
      end of a minute, a day, a 30-day month, February and the years 1996, 1999 and 2069, so
      the run crosses them. Copies with eight faults (leap years, 30-day months, the wrap from
      99 to 00, the weekday, a read not restarting the match, a commit after a read, writing
      byte 0x7FF while the clock is open) all fail. Where it differs from the model:
      - The clock counts on the board's 100 Hz input, `i_tick_100hz`, not the host's clock.
        Hundredths count, and the model always reads 0.
      - It powers on at `INIT_TIME` (1990-01-01 00:00:00 by default): the chip's battery is
        not kept. The PROM's `initializing tod clock` path has not run on the RTL.
      - A written date that does not exist is taken as written; the model keeps its old time.
      - The ID PROMs are in `ip4_lio`.
- [x] The memory controller with byte parity: [`hdl/ip4_mem.sv`](hdl/ip4_mem.sv), an AHB-Lite
      slave for the core's data bus, with a byte port for SCSI DMA and the parity reports that
      `ip4_lio` takes. `make mem_check` replays CPU loads and stores (as pipelined AHB
      transfers), CPU config changes and DMA bytes that [`tools/mem_vectors.py`](tools/mem_vectors.py)
      runs on `ip4sim.py`, with a memory that answers after 1-4 clocks and background DMA
      competing for it. 3 seeds of 20,000 steps: about 20,000 reads, 5,100 parity errors (each
      with the two-clock AHB error response, its parity register bits and error address) and
      7,200 DMA bytes match. Copies with nine faults all fail. Where it differs from the model:
      - Each byte keeps a bad-parity flag, not a parity bit: the same to the CPU, but it would
        not catch a fault in the board's own memory.
      - Parity is checked on reads that reach memory. The model checks every kseg0 and kseg1
        load, so a cached load that hits in the cache is checked there and not here, and a
        cache refill here checks all four bytes of the word, where the model checks the bytes
        loaded. Mapped loads are checked here and not in the model. The PROM's parity test
        passes on both.
      - How the 36-bit words (data and flags) go into the QMTECH board's 32 MB, 16-bit SDRAM
        is left to the board's top level. VME slave access to RAM belongs to the VME interface.
- [x] The SCSI: [`hdl/ip4_scsi.sv`](hdl/ip4_scsi.sv) holds the board's SCSI DMA address
      registers, the WD33C93 ([`hdl/ip4_wd33c93.sv`](hdl/ip4_wd33c93.sv)) and the disks
      ([`hdl/ip4_scsi_disk.sv`](hdl/ip4_scsi_disk.sv)) on a 512-byte block port. As in the
      model, there is no SCSI bus: a Select-and-Transfer runs its command on an emulated disk
      (INQUIRY, TEST UNIT READY, REQUEST SENSE, READ CAPACITY, MODE SENSE, MODE SELECT, READ
      and WRITE (6 and 10) and the no-data commands) and moves the data by DMA through
      `ip4_mem`, or through the Data register. `make scsi_check` replays what
      [`tools/scsi_vectors.py`](tools/scsi_vectors.py) does on `ip4sim.py` with disk images:
      register accesses, every command, random CDBs, counts, LUNs and CDB sizes, polled and
      DMA transfers, and master resets. Seeds 1, 4, 5 and 6 (one disk, a CD-ROM, three disks
      twice): 116,078 reads, 142,868 writes and the interrupt line after each, 138 master
      resets, 1,177,600 RAM words and the disk images match; seeds 7 and 9-12 pass too. Of 16
      fault copies, each fails on at least one seed (ten ran on seeds 2-4, six on 1, 4, 5
      and 6). Where it differs from the model:
      - Each access waits until the chip has finished its own work; the model does a command
        at once, so a driver that polls mid-transfer sees BSY here.
      - A command written while one is running is ignored, and a Reset command during a
        polled transfer ends it. The model keeps state across these, which drivers do not do,
        so the vectors leave them out; also Data writes during a polled read.
      - The disks' blocks are on a block port; the SD card behind it is the board's top level.
        A write that ends inside a block reads the block first and writes it whole.
      - The model's own fix: a polled read of 0 bytes left its transfer open, so a later Data
        read raised a second completion interrupt. It now ends once (`tools/scsi.py`).
- [x] The VME interface, as a stub for a crate with no cards: [`hdl/ip4_vme.sv`](hdl/ip4_vme.sv),
      an AHB-Lite slave. With the VME slave enable (CPU config bit 11) the A24 and A32 windows
      reach the board's own RAM and writes to the mailbox pulse `ip4_lio`'s `i_mail`, as the
      PROM's VME test needs; any other read takes a bus error, and any
      other write raises interrupt 5. It moves RAM data a byte at a time through `ip4_mem`'s DMA port, which it shares with the SCSI. `make vme_check` replays
      accesses that [`tools/vme_vectors.py`](tools/vme_vectors.py) runs on `ip4sim.py`, with other
      DMA competing: 3 seeds of 20,000 steps, about 18,800 reads, 19,300 writes, 10,900 read bus errors,
      9,100 failed writes and 1,900 mailbox writes match, and the RAM at the end. Copies with 13 faults all fail.
      Where it differs from the model: a write through a window clears the bytes' bad-parity
      flags, and the model leaves them.
- [x] The SAA1099 sound chip, as a stub: [`hdl/ip4_lbus.sv`](hdl/ip4_lbus.sv), the bridge from the
      CPU's bus to the local I/O blocks and the PROM, takes its writes and brings them out on
      `o_snd_*`. There is no sound yet. Addresses with nothing behind them read 0, as in the model.
- [x] [`hdl/sgi_iris_4d70.sv`](hdl/sgi_iris_4d70.sv), with every block, lints (`make lint`: no
      warnings in the board's files; the core's own are in `lint.log`). It joins `mips32_1` and
      `r3000_caches` to the board through [`hdl/ip4_bus.sv`](hdl/ip4_bus.sv), which also turns the
      core's lane addresses (byte XOR 3, halfword XOR 2) back into big-endian offsets. SIN's board
      reset waits for the bus to be idle, then resets the CPU, the timer, the CPU config and the
      interrupt latches; DUARTs, SCSI, NVRAM and memory keep their state, as in the model.
- [x] The whole board runs a test PROM of our own ([`sw/`](sw/)): `make top_check` runs it on the RTL
      and on `ip4sim.py`, and what it prints on serial port 0 and the disk afterwards are the same
      (3 seeds of memory, PROM and disk waits). It covers the board reset, every load and store
      size cached and uncached, `lwl`/`lwr`/`swl`/`swr`, parity errors, both ID PROMs, the NVRAM's
      bytes, VME windows (A32 through the TLB), bus errors and the mailbox, a DUART's loopback, both
      timers' latches, SCSI reads and writes by DMA, interrupts taken from software, both timers,
      the mailbox and the SCSI, TLB refill, invalid and modified exceptions, the DS1215 set and read,
      and FPU arithmetic, conversions and compares. Copies with 19 wiring faults all fail.
- [x] SGI's PROM runs on the RTL through its power-on tests: `make prom_check PROM=<image>`
      ([`hvl/sgi_iris_4d70_prom_tb.sv`](hvl/sgi_iris_4d70_prom_tb.sv)) runs the unmodified image,
      kept outside the repository, on the whole board with 8 MB of RAM, no disk and memory that
      answers at once. 4D1-2.1 (-008) and 4D1-3.0 (-009) report PASSED for the console DUART, memory,
      parity, caches, TLB, VME, non-volatile memory, timers, DUARTs, local I/O interrupt and FPU, and
      go on to SCSI; so does 4D1-3.1 (-010, with `PROM_STOP="SCSI controller"`), whose first tests
      differ. A run is 315 to 445 million clocks (13 to 18 seconds of machine time), about 20 minutes here.
      It found three faults in the core and none in the board: `BC0F`, byte stores to the data
      cache (Gate 4), and SR.CM, which an `MTC0` to SR now clears (4D1-3.1 took a set CM for a missing
      instruction cache and then never finished clearing the data cache).
- [x] SGI's PROM reaches its prompt on the RTL (Gates 7 and 8).

### Gate 7 - PROM console

- [x] The unmodified PROM runs from power-on to the prompt on the whole board, with a disk at SCSI
      ID 1, a blank NVRAM and 8 MB of RAM. 4D1-3.0 (-009) prints `>>` after 957 million clocks (38
      seconds of machine time, about an hour here). 4D1-3.1 (-010) prints
      its System Maintenance Menu, and option 5 gives `>>` after 388 million. 4D1-2.1 (-008) prints `>>` after 957 million.
      Every power-on test says PASSED, the SCSI test names the disk, and the ID PROM and sound chip
      tests run; what they print is what `ip4sim.py` prints, character for character (3.1's timer test
      also says it set the clock when the clock starts outside 1972-1999, as the model's did). The
      sound chip is a stub (`o_snd_*`), and the PROM only writes to it.

```sh
make monitor_check PROM=<image>             # builds obj_dir_prom/monitor/disk.hex
make prom_check PROM=<image> PROM_STOP=">> " PROM_ARGS="+DISK=obj_dir_prom/monitor/disk.hex +BLOCKS=4096"
```

### Gate 8 - Monitor

- [x] `make monitor_check PROM=<image>` types `help`, `printenv` and `boot -f dksc(0,1,8)dkboot` on
      serial port 0 at 9600 baud, and the console matches `ip4sim.py`'s. The boot reads 26 blocks
      by SCSI DMA, and `tools/dkboot.S` runs from cached memory, finds its 12 KB pattern good and
      returns to the prompt. NVRAM with `bootmode=m` skips all but the first tests (about 10 minutes
      with 4D1-2.1 or 3.0; 4D1-3.1 has a menu there and is not covered).
- [x] That boot hung at first, through a fault in `dkboot.S`: it used a loaded register in the
      next instruction. The R2000 does not promise the new value there and the RTL gives
      the old one; `ip4sim.py` has no load delay, so it does not catch such code.

### Gate 9 - Board

- [x] The board image, [`sgi_iris_4d70_top`](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sgi_iris_4d70/README.md): RAM in the QMTECH core board's SDRAM, the PROM in
      block RAM, the console on the board's own USB serial port, serial port 1 on the I/O board's
      CP2102 module and the SCSI disk on its microSD module, with pins and timing constraints.
- [x] In simulation, seen only at the FPGA's pins, it runs our test PROM as `ip4sim.py` does
      (`make board_check` there).
- [x] The same with SGI's PROM (4D1-2.1 and 3.0, with the short set of power-on tests): `help`,
      `printenv` and a boot from the card (`make monitor_check` there).
- [x] It builds in Quartus with those pins and meets its timing (one seed, with random data in place
      of the PROM): 34% of the logic, 423 of 720 M9K blocks, worst setup slack 6.093 ns of 40.
- [ ] The `>>` prompt on the board: [step by step](../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sgi_iris_4d70/BOARD_RUN.md).

Gate 10's disk controller is in that image, simulated with a card model. Gates 11-14 have not started.

## Revision History

| Rev | Date | Commit | Summary |
| --- | --- | --- | --- |
| 0.1 | 2026-12-16 | `fbe3ea99` | Created (`FEAT-088`): the IP4 reference model reaches the command monitor from power-on; every power-on test but the FPU's passes; sources, hardware map and FPU findings recorded. |
| 0.2 | 2026-12-16 | `a782c4bf` | The FPU test passes, so every power-on test does: the R2010 model gains IEEE infinities in hardware, Invalid for an out-of-range `cvt.w` with the V trap on, and the last-result latch that sends some conversions to software ([FPU test](doc/prom_analysis.md#fpu-test)). |
| 0.3 | 2026-12-16 | `e0e0275b` | The WD33C93 SCSI controller and disk and CD-ROM targets (`tools/scsi.py`) behind the IP4 DMA: the SCSI tests find a disk, and `boot -f dksc(0,1,8)` loads a program from an SGI volume header (`tools/mkvh.py`, `tools/dkboot.S`). The shared R3000 core now applies cache isolation to kseg1 too. |
| 0.4 | 2026-12-16 | `bb554ef5` | NVRAM decoded: field layout, valid flag, checksum and `bootmode` values ([NVRAM](doc/prom_analysis.md#nvram)); new `tools/mknvram.py` builds and decodes images, and with `bootmode=c` the PROM boots the disk by itself. |
| 0.5 | 2026-12-17 | `67e1bef5` | The console selection rule traced: what each `console` letter enables and the fallback to serial port 0 when the graphics do not come up ([NVRAM](doc/prom_analysis.md#nvram)); `ip4sim.py` reports the text sent on the other serial channels. |
| 0.6 | 2026-12-17 | `9e808dc6` | The ID PROM and SYSTEM ID PROM traced: the SYSTEM ID PROM is 256 bits read one per access at `0x1F80_0001` after a write restarts it; the PROM ORs them into an uncleared buffer. `ip4sim.py` models it and takes `--idprom` and `--sysid` images ([ID PROMs](doc/prom_analysis.md#id-proms)). |
| 0.7 | 2026-12-17 | `6a6cf2f7` | Rev -008 (4D1-2.1, November 1987) identified and run: every power-on test passes and the monitor answers; what 3.0 added and the routines shared with it ([revisions](doc/prom_analysis.md#other-revisions)). |
| 0.8 | 2026-12-17 | `fa0e7bdb` | Rev -010 (4D1-3.1, December 1988) run: all ten power-on tests pass after a fix to the parity register's value when clear, and the PROM shows its System Maintenance Menu, from which option 5 gives the monitor; 3.1's new NVRAM fields and commands ([revisions](doc/prom_analysis.md#other-revisions)). |
| 0.9 | 2026-12-17 | `ba9beee9` | Rev -010's Run Diagnostics tried: it loads `sash` from `bootfile` and passes it the root partition's `/stand/ide`. The DS1215 model now keeps the time the PROM writes (it went back to host time, year 2026, which the PROMs reject); new `--rtc` ([revisions](doc/prom_analysis.md#other-revisions)). |
| 0.10 | 2026-12-17 | `4ae623f3` | Rev -010's Recover System tried: it looks for a tape drive in the inventory, else asks for a network host and boots `sash.IP4` from `bootp()HOST:/dev/tape` with `--m initstate=3`; with no Ethernet board it reports that it can't load and returns to the menu ([revisions](doc/prom_analysis.md#other-revisions)). |
| 0.30 | 2026-12-24 | `8f9475d7` | Gate 4: the trace also matches on SGI's PROM, 4D1-3.0 and 2.1, with the short set of power-on tests, the monitor and a disk boot. |
| 0.37 | 2026-12-25 | `b1015bb8` | Gate 5: core and model agree on NaNs, invalid operations and MOV; `make trace_check` now covers them and found `BUG-104` in `mips32_1`, fixed. SGI's three PROMs pass again, traced past their FPU test. |
| 0.36 | 2026-12-25 | `09591f7d` | Gate 5: the operands on which the core's FPU and the model differ, listed and checked against MIPS and IDT documents ([table](doc/prom_analysis.md#where-core-and-model-differ)). No code changed. |
| 0.35 | 2026-12-24 | `d41117e6` | Gate 4: 4D1-2.1 matches the model with every power-on test, so all three PROMs do. |
| 0.34 | 2026-12-24 | `ac8190e3` | Gate 4: 4D1-3.0 matches the model with every power-on test, up to its prompt. |
| 0.33 | 2026-12-24 | `a8b07eb1` | Gate 4: 4D1-3.1 matches the model with every power-on test. The board sets `r3000_caches`' new `ISOLATE_UNCACHED` to 1, its behaviour until now. |
| 0.32 | 2026-12-24 | `cdc55b75` | Gate 4: the short sessions of 4D1-3.0 and 2.1 match the model on the core of `e8f70ccc` as well. |
| 0.31 | 2026-12-24 | `8e25fac7` | Every check passes on the core of `e8f70ccc` (`trace_check` with 24 random programs). Model: a 1 written to SR.PE clears it, found by tracing the PROM's cache test. `trace_random.py` writes PE and keeps linking branches out of load delay slots. |
| 0.29 | 2026-12-24 | `a0c9cb7a` | Gate 4: the core's trace matches `ip4sim.py` on the test PROM and 24 random programs (`make trace_check`), after two fixes in `mips32_1` (`BUG-102`, `BUG-103`) and several in the model. `make lio_check`, failing since 0.21, passes again. SGI's PROM has not been run since. |
| 0.11 | 2026-12-21 | `edd7011` | Gate 3's choices recorded (`mips32_1` in its R3000A mode, QMTECH EP4CGX150). The core gains bus errors and R3000 caches with isolate, swap and parity status, simulated with a directed program; the PROM has not run on it. |
| 0.12 | 2026-12-22 | `0ce9f4d` | Gate 5 started: the core's FPA has the R2010's last-result latch (`FPA_R2010`), checked against `ip4sim.py` on random programs. |
| 0.28 | 2026-12-22 | `cef4784` | Gate 9: SGI's PROM reaches its prompt and boots from the card on the simulated board image, which meets timing in Quartus with real pins. |
| 0.27 | 2026-12-22 | `73540f5` | Gate 3: three placement seeds each meet 25 MHz with at least 6.5 ns to spare (29.90 MHz at worst). |
| 0.26 | 2026-12-22 | `c6299e3` | Gate 9 started: the QMTECH EP4CGX150 board image, with RAM in SDRAM and the SCSI disk on a microSD card; simulated from its pins, not yet built in Quartus. |
| 0.25 | 2026-12-22 | `046b46b` | Gate 3 closed: the whole system fits the EP4CGX150 (33% of the logic, 23% of the M9K blocks) and meets 25 MHz in Quartus, with virtual pins. |
| 0.24 | 2026-12-22 | `e1eb3c2` | Gate 3: Quartus 18.0 synthesizes the whole system: 53,338 logic elements. `make quartus_fit` has a real clock pin and allows the FPU its 25 clocks. Before placement the estimate was 18.6 MHz; the slowest paths are shortened, not yet timed again. |
| 0.23 | 2026-12-22 | `76957a7` | Gates 7 and 8: SGI's PROM (all three versions) runs from power-on to the prompt on the RTL with a SCSI disk, and the monitor's `help`, `printenv` and a boot from disk match `ip4sim.py` (`make monitor_check`). `dkboot.S` no longer uses a loaded register in the load's delay slot. |
| 0.22 | 2026-12-22 | `82dd8e9` | SGI's own PROM runs on the RTL through its cache, TLB and FPU tests, up to SCSI, in all three versions (`make prom_check`). The core gained `BC0F`/`BC0T`, an R2000 setting for byte stores to the data cache, and an SR.CM that `MTC0` writes. |
| 0.21 | 2026-12-22 | `e4eab2a` | A VME write that nothing answers raises CPU interrupt 5 with its address, where it took a bus error exception, in the RTL and in `ip4sim.py`; OP3 of DUARTs 1 and 2 feeds their IP5 and IP6; `ip4sim.py` drives the DUARTs' interrupts. `make top_check` covers all three. |
| 0.20 | 2026-12-22 | `982e26d` | Gate 6: the test PROM also takes interrupts and TLB exceptions, sets and reads the clock, and does FPU arithmetic, all as `ip4sim.py` does (`make top_check`). |
| 0.19 | 2026-12-22 | `ec460c4` | Gate 6: the system top level (`hdl/sgi_iris_4d70.sv`) with the CPU bus, the local bus and a sound stub; it lints, and runs our own test PROM as `ip4sim.py` does (`make top_check`). |
| 0.18 | 2026-12-22 | `0b173d0` | Gate 6: a VME stub in RTL (`hdl/ip4_vme.sv`): slave windows onto the board's RAM, the mailbox and bus errors, checked against `ip4sim.py` with `make vme_check`. |
| 0.17 | 2026-12-22 | `f92f816` | Gate 6: the SCSI DMA registers, the WD33C93 and its disks in RTL (`hdl/ip4_scsi.sv`), checked against `ip4sim.py` with `make scsi_check`. |
| 0.16 | 2026-12-22 | `09bb09d` | Gate 6: the memory controller with byte parity in RTL (`hdl/ip4_mem.sv`), checked against `ip4sim.py` with `make mem_check`. |
| 0.15 | 2026-12-21 | `94be114` | Gate 6: the NVRAM and its DS1215 clock in RTL (`hdl/ip4_nvram.sv`), checked against `ip4sim.py` with `make nvram_check`. |
| 0.14 | 2026-12-21 | `6ca6e0c` | Gate 6: the local I/O registers and the CPU interrupt lines in RTL (`hdl/ip4_lio.sv`), checked against `ip4sim.py` with `make lio_check`. |
| 0.13 | 2026-12-22 | `776c90e` | Gate 6 started: RTL for the SCN2681 serial chip and the 8254 timer, each with its own bench; the rest of the board listed. |
