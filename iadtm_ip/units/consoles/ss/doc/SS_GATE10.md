# Saturn Gate 10: CD block and discs from the SD card

`FEAT-082`, Gate 10 of [`SS_GATES.md`](SS_GATES.md#gate-10). Author: Kyle D. Gilsdorf.
**Status (2027-01-02): steps 1-6 done in simulation, and the disc check of step 7. Steps 5 and 6 met timing in a trial build. The US BIOS's CD player reads an audio disc's contents, and the BIOS starts our boot disc and NiGHTS, whose program runs; no game has shown a picture of its own yet, and nothing has run on a board. Decision A is made: the formats are in [`SS_CD_COMMANDS.md`](SS_CD_COMMANDS.md).**

Before this gate [`ss_cdblock`](../hdl/ss_cdblock.sv) answered as a drive without a disc (it still does with `FIRMWARE = 0`, for benches
without a processor). This gate puts our own CD block behind it:
firmware on `mips32_1` (decisions D2 and D4 of [`SS_SCOPE.md`](SS_SCOPE.md#3-decisions)), with sector movement, the
data port and CD audio in RTL.

## Sources

| Source | Gives | Doesn't give |
| --- | --- | --- |
| Sega's *Saturn CD Communication Interface, External Specifications* (ST-38-R1, 60 pages) | The registers and their access; the drive's states and what changes them; play ranges, repeat and a full buffer; the 24 selectors with their filters, partitions and connectors; the sector formats; what each kind of reset clears | How a command and its parameters are packed into CR1-CR4, and the registers' addresses |
| Sega's *CD Communication Interface User's Manual* (ST-162, 91 pages; also in the *Programmer's Guide* at infochunk.com, `segahtml_en/prgg/sysg/cdif`) | The later version of the same: every function with its parameters, results and errors; more HIRQ bits | The same |
| Sega's *Disc Format Standard Specifications* (ST-040) | The disc's layout for the images and our test disc | |
| The user's BIOS, run on our console | Which commands it sends, in what order, and when it goes on | What the fields of a command mean, except where two runs differ in one known value |

Manuals are read, never copied into the repository. No emulator or SDK source ([the evidence rule](SS_GATES.md#evidence)).

## Decision A: where the packing of CR1-CR4 comes from

**Decided (the user, 2026-12-27): way 1.** The CD routines were read the same day and the formats written down in
[`SS_CD_COMMANDS.md`](SS_CD_COMMANDS.md).

ST-38 and ST-162 describe Sega's C functions, which pack the commands themselves. Three ways to the packing:

1. **Read the CD routines in the user's BIOS** (proposed). They write and read CR1-CR4 for the functions the manuals
   describe, so the two together give each format. This widens the evidence rule, which today lets the BIOS be run
   but not read. Only what the formats are would be written down, never the BIOS's code.
2. **Watch the BIOS run** and change one value at a time (the disc's TOC, a track's start). The rule allows it now. It is
   slower and covers only the commands the BIOS uses; games use more.
3. **Measure on a console** with `sw/cdb_probe`. The user's Saturn doesn't power on.

The no-disc answers of today came from an SDK's register map and an emulator (Gate 3's decisions L and M). Whatever is
chosen here also replaces those.

## The steps

Each step ends with its own bench passing, the earlier ones still passing, and the docs updated.

| Step | Contents | Check | Needs A |
| --- | --- | --- | --- |
| 1 | `sw/ss_disc_image.py`: a CUE/BIN becomes a raw image with a TOC header, placed on the card behind the BIOS and backup RAM; our own test disc (a data track with an ISO 9660 tree, an audio track) | The image read back equals the source, sector for sector; tracks, indexes and frame addresses checked against hand-made cases | |
| 2 | The disc reader (as `tg16_sd_disc`) sharing the card with the loader and the save writer; the 512 KB sector buffer in the DDR3; sectors at 1x and 2x speed | A bench reads the test disc through a modelled card at both paces, with a save written meanwhile | |
| 3 | The CD block's logic in C, built for the host first: the drive's states, play ranges and repeat, the 24 selectors, partitions, TOC and sessions. A reference model of our own in `sw/tools`, from the manuals | The C code against the model on hand-made cases and random command sequences, on the host | |
| 4 | `mips32_1` with its memory and the RTL that moves sectors; step 3's firmware on it; CD audio to the SCSP's EXTS | Step 3's sequences on the RTL; the test disc's audio track sample for sample | |
| 5 | The host interface: HIRQ and its mask, CR1-CR4, the data port, SCU DMA from it | `ss_cdblock_tb` with a directed check for every command | Yes |
| 6 | The file commands (directories, file information, reading a file) | The test disc's files compared byte for byte, `make disc_check` | Yes |
| 7 | The disc check, and the BIOS with a disc; its CD player with an audio-only image (D5). Fit checkpoint 4 | The BIOS starts the test disc and a disc of the user's in simulation; timing met | Yes |

### Step 1: disc images

**Done (2026-12-27).** `ss_disc_image.py GAME.cue OUT.img` writes the TurboDuo's layout with the Saturn's header, so that
one reader serves both, and adds a table of every index for the subcode. It takes raw 2352-byte tracks and 2048-byte
data tracks, for which it makes the sync, header, EDC and ECC. `ss_test_disc.py` generates the test disc: an ISO 9660
volume with 47 files, an audio track that counts, and one with a sine.

`make disc_test`: 519 checks, 0 failures. The error codes are checked by polynomial division and by both syndromes of
every P and Q word, the volume through a second reader. On 2026-12-27, 1,350 Mode 1 sectors taken at random from six of the user's
TurboDuo discs equalled ours, byte for byte. Not tried yet: a Saturn disc's CUE/BIN, and placing the image on the card
behind the BIOS (step 2).

### Step 2: the disc reader and the sector buffer

**The shared card, done (2026-12-27).** [`ss_qk7_card`](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/hdl/ss_qk7_card.sv)
lets three modules take turns on the one card: the loader, backup RAM's writer and the disc reader (`tg16_sd_disc`). The
disc reader stops between two sectors before another gets the pins, and a sector asked for meanwhile is read afterwards.
The disc starts at the block after the image; `make sd_card DISC=<image>` puts it there.

`make card_sim` (the board's `ss/Makefile`): 100 checks on a modelled SDHC card and as many on an SDSC card. Sectors in order
and at random equal the test disc's while saves are written; SW2 falls inside a sector, with a save waiting and without; after a start
over JTAG the disc is read and nothing is saved. The pins change hands only when the disc
reader has left the card. Eight planted faults are all caught (one was missed until SW2 without a save was added).

A sector took at most 2.9 ms on the modelled card; 2x speed allows 6.67 ms. A save takes 42 ms, about six sectors at 2x,
which the sector buffer must cover. (The bench saves much sooner after a write than the board's 0.6 s, so there a
sector waited up to 129 ms for several saves in a row.) A real card's own delays come on top and are not measured yet.

**The sector buffer, done (2026-12-27).** [`ss_qk7_cdbuf`](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/hdl/ss_qk7_cdbuf.sv)
has 256 slots of 2,560 bytes in the DDR3 from 0260_0000h: the CD block's 200 sectors and those read ahead. The firmware
owns the slots and says which sector goes where, so a sector is written once and never copied.

- Up to 16 sectors are asked for ahead. They are read when the card is free and handed over at the drive's pace, one
  every 588 samples (763,224 clocks) at 1x and half that at 2x. A sector that isn't there at its tick waits for the next.
- Two channels read the slots as 32-bit words: one for the data port, one for CD audio.
- A sector the card failed on is marked, and the card is asked again before the next one. The card's CRC is not checked,
  so data that arrive damaged are not noticed.
- [`qk7_axi_merge`](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/hdl/qk7_axi_merge.sv) puts it on the memory port of the
  sound RAM, which goes first.

`make cdbuf_sim`: 382 checks on each of the two card types, with the board's memory port, the timed DDR3 model and two other
masters asking without pause. 44 sectors at 2x with two saves meanwhile and 16 at 1x come exactly a period apart, none late;
with 12 read ahead at the start, never fewer than 6 were left. A whole sector leaves a channel in at most about 1,400 clocks (96 MB/s).
Thirteen planted faults are all caught; three were missed at first, and the bench got a check for each. The bench found one fault of the design: the zeros after a failed read overran the DDR3 writer, and every
later sector was marked bad.

Alone, for the XC7K160T, the two take 868 LUTs, 395 registers and no block RAM (synthesis only).

Both are in the board's image since step 4. The console writes sectors into the buffer since step 5.

### Step 3: the CD block's logic

**Done on the host (2026-12-27).** [`sw/cdblock/cdb.c`](../sw/cdblock/cdb.c) has a function for each of the manuals' (its
interface is [`cdb.h`](../sw/cdblock/cdb.h)), without the packing in CR1-CR4 (step 5 added it) and the file commands (step 6 did). It
reaches the hardware through five calls that match step 2's sector buffer. A copied sector shares its slot, so no sector is
ever copied in the DDR3. It runs on `mips32_1` since step 4.

The model [`sw/tools/cdb_ref.py`](../sw/tools/cdb_ref.py) is written from the manuals with plain lists, without slots or
reading ahead. Both have the same author, so a rule misread the same way twice would not show; the cases by hand state what
the manuals say.

`make cdblock_test` (about a minute) compares every answer and the whole visible state after every command:

- 13 cases by hand, 141 checks (286 since step 5, which gives the same commands through CR1-CR4 too): the lid and no disc, TOC, play ranges, repeat, positions and their exceptions, audio, standby, a
  full buffer, retries, filters, the buffer commands, soft reset, scan.
- 2,000 random sequences, 3.1 million commands on three made-up discs; also 3,000 others. Every drive state and every
  interrupt cause used here comes up. After each command the slots are counted: each is held as often as it is used.
- 30 planted faults are all caught; one was missed until the case by hand for it was added.

The random runs found one fault that the C and the model shared: a put that reserved the last room while the drive was
playing let one more sector in. The drive now pauses with BFUL and reads that sector again when there is room.

**Ours, where the manuals leave it open** (marked VERIFY in `cdb.c`, for a console):

- One transfer at a time; a second is answered WAIT. (A put or a copy without room is answered WAIT too, by the manual; until
  step 5 ours gave an error for it.)
- A sector deleted while it is being transferred keeps its room until the transfer ends.
- A new connection to a filter's input ends the old one.
- A soft reset pauses a drive that is playing, seeking or scanning.
- PSEC and PFRAME in the TOC are 0. Sectors written with 2,336 bytes count as mode 2.
- Not from the manuals: a seek takes 10 subcode periods, and a scan moves 12 frames a period.

**Not in it yet:** the mode 2 subheader option and the ECC count of the initialise command are kept or ignored without
effect, and the R-W subcode is not read. Scan makes no sound.

### Step 4: the processor

**Done in simulation (2026-12-27).** [`ss_qk7_cdcpu`](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/hdl/ss_qk7_cdcpu.sv) is a `mips32_1` (without FPU)
with 32 KB of block RAM, the registers through which it works the sector buffer, and the CD audio. The firmware
[`sw/cdblock/fw.c`](../sw/cdblock/fw.c) puts step 3's logic on them:

- It finds the disc from its image's header and index table. There is no lid to see, so a card that is gone for 2 s counts
  as an open lid, and one that comes back as a closed one.
- It is one loop without interrupts: sectors delivered, audio sectors done, the drive's period, the second.
- 15,160 bytes of program and 6,948 of data. It is in the bitstream as `ss_qk7_cdfw_pkg.sv`, generated by `make cdb_fw`;
  `make cdb_fw_check` compares that file with its source.
- CD audio goes to the SCSP one sample for each of the SCSP's own. After a silence the first sector waits half a sector, so
  that the next may come that late without a gap.

It is all in the board's image, on the sound RAM's memory port. `ss` has an input for the CD audio in place of its unused
sector ports. `make read` prints the drive's status.

`make cdfw_sim`:

- The firmware with its commands typed in by the bench, on the real sector buffer and our test disc: 105 checks, the same
  again with a jittering memory. Every sector in the buffer has the disc's CRC, at 1x and 2x; none was late. All 176,400 audio samples of
  track 2 equal the disc's. Bad sectors, a full buffer and a changed card are in it.
- Step 3's 141 checks by hand and 12 random sequences, the C code compiled for the simulated processor.
- 17 planted faults: 16 are caught, five of them only after the checks were made sharper. The last one takes away the clock a load waits behind a
  store; this processor never needs it, not even with the two instructions back to back.

`make top_sim`: after seven starts with SW2 the processor in the whole image has found the disc behind the image; without
one it says so.

Trial build for the XC7K160T (Vivado 2024.2): timing met, setup 0.870 ns, hold 0.052 ns; 74,286 LUTs, 38,570 registers, 283
block RAMs, 42 DSPs. The processor takes about 8,400 LUTs and 8 block RAMs of that. The first build missed by 0.78 ns, from the processor's
address translation to its multiplier; `ADDRESS_PIPE = 1` cuts that path, at a clock more for each load and store. The checks above
were run again with it, all but the planted faults.

**Not covered:** the bench drives the audio from a sample clock of its own; that the SCSP plays what arrives at its
input was checked in Gate 7 with random samples. A real card's delays, and a Saturn disc, are still to be tried.

### Step 5: the host interface

**Done in simulation (2026-12-29); not built in Vivado, not run with a BIOS or on a board.** The console's commands reach the firmware:

- [`ss_cdblock`](../hdl/ss_cdblock.sv) (`FIRMWARE = 1`) has the registers. A write of CR4 hands CR1-CR4 to the firmware; its response, CMOK
  and the command's interrupt causes come back in one clock. A periodic report never overwrites a response that the host has not read.
- [`cdb_cr.h`](../sw/cdblock/cdb_cr.h) makes step 3's calls of CR1-CR4, after [`SS_CD_COMMANDS.md`](SS_CD_COMMANDS.md).
- [`ss_qk7_cdxfer`](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/hdl/ss_qk7_cdxfer.sv) moves the data between the port and the sector
  buffer, from a list of up to 256 pieces, without the firmware's help. The TOC and the subcode go the same way, through a slot
  of the firmware's own. The CPU and the SCU's DMA read the port; only the CPU writes it, since the SCU's DMA does not write to the A-bus.
- The firmware is 18,532 bytes of program and 7,356 of data, of its 32 KB.

Checks:

| Command | Result |
| --- | --- |
| `ss_cdblock_tb` (in `make verilator_all`) | The registers with a firmware played by the bench: commands, reports, causes, the port as words and longwords, waiting at both ends; and the drive without a disc as before. All 13 planted faults are caught, two of them only after the bench was sharpened |
| `make cdblock_test` | Every command also through CR1-CR4, against the model: 286 checks by hand; 2,000 random sequences, 6.1 million commands |
| `make cdfw_sim` | The plan's directed check for every command, on the simulated processor, given and read over the host's bus: 707 checks (step 4's 105 and 602 new ones), the same with a jittering memory. The slowest response took 44,439 clocks, 0.8 ms, for a play command that uses the sectors already read ahead. Step 3's 286 checks and 12 random sequences with the C code compiled for the simulated processor |
| `make cdbuf_sim` | Step 2's checks with whole slots written by a third party meanwhile, and read back: 943 checks on an SDHC card and 939 on an SDSC card; still no sector late |
| `make top_sim` | An SH-2 program, [`cd.S`](../sw/cpu/cd.S), in the whole image: the status, the TOC, four sectors played and fetched by the SCU's DMA, a sector put by the CPU and got back |

`make save_sim`, `card_sim`, `sim` and `ss_devregs` still pass. Ten faults planted in `ss_qk7_cdxfer`: eight are caught. One of the others can't
occur, since every sector form ends on a whole beat; the other, starting before the last write has ended, needs a processor faster than this one.
Five planted in the writes of `ss_qk7_cdbuf`: four are caught, the fifth changes nothing, since the card's writer waits for no answer then.

**The plan's check was `ss_cdblock_tb` for every command.** That bench has no processor, so it checks the registers; the check for every
command is in `cdfw_sim`, where the real firmware answers.

**Ours, where the manuals and the BIOS's formats leave it open** (VERIFY):

- Status bit 6 says that a transfer waits to be ended. WAIT is the status with bit 7, bits 4-6 zero, and the report.
- Command 20 (subcode) has the TOC's form: 5 words for Q; R-W are never there, so WAIT.
- Command 06 counts the words of the transfer, not reads past its end, which give FFFFh.
- The hardware information is what the no-disc drive gave.

**Not in it yet:** the file commands (70-74) came with step 6. The MPEG card's (90-99, E2) are answered REJECT; the disc check (E0, E1)
came with step 7. An opened tray stays BUSY until the card is
taken out, as there is no lid.

### Step 6: the file commands

**Done in simulation (2026-12-29); not built in Vivado, not run with a BIOS, a Saturn disc or a board.** `cdb.c` has the manual's six
functions (ST-162, 6 and 8.2.8), commands 70-75. The CD block reads the disc's ISO 9660 directories itself:

- **Directory.** Command 70 goes to the root, through the volume descriptor at FAD 166, or to a directory whose information is held. Its records
  are read as they come from the disc and take no room in the buffer. The CD block holds the information of the directory, its parent and 254 more
  files; 71 holds those from another one on. 72 says which are held and 73 gives them, 12 bytes a file: frame address, size, interleave,
  file number, attributes. CD-ROM XA's entries are understood.
- **File.** Command 74 connects the drive to the filter it names, that to the partition of the same number, and reads the file from any of its
  sectors on. A full buffer pauses it, as in play.
- EFLS comes at the end, however it ends; 75 stops either. The play range is the whole disc afterwards.
- The firmware is now 30,120 bytes of its 32 KB (2 KB of them kept for the stack). It fits since it is compiled as one
  program (`-fwhole-program`), which took 2.5 KB off.
- "Get and delete" of many sectors was slow: 25 ms for 147 of them, 1.4 ms now.

| Command | Result |
| --- | --- |
| `make cdblock_test` | 508 checks by hand (222 of them new) and 2,000 random sequences, 6.1 million commands, now with file commands among them, on made-up discs: 560 files in a directory, exactly 254, interleaved files, damaged directories and ones beyond the disc, no volume, audio only. 28 planted faults are all caught, six of them only after new checks by hand or a longer random run |
| `make disc_check` (the board's `ss/Makefile`; part of `cdfw_sim`) | The plan's check: all 47 files of the test disc read with command 74 on the simulated processor and fetched over the host's bus, byte for byte as `ss_test_disc.py` wrote them; the three directories' information; a file through a full buffer, stopped, and from its 11th sector. 918 checks, the same with a jittering memory |
| `make cdfw_sim` | 1,619 checks without and with memory jitter, 707 before; and the host tests' commands on the simulated processor: the 508 checks by hand and 36,640 random commands |
| `make top_sim` | The SH-2 program `cd.S` goes on to the root directory, asks for a file's information, and reads the file with the SCU's DMA, in the whole image |

**Ours, where the manual leaves it open** (VERIFY):

- A file command while another is at work, or without a disc, is answered WAIT; so is a question for files while a directory is read.
- A drive command (play, seek, scan, initialise) ends a file command, with EFLS.
- An offset at or beyond the file's end is REJECT; an empty file ends at once. Asking for all files when none are held is REJECT.
- The filter keeps its settings afterwards: the range, and for a file its file number. PEND does not come at a file's end.
- A read error that ends the drive's retries ends the file command, with EFLS and the status ERROR.

**Not covered:** a real Saturn disc; its CUE/BIN is still to be tried (step 7).

### Step 7: the disc check and the BIOS

**In progress (2027-01-01).** The disc check is done in simulation; no BIOS has started a disc with it yet.

- **Disc check.** Command E0 reads the disc's first data sector (FAD 150); E1 then answers 4, a Saturn disc, if the sector begins with
  the name that Sega's header has there, else 0 for none. It compares nothing else. The firmware is now 30,400 bytes of its 32 KB.
- **Our boot disc.** `make boot_disc CODES=<track>` makes a disc with a Saturn header that starts
  [`disc_boot.S`](../sw/cpu/disc_boot.S): it checks its own 100,000 bytes, starts the slave through the SMPC and exchanges 16 messages with
  it. Sega's security and area codes, which every disc needs, are copied from a disc of yours when it is made; they are not stored here.
- **A BIOS with a disc.** `make bios_disc SS_BIOS=<bios> DISC=<image>` runs your BIOS on the whole image with fast stand-ins for the
  card and the DDR3 ([`ss_qk7_bios_tb`](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/hvl/ss_qk7_bios_tb.sv)). It writes each new CD command, pictures and the sound. A frame takes several
  seconds or more, so a start takes hours.

| Command | Result |
| --- | --- |
| `make cdblock_test` | 638 checks by hand, 130 of them new, and 2,000 random sequences, 6.1 million commands. 18 planted faults in the disc check are all caught |
| `make cdfw_sim` | 1,664 checks over the host's bus, the same with a jittering memory. The host tests' random commands on the simulated processor pass too |
| `make top_sim`, `SS_TEST=cd` | New: our test program plays six sectors of the test disc's counting audio track through the SCSP. All 3,528 samples come out right, in order, none lost or doubled |
| `make bios_disc` | The US BIOS (1.01a) with an audio-only disc made from a game's CD-DA tracks: with A held it opens its CD player and shows the disc's 4 tracks and 00:49, its right length. None of its commands so far was refused. Play starts the disc and the drive moves on through the track, but **nothing is heard**. Without A, with our boot disc or with none, the start-up animation begins; whether the BIOS then starts the disc is still to be seen |

**Found and fixed: the black start (2027-01-01).** The BIOS works its animation out rightly, but the SCU's DMA never brought VDP1 its command
table. It starts a transfer of 368 KB, and some three frames later two more, one right after the other. Ours took eight frames for the first.
It ignored what the BIOS then wrote to its registers, as Sega forbids that during a transfer, kept only "start again", and made the first
transfer over and over. Now the SH-2s are held until the DMA has ended, and it is four times as fast
([SS_GATE4.md](SS_GATE4.md#after-the-gate-the-sh-2s-held-during-a-dma)). The animation's shards are on the screen from frame 120 on.

**Still open: no sound in the CD player.** The disc's sound reaches the SCSP (peak 8,822 while it plays) and the master volume is at its full 15.
But by then the BIOS's sound driver has taken the CD off the direct path (EFSDL 0 in slots 16 and 17) and loaded another program into the
SCSP's DSP, which is off here, since its instruction layout is ours ([SS_GATE7.md](SS_GATE7.md)). So the CD's sound goes through that program.

Trial builds for the XC7K160T, all with timing met:

| With | Setup | Hold | LUTs | Registers | Block RAMs | DSPs |
| --- | --- | --- | --- | --- | --- | --- |
| Steps 5 and 6 | 0.407 ns | 0.050 ns | 74,712 | 38,953 | 283.5 | 42 |
| Step 7's firmware, Gate 12's cartridges | 0.352 ns | 0.050 ns | 74,794 | 39,074 | 283.5 | 42 |
| Those, and Gate 13's SH-2 clocks and write buffer | 0.151 ns | 0.053 ns | 75,146 | 39,206 | 283.5 | 42 |
| Those, the cache's new data RAMs (CHANGELOG 9.54) and the DMA's hold | 0.057 ns | 0.050 ns | 75,463 | 39,203 | 283.5 | 42 |
| The same at CHANGELOG 9.76 (data port, session start, the SH-2s' signals) | 0.089 ns | 0.051 ns | 75,497 | 39,203 | 283.5 | 42 |
| Those, and the slave's blanking interrupts (CHANGELOG 9.77) | 0.651 ns | 0.030 ns | 75,479 | 39,207 | 283.5 | 42 |

The setup slack moves by more than half a nanosecond between builds that are almost the same (the last two rows), so one build's
figure says little about how much room is left. A larger addition may still need work on the longest paths.

**The BIOS refused our disc (2027-01-01).** With our disc in, the US BIOS shows its animation and logo, passes
the disc check (`E1` answers 4), plays and takes the first 16 sectors, and then opened its CD player instead
of starting the disc. Its `06` after those sectors was answered with 0 words: it had read none of them
from our data port. The BIOS's CD routines give a program `0x25818000` as the port's address; ours
answered at `0x2589xxxx` only, and read H'FFFF there. `ss_cdblock` now answers at both. `ss_cdblock_tb`
reads and writes runs of words through the two at random, and `cd.S` reads the contents and a file's entry at the new
one; with the old decoding the bench fails.

**It then read the wrong sectors (2027-01-01).** With the port right, all 16 sectors arrived and the BIOS still opened its
CD player, with our disc and with a game's. It had asked for FAD 300 instead of 150. It asks `03` for the last session's start and adds 150
itself; our answer had the 150 in it. The start is now counted from FAD 150, so 0 for the first session. Our tests had the
same mistake, so they could not find it. With a game's disc in its CD player the BIOS now plays from FAD 150 and puts the disc's header at
`0x06002000`. The lead-out in the answer to `03 00` is still an FAD (VERIFY: the BIOS uses only the number of sessions).
The BIOS bench's `+CDT=1` prints how the SH-2 reads each transfer.

**The BIOS starts a disc (2027-01-02, in simulation).** With our boot disc in, the US BIOS loads the first file, shows the licence
screen (the disc's own code draws it) and runs our program, which finds its file whole. Two faults came out there. The SH-2s' signals were swapped in `ss`:
a write to `0x21000000` is for the slave and one to `0x21800000` for the master (Sega's ST-202), and ours did the opposite, as did our test programs.
And our program's handler for the slave restored R0 in the delay slot of `RTE`, where R15 has already moved on, so the
slave went back to address 0. Both are corrected, and the
disc runs to its end: started with "Start Application", its program passes all its checks at frame 553 and the screen is green.
NiGHTS, started with the CD player's "Start Application" (hold A at the start, press A at frame
345), comes to the same licence screen and goes on reading its files.

**The slave's interrupts from outside.** Sega's developer note STN-28 (2.3) gives the slave two: H-blank IN (level 2, vector H'41) and V-blank IN
(level 6, vector H'43), each for as long as the blank lasts. Our slave had neither; `ss` gives it both now. [`slblank.S`](../sw/cpu/slblank.S)
counts 224 H-blanks between V-blanks with them (`SS_TEST=slblank` in `make top_sim`).

**The BIOS's first start (2027-01-02, in simulation).** Without `+CLOCK=1` the US BIOS asks for the language and the date, as a console does
that was without its battery, and then formats the backup RAM (frame 528, all 32 KB). On the clock screen A and Start do nothing while
a number is selected: Right goes from field to field and on to Exit. `+BKOUT=` saves the formatted memory and `+BKIN=` gives it to a later run:
a game that wants to save stops with the BIOS's message about the system memory without it.
**Three games so far (2027-01-02, in simulation),** each with the formatted backup RAM, started with "Start Application":

| Game | BIOS | What it shows |
| --- | --- | --- |
| NiGHTS | US | Makes its save file (frame 790), then plays its logo's video from the disc, "SONIC TEAM PRESENTS" (frames 890 to 1160), and fades it out |
| Radiant Silvergun | Japanese, area Japan | Makes its save file (frame 654), then its maker's logo in 704 dots, interlaced (from frame 885) |
| Panzer Dragoon II Zwei | US | "SEGA PRESENTS" (frame 550); makes its save file (frame 674), then gives control back to the BIOS, and the console does not start again. Open |

With the backup RAM blank, NiGHTS and Panzer Dragoon II Zwei stop at a message that the system memory is not ready. The BIOS bench's
`+JUMPS=` writes down where the master SH-2's program goes, for such questions.

**The start-up sound needs the SCSP's DSP.** The BIOS bench's `+SND=1` prints every key-on. The note at the
animation's start (frame 109, slot 0) has DISDL 0 and IMXL 7: all of it goes to the DSP, which is off here
(Gate 7, decision 1), so the run is silent, as the CD player is. Not explained: on the ZedBoard, also with the DSP
off, the user heard a start-up chime on 2026-12-26.

**Still open:** our disc's program to its end with the corrected signals, a game beyond its licence screen, the BIOS's CD player heard with the audio-only disc
(D5), and the final trial build.
