# Saturn Gate 9: SMPC peripherals and backup RAM

`FEAT-082`, Gate 9 of [`SS_GATES.md`](SS_GATES.md#gate-9-smpc-peripherals-and-backup-ram).
Author: Kyle D. Gilsdorf.
**Status: the pad part's plan and its two decisions are confirmed (2026-12-23). It is taken
before Gates 7 and 8, at the user's request. Steps 1 (INTBACK's peripheral data) and 2 (the BIOS with a pad) pass in simulation. Step 3, the
board, passes too (2026-12-23): every Saturn button reads right from a USB controller in JC, and
the US BIOS goes on past its language screen at a press. Open: the VERIFY items below, a second
controller on port 2 on the board, and the port pins. Backup RAM on the SD card passes in simulation (2026-12-27);
its board run is open.**

Today the SMPC answers INTBACK with its status (OREG0-15) only, and the ZedBoard has no pad.
This part of Gate 9 gives INTBACK the peripheral data of two standard pads, and puts the
ZedBoard's USB controllers on them. The reset button's NMI and the RTC through INTBACK came
with Gate 3. Backup RAM on the SD card and the SMPC's direct-mode port pins are the gate's
later parts, planned when they start.

Sources:
- **Sega's SMPC User's Manual (1997)**, the HTML copy at infochunk.com
  (`segahtml_en/hard/smpc`): section 2.4 (INTBACK, its IREGs, OREGs and SR), 3.1 (SMPC
  control mode: figures 3.6-3.18, tables 3.2-3.8), 3.2 (the standard formats: table 3.10, the
  digital device). Sega's copyright: read there, never copied into the repository.
