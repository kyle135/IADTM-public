# Files for the ZedBoard's DDR over Ethernet

| | |
| --- | --- |
| Status | **On the board (2027-01-01):** 64 MB arrive right in 1.1 to 2.4 s, and a game of 60 MB was loaded with it. Loading while Greek runs was tried 1,000 times without harm. Bitstreams too: 0.3 s, 50 times without harm. So does reading the DDR while a game runs. **The start from an SD card: in QEMU only, not yet on the board.** `FEAT-119`, [plan](../../../../iadtm_ip/units/consoles/greek/doc/GREEK_ETHERNET_PLAN.md) |
| Needs | The ARM GCC that Vivado brings, Python 3; QEMU for `make qemu` |

A small program on the Zynq's own processor (CPU 0) takes files from the PC over the board's Ethernet port and writes them into the PS DDR.
It stays there while the console in the PL runs, and holds it in reset while it writes. The PL needs nothing for it.

| File | What it does |
| --- | --- |
| `ps7_net.c`, `ps7_net.ld` | The loader: the Ethernet port and its PHY, ARP, ping and the protocol below. It starts with [`../unpack/ps7_unpack_start.S`](../unpack/ps7_unpack_start.S) |
| `ps7_net.py` | The PC's side: `hello`, `send FILE@ADDRESS ...`, `send FILE.bit`, `read FILE@ADDRESS+BYTES`, `run` |
| `ps7_net_card.S`, `ps7_net_card_check.py` | The loader on an SD card, and its test |
| `ps7_net_pl_model.h` | For the tests: a model of the Zynq's configuration port and the PL: QEMU has nothing behind that port |
| [`../tcl/ps7_net.tcl`](../tcl/ps7_net.tcl) | Starts the loader over JTAG, with or without a bitstream; the console then waits in reset for `send` or `run` |
| `ps7_net_check.py` | The test in QEMU, with a cable that loses, doubles, delays and damages packets |

```sh
make                                        # build/ps7_net.elf
xsdb ../tcl/ps7_net.tcl build/ps7_net.elf <ps7_init.tcl> localhost:3121 <bitstream>   # resets the board and starts the loader: 20 s
python3 ps7_net.py hello                    # is it there
python3 ps7_net.py send game.bin@10000000   # write, check, start the console; --stay: leave it in reset
python3 ps7_net.py send top.bit game.bin@10000000   # a bitstream first; alone, the console starts with what the DDR has
python3 ps7_net.py read out.bin@13C00000+4096       # what the DDR has there; the console goes on
```

The board is 192.168.77.2, the PC's port 192.168.77.1/24, with a cable between them. **There is no password:** whoever reaches the
board can write its DDR, so keep it off other networks.

## Memory

| Where | What |
| --- | --- |
| On-chip memory, 0 to 2FFFFh | The program and its variables |
| On-chip memory, from FFFF0000h | The port's descriptors and what is sent, uncached |
| DDR, 200000h to 2FFFFFh | 512 buffers for what is received |
| DDR, 400000h to BFFFFFh | A bitstream on its way to the PL |
| DDR, 10000000h to 1FFFFFFFh | Greek's 256 MB. A PC may write these and the bitstream's place, and read these, nothing else |

## Protocol

UDP, port 18258. Every packet begins with four little-endian words: 4C4B5247h ("GRKL"), its kind, a session's number, and a
word of its own. An answer has bit 7 of the kind set. The PC asks again until it has an answer, and asking twice does no harm.

| Kind | From the PC | Answer |
| --- | --- | --- |
| 1 `HELLO` | | Version, packets on their way at most, bytes in each, the range, state and counts |
| 2 `BEGIN` | Address (a multiple of 32), size, CRC-32 | The result. The console goes into reset, but not for a bitstream (address 400000h) |
| 3 `DATA` | The packet's number, 1,408 bytes | If bit 31 of the number is set: the first packet that is missing, and which of the 384 from there on are here |
| 4 `CHECK` | | Works, right or damaged. The loader reads the DDR again for it, not what it has in the cache |
| 5 `RUN` | | The console is reset and starts. Refused after a file that is incomplete or damaged, and while the PL is empty after a bitstream that failed |
| 6 `PL` | | After a bitstream's `CHECK`: the result, the step at which it stopped, two registers of the port and the time it took |
| 7 `READ` | Address and bytes, multiples of 4, up to 1,408 | The result, the address and what the DDR has there, not the cache. The console goes on. Each piece is from its own moment: a program that is still writing can be caught halfway |

