# Packed files for the ZedBoard's DDR

The USB-JTAG cable carries about 0.3 MB/s, so a game of 60 MB takes minutes to load. Here it is packed on the PC, sent
packed, and unpacked on the board by the Zynq's own processor before the bitstream goes in. The PL needs nothing for it.

| File | What it does |
| --- | --- |
| `ps7_pack.py` | Packs `FILE@ADDRESS ...` into one file: blocks of 4 MB, each LZMA with its own CRC-32, and a CRC-32 of the whole. It leaves the file alone if it holds the same already |
| `ps7_unpack.c`, `ps7_unpack_start.S` | The program for the A9, in the on-chip memory at 0. It turns the caches on, checks the whole, unpacks and checks each block, writes the caches back and turns them off |
| [`../tcl/ps7_program.tcl`](../tcl/ps7_program.tcl) | Knows a packed file by its first four bytes, starts the program and waits for it. If a check fails it stops with the reason, and the bitstream isn't loaded |
| `ps7_unpack_check.py` | The tests |

Greek's `make program` does this by itself; `PACK=0` sends the files as they are. Another board's Makefile needs the three
lines of `load_ddr` in [`../greek/Makefile`](../greek/Makefile). The packed data goes to 18000000h, or behind the files if
they reach further, and stays there: a program must not expect that part of the DDR to be empty.

## Tests

- `make check`: packs a file of zeros, noise, text and repeats and compares it, then turns one bit over in 200 copies. All 200 must be found out, half of them by the blocks' own checks alone.
- `make qemu QEMU_ARM=<qemu-system-arm>`: the board's program in QEMU's Zynq. The whole DDR it writes is compared, and a damaged file must be refused. `IMAGE=<file>` takes a game. QEMU has no caches, so only the board shows that they are written back.
- On the board (2027-01-01): Charon, 59,819,900 bytes, twice. Packed it is 13,719,896 bytes; 163 and 199 s over the cable while the PC was busy with other work, and 9.0 and 9.6 s to unpack. All CRCs were right, and the game ran.
