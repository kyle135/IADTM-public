# Greek: plan for loading over Ethernet

Author: Kyle D. Gilsdorf. **Status (2027-01-01): agreed; step 1 is done in simulation, nothing has been on the board yet.** `FEAT-119`

Charon goes into the ZedBoard's DDR over the USB-JTAG cable: 163 and 199 s for 60 MB, packed to 14 (*measured*). Over gigabit
Ethernet, unpacked, it should take 1 to 3 s (*estimate*). The Ethernet port belongs to the Zynq's ARM, so the ARM does it, and Greek's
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
| 2 | First time on the board, started over JTAG | The link is up at 1 Gbit/s, 64 MB arrive with the right CRC; the speed is measured | Open |
| 3 | `make send`: a game over Ethernet, and Greek starts again | Charon plays after it, and after 100 loads in the middle of play | Open |
| 4 | Bitstreams, and reading the DDR while a game runs | `make measure_board` and `make budget_board` work over it | Open |
| 5 | The loader in a `BOOT.BIN` on the SD card in J12 | The board takes a game after power-up without JTAG | Open |

## What could go wrong

- **Reset in the middle of a write.** `greek_ddr` takes back what it has read while it is in reset, but if it is reset between a write's
  address and its data, the DDR port could be left waiting. BTNC has the same risk. Step 3 tries it 100 times; a cure would need a new bitstream.
- **The PHY's clock delays** are set as AMD's own driver does it. Only the board can show that they are right.