A damaged packet is found by its UDP sum and counts as lost. So does one without a sum: from WSL through Windows about one packet in 65,536
comes with a 0 there (*measured*: 9 of 572,379, all with the right data). It is the sum that decides which, so no packet is sent twice with the same content:
the last word is a number that goes up. A new `BEGIN` takes over from a PC that was sending.

## Bitstreams

The PC takes the `.bit` file apart, looks at its part and turns each word around, as the port wants them. The loader compares the
CRC and the part's number in the bitstream with the chip's own; only then does it stop the console, empty the PL and hand the bitstream to the Zynq's
configuration port (PCAP), in the order of AMD's first-stage boot loader. So a wrong or damaged file doesn't disturb what runs. If the PL
doesn't take one, it is empty and the console stays in reset until a good one comes, also without JTAG. The DDR keeps its contents.

The PC's tool says so if the loader on the board is an older one that can't do this, or can't read; `make loader` in `../greek` replaces it once, over JTAG.

## From an SD card

`make boot` in [`../greek`](../greek/README.md) puts AMD's first-stage boot loader, a bitstream, this loader and a game into one `BOOT.BIN` for a card in J12; [`../boot`](../boot/README.md)
has the jumpers. At power-up the board starts the game without a PC, and the loader answers as if it had been started over JTAG. With `SCENE=` there is no game on the
card, and the console waits in reset for one. AMD's loader sits in the on-chip memory itself, so `ps7_net_card.S` is loaded into the DDR at D00000h and moves the loader to 0.
The card is only read at power-up; what comes over Ethernet isn't written to it.

With the card in and the jumpers set for it, a reset over JTAG starts the board from the card again. `tcl/ps7_net.tcl` (`make loader`) sees that and stops; `make program` doesn't.

## Tests

- `make check`: the loader's own code on the PC, under the address and undefined-behaviour sanitizers: 4,000 files in random order, with damaged, cut and made-up frames in between.
- `make qemu`: the board's program in QEMU's Zynq. ARP and ping; wrong frames and addresses; files of 1 byte to 64 MB, compared byte for byte; 2, 10 and 40% of all packets hit; the cable out for 5 s. `IMAGE=<file>` takes a game.
  Bitstreams too, with the model: wrong ones, damaged cables, one that the PL doesn't take; `BITSTREAM=<file>` takes a real one. Reads of 1 byte to 3 MB, also over a bad cable.
  **The model is written from AMD's sources, so it shows that the loader follows them, not that the real port behaves so;** the board has shown that, below.
- `make card_check`: the whole start from a card's image in QEMU 9.2 or later: AMD's loader, a bitstream and a game from the card, this loader, then another bitstream and game over Ethernet; and a card
  without a game. Three planted faults were found. The boot ROM, the DDR's own start and the time it takes are not in it.
- 21 planted faults, one at a time: each was found by at least one of the two (2027-01-01). 22 more in the bitstreams' part: all found by `make check`. 12 in the reading: the same.

- On the board (2027-01-01), from WSL over a straight cable: 64 MB of random data twelve times to ten places, every CRC right, in 1.1 to 2.4 s (28 to 59 MB/s) while the PC was
  busy with simulations; the fastest of all runs had 93 MB/s. The check takes 0.5 s. The port counted no damaged frames. Of 572,400 packets 33 were sent again, 4 of them for a missing
  sum; where the others were lost isn't known. Then Greek's 9.37 bitstream over JTAG and a game of 60,295,708 bytes over Ethernet: 1.9 s with check and start.

- `make reset_check TIMES=1000` in [`../greek`](../greek/Makefile), 2027-01-01: a program that writes to the DDR without a pause was loaded 1,000 times while it ran, in 12 minutes.
  Every word it read back was right each time.
- Bitstreams on the board (2027-01-01), Greek's 9.37: 0.3 s in all, 32 ms of them in the port; with a game of 62,788,244 bytes 1.2 to 1.5 s. Loaded 50 times while the same program wrote
  to the DDR (`make reset_check TIMES=50 RELOAD=1`): every word right each time. One for another part was refused and the game went on. One with a wrong CRC inside was refused by the PL: the console
  stayed in reset, and a good one over Ethernet started it again. The way over JTAG works after it as before.
- Reading on the board (2027-01-01): 456,232 bytes from four places, the same over Ethernet and over JTAG. 529,472 bytes took 0.12 s. Read without a pause for 75 s, 13 MB/s, while the sprite engine counted
  its clocks in the 101 scenes of `make budget_board`: a scene's busiest line took at most 34 clocks more of its 3,200, 3 on average. The measuring targets read 32 bytes every 15 s.
