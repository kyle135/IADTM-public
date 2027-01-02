# Greek: plan for loading over Ethernet

Author: Kyle D. Gilsdorf. **Status (2027-01-01): steps 1 to 4 are done: a game of 60 MB goes onto the board in about a second, also while another plays. A bitstream takes 0.3 s, and the DDR can be read while a game runs. Step 5, the start from an SD card, is built but not tried on the board: no card is used for Greek yet.** `FEAT-119`

Charon goes into the ZedBoard's DDR over the USB-JTAG cable: 163 and 199 s for 60 MB, packed to 14 (*measured*). Over gigabit
Ethernet, unpacked, a game of that size took 1.9 s with its check (*measured*). The Ethernet port belongs to the Zynq's ARM, so the ARM does it, and Greek's
hardware doesn't change.

## Decisions

| | Decision |
| --- | --- |
| N1 | The ARM runs one small program, which stays there beside Greek: the [loader](../../../../../iadtm_fpga/xilinx/zedboard_xc7z020/net/README.md) |
| N2 | A cable straight from the PC to the board, with fixed addresses: 192.168.77.1 and 192.168.77.2. No password, so no other network |
| N3 | A small protocol of our own over UDP. AMD's lwIP would bring TCP, which one cable doesn't need |
| N4 | The loader holds Greek in reset while it writes, and lets it start only after the CRC of what is in the DDR is right |
| N5 | `make program` over JTAG stays |

## Steps

| Step | What | Done when | State |
| --- | --- | --- | --- |
| 1 | The loader and the PC's tool, in QEMU | Files arrive right with lost, doubled, late and damaged packets | Done, 2027-01-01 |
| 2 | First time on the board, started over JTAG | The link is up at 1 Gbit/s, 64 MB arrive with the right CRC; the speed is measured | Done, 2027-01-01: 28 to 59 MB/s while the PC was busy |
| 3 | `make send`: a game over Ethernet, and Greek starts again | Charon plays after it, and a test program finds every word right after many loads in the middle of its writes | Done, 2027-01-01: three games with `make send`, the fastest in 0.53 s and 0.5 s for the check; 1,000 resets with `make reset_check`, every word right |
| 4 | Bitstreams, and reading the DDR while a game runs | `make measure_board` and `make budget_board` work over it | Done, 2027-01-01. Bitstreams: `make send_bit`: 0.3 s, and 50 of them in the middle of writes did no harm. Reading: the same bytes as over JTAG; `make measure_board` and `make budget_board` work over it, the latter with 101 scenes and 0 wrong, also with 9.54's bitstream |
| 5 | The loader in a `BOOT.BIN` on the SD card in J12 | The board takes a game after power-up without JTAG | Built, and tested in QEMU (2027-01-01): `make boot`. The card can hold a bitstream and a game too, which then start without a PC. The board: open |

## What could go wrong

- **Reset in the middle of a write.** `greek_ddr` takes back what it has read while it is in reset, but if it is reset between a write's
  address and its data, the DDR port could be left waiting. BTNC has the same risk. All later writes would then go to the address of the one before, which a game that
  seldom writes to the DDR may not show. In simulation, with a DDR model that isn't reset, it happened once in 600 resets at random (`greek_ddrtest_tb`). `make reset_check` looks for it on the board:
  [`sw/ddrtest`](../sw/ddrtest/ddrtest.c) writes without a pause and checks what it reads back. On the board 1,000 resets in a row did no harm (2027-01-01), nor did 344 before them, so it is
  rare there or doesn't happen; that it can't is not shown. The cure would be
  that `greek_ddr` finishes a write it has begun while it is in reset, which needs a new bitstream.
- **The PHY's clock delays** are set as AMD's own driver does it. They are right: no damaged frame in over a million.