- **The BIOS:** the user's dump, for what it asks of INTBACK (step 2).
- **No emulator or SDK source** ([the evidence rule](SS_GATES.md#what-counts-as-evidence)).

## Decisions

Confirmed by the user on 2026-12-23.

1. **The USB controller maps as on the Mega Drive and 32X:** Y = A, B = B, A = C, L = X,
   X = Y, R = Z, Start = Start. The Saturn's L and R are Select held with L or R; while Select
   is held, L and R give only the Saturn's L and R, not X and Z. The first controller is pad 1
   and the second pad 2, as `zedboard_usb_pad` gives them.
2. **INTBACK now, the port pins later.** Games and the BIOS read pads through INTBACK; the
   manual names the Virtual Gun as the only device that must use SH-2 direct mode. PDR1-2,
   DDR1-2, IOSEL and EXLE keep reading 0 until a game needs them.

## What the manual gives

- **INTBACK's three uses** (3.1.1): the status only (IREG0 = 01, IREG1 = 00); the status, then
  the peripheral data on a continue request (IREG0 = 01, IREG1 = 08); the peripheral data only
  (IREG0 = 00, IREG1 with PEN). IREG2 is F0.
- **IREG1:** P2MD (bits 7-6) and P1MD (5-4), each 00 = 15-byte mode, 01 = 255-byte mode,
  11 = 0-byte mode (that port is left out); PEN (bit 3) asks for peripheral data; OPE (bit 1),
  0 = optimise the time of collection.
- **Continue and break** (figure 3.7, table 3.2): IREG0 bit 7 (CONT) inverted asks for the next
  part; bit 6 (BR) set ends INTBACK. Collection also ends at V-blank-in ("time over").
- **The result** (figure 3.10): for each port in turn, a port status byte (multitap ID in bits
  7-4, the number of connectors in bits 3-0: F1 for a peripheral connected directly, F0 for
  none), then each peripheral's ID (its type in bits 7-4, its data size in bits 3-0) and data.
- **The standard pad** (table 3.10, the digital device): ID 02 (type 0, 2 bytes). 1st data,
  bits 7-0: Right, Left, Down, Up, Start, A, C, B. 2nd data: R, X, Y, Z, L in bits 7-3.
  A pressed button reads 0.
- **SR after peripheral data** (figure 3.13): bit 7 = 1, PDL (bit 6, 1 = the first part), NPE
  (bit 5, more data remains), RESB (bit 4), and the two port modes in bits 3-0.

Two standard pads take 8 bytes (F1 02 d1 d2 each), so one part holds all the data and NPE stays 0.

## The steps

Each step ends with its own bench passing, the earlier ones still passing, and the docs
updated.

### Step 1: INTBACK's peripheral data

- **`ss_smpc`:** PEN, the three uses, continue and break, the port modes (0-byte mode leaves
  the port out), F0 for a port with nothing in it, and the standard pad's bytes from
  `i_pad1` / `i_pad2` (active-high inputs, inverted into the manual's pressed = 0). The SMPC
  interrupt at the end of each part, SF cleared when INTBACK ends, SR as figure 3.13.
- **When the data is taken:** the manual starts collection at V-blank-out, or, when
  optimised, at the time it measured on the first frame plus 1 ms. Our SMPC takes the pads
  when the part starts, and ends the part after a fixed collection time. Whether a game can
  tell is marked VERIFY.
- **Check:** `ss_smpc_tb` extended: each use, each port mode, continue, break, time over,
  no pad, one pad and two pads, every button alone, against the bytes the manual's tables
  give.

**Done (2026-12-23).** `ss_smpc` as above; the pads come in on `i_pad1` / `i_pad2` (`ss.sv`):
bits 15-8 Right, Left, Down, Up, Start, A, C, B, bits 7-3 R, X, Y, Z, L, bit 0 a pad is
connected, 1 = pressed. All the benches that tie them to 0 have no pad. The data-only use
takes only the peripheral part's time. `ss_smpc_tb`'s new `smpc_peri` check passes 44 such
INTBACKs (each use, each port mode, no pad, one and two, every button alone on each port,
break, time over, a write that doesn't invert bit 7), with OREGs after the data left as they
were. Two bugs planted in a copy (A and C swapped; 0-byte mode ignored) are both caught; the
second was missed until the bench gave the two ports different pads and checked the OREGs after
the data. `make ss_smpc` passes. `make bios_check` passes with it, its frame unchanged (F1B01B06).

### Step 2: the BIOS with a pad

- **`ss_bios_tb`:** the log gains IREG1 and the continue and break writes, so what the BIOS asks
  for is on record. A pad on port 1 is pressed at chosen frames (Down, then A or Start).
- **Check:** `make bios_check` still passes, and a new run with the presses shows the BIOS's
  language screen reacting: its highlight moves. Each frame checked is equal to both models'
  picture of its state, as in Gate 6 step 7.

**Done (2026-12-23).** `ss_bios_tb` takes `+PAD1=1` (a pad on port 1) and `+PRESS0=` to
`+PRESS7=<V-blank>:<hex>`; the log gives IREG1 with each SMPC command and counts INTBACK's
peripheral side.
- **What the BIOS asks for:** at its start, INTBACK with IREG1 = 02 (no peripheral data). In
  its menu loop, every frame, IREG0 = 01 and IREG1 = 08: the status, then the peripheral data
  in 15-byte mode on both ports, optimised. It continues with IREG0 = 80 about 19,700 fabric
  clocks after its COMREG write (2,500 after the status part's interrupt), and reads H'F1 H'02 H'FF H'FF H'F0 (a pad on port 1, nothing on
  port 2). In 168 frames: 168 continues, no break, no time over.
- **The pad moves the language screen** (`make bios_pad`): with a pad and no press the frame at
  V-blank 260 is 9AE18355, English highlighted, and one of the 25 frames the board shows. Down
  held for six frames from V-blank 210 gives 6EC8B1E8, Français highlighted, its message in
  French; a second press from V-blank 230 gives E2D88E2F, Italiano. Each frame equals both
  models' picture of its state (0 dots and 0 framebuffer words different), and the pad's data
  read DF FF while Down was held. `make bios_pad` runs the two presses and requires E2D88E2F.
- A press at V-blanks 150-156 changed nothing: the frame at V-blank 200 stayed F1B01B06. The
  BIOS was still bringing the screen up then.

### Step 3: the board

- **`ss_zed_core` / `ss_zedboard_top`:** `zedboard_usb_pad` in JC, mapped as decision 1 says,
  into `i_pad1` and `i_pad2`. LD6 lights when a controller is ready, as on the other consoles.
- **A test program of our own** (`sw/cpu/pad.S`): INTBACK every frame, the pads' bytes kept in
  WRAM-H and shown on the screen (a box for each button). `make read SS_TEST=pad` prints them.
- **Check:** `make sim_check` with modelled pad presses; the build meets timing; on the board,
  each button of each controller shows in the program and in `make read`, and the BIOS's
  language menu moves with the pad.

Results so far (2026-12-23):

- `make sim SS_TEST=pad`: `ss_zed_core_tb` drives two modelled USB controllers, in
  `zedboard_usb_pad`'s order, through 15 cases (none; player 1 with nothing pressed; four groups
  of buttons and each group's complement, so that every two buttons differ in at least one case;
  Select alone, with L and with R; player 2; both). For each, the words `pad.S` keeps at WRAM-H
  H'150 and H'154 equal the bench's own bytes from table 3.10 and decision 1. All 15 pass, with no
  DDR error.
- `make sim_check` (the dual test in both clock modes and with DDR jitter, the probe, the VGA
  doubler) passes. Verilator lints `ss_zedboard_top` with the USB host without an error.
- `make bit` meets timing (fabric clock WNS +0.091 ns, WHS +0.023 ns; the USB host's 48 MHz
  clock +10.4 ns): 35,184 LUTs (66.1%; +1,347 for the USB host), slices 81.8%, 15,353 registers,
  BRAM 133 of 140 as before, 15 DSPs.
- **On the board (2026-12-23), the 6.91 bitstream:** `make program SS_TEST=pad`; `pad.S` reads
  INTBACK every frame (700 reads after 700 frames, no DDR error). With one controller (the
  SNES-style pad) in JC, port 1 reads H'F1 FFFF at rest and port 2 H'F0 (empty). A watcher
  sampling H'150 and H'154 over JTAG 17 times a second saw each press alone, in order: Up, Down,
  Left, Right, Start; the controller's Y, B, A as the Saturn's A, B, C; its L, X, R as X, Y, Z;
  Select with L as L and Select with R as R (Select alone: nothing). That is all 13 buttons of
  table 3.10, each as decision 1 says. `make read SS_TEST=pad` names the same.
- Then `make program SS_BIOS=<US 1.01a>`: the language screen came up, and a press on the pad
  took the BIOS past it (the user: "I actually just started the console ... looks good"); the
  master runs at H'0601_2F48 instead of the menu loop, no DDR error.
- Not checked on the board: a second controller (port 2; the bench covers it), and the highlight
  moving between languages (the simulation covers it, `make bios_pad`).

## Backup RAM

32 KB on the odd bytes of `0x0018_0000`-`0x0018_FFFF`, kept on the SD card since the board has no battery. Taken on
2026-12-27, after Gate 8, for the [XC7K325T image](../../../../../iadtm_fpga/xilinx/qmtech_xc7k325t/ss/README.md).

- **`ss_backup`:** the memory in block RAM, on `ss`'s C-bus memory port instead of the DDR3. Its second port belongs to
  the board. It tells the board when the console has written (`o_dirty`), and the console's reset does not clear it.
- **On the card:** the image's file at `0230_0000h`, 64 blocks. `zedboard_sd_save`, which the ZedBoard's 32X uses for
  cartridge saves, takes the file out of the loader's stream into the memory, and writes it back 0.6 s after the
  console's last write. If SW2 is pressed before that, the save is written first and then the card is read again. It writes only
  the file's blocks, and only on a card that loaded whole with such a file. D3 is lit while it writes.
- **`make sd_card`** adds a blank file, or `SAVE=<file>`, one read back from a card; it prints the command for reading
  it. Writing a new image to a card replaces the save on it.
- **A console started over JTAG** (`make load`) saves nothing.

| Check | Result (2026-12-27) |
| --- | --- |
| `ss_backup_tb`, in `make verilator_all` | 68,914 checks: random accesses of every size, both ports at once, `o_dirty`. 10 planted faults, all caught |
| `make save_sim` (the board's `ss/Makefile`): the whole image, `sw/cpu/backup.S`, a modelled card that can be written | 27 checks: four starts, each finding all 32 KB as the last one left them; the memory is overwritten between them, so the data comes from the card. SW2 with a save waiting, no block written outside the file, no save after a start over JTAG |
| Trial build for the XC7K160T with it | Timing met: setup 0.364 ns, hold 0.050 ns; 64,723 LUTs, 275 block RAMs |

Decisions marked VERIFY: the even bytes read H'FF, and writes to them do nothing.

Open: the board run (a save read back after a power cycle); what the BIOS does with a blank memory, which is expected to be
its own set-up; power lost during a write, which can leave a file of old and new blocks.

## Decisions marked VERIFY

Only a working Saturn can settle these (the user's does not power on).

- **A. Collection time:** when within the frame the pads are sampled and how long a part takes.
- **B. The 2nd data byte's bits 2-0:** the manual's table names R, X, Y, Z and L only; the
  others are sent as 1.
- **C. SR's two layouts:** section 2.4's table gives bit 6 = 1 and bit 5 PDE; figure 3.13 gives
  PDL and NPE. Figure 3.13 is used for peripheral data, section 2.4's for the status.
