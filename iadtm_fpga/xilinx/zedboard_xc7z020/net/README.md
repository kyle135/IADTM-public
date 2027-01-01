# Files for the ZedBoard's DDR over Ethernet

| | |
| --- | --- |
| Status | **In simulation only (2027-01-01).** The loader runs in QEMU's Zynq; it has not been on the board yet. `FEAT-119`, [plan](../../../../iadtm_ip/units/consoles/greek/doc/GREEK_ETHERNET_PLAN.md) |
| Needs | The ARM GCC that Vivado brings, Python 3; QEMU for `make qemu` |

A small program on the Zynq's own processor (CPU 0) takes files from the PC over the board's Ethernet port and writes them into the PS DDR.
It stays there while the console in the PL runs, and holds it in reset while it writes. The PL needs nothing for it.

| File | What it does |
| --- | --- |
| `ps7_net.c`, `ps7_net.ld` | The loader: the Ethernet port and its PHY, ARP, ping and the protocol below. It starts with [`../unpack/ps7_unpack_start.S`](../unpack/ps7_unpack_start.S) |
| `ps7_net.py` | The PC's side: `hello`, `send FILE@ADDRESS ...`, `run` |
| `ps7_net_check.py` | The test in QEMU, with a cable that loses, doubles, delays and damages packets |

```sh
make                                        # build/ps7_net.elf
python3 ps7_net.py hello                    # is it there
python3 ps7_net.py send game.bin@10000000   # write, check, start the console; --stay: leave it in reset
```

The board is 192.168.77.2, the PC's port 192.168.77.1/24, with a cable between them. **There is no password:** whoever reaches the
board can write its DDR, so keep it off other networks.

## Memory

| Where | What |
| --- | --- |
| On-chip memory, 0 to 2FFFFh | The program and its variables |
| On-chip memory, from FFFF0000h | The port's descriptors and what is sent, uncached |
| DDR, 200000h to 2FFFFFh | 512 buffers for what is received |
| DDR, 10000000h to 1FFFFFFFh | All that a PC may write: Greek's 256 MB |

## Protocol

UDP, port 18258. Every packet begins with four little-endian words: 4C4B5247h ("GRKL"), its kind, a session's number, and a
word of its own. An answer has bit 7 of the kind set. The PC asks again until it has an answer, and asking twice does no harm.

| Kind | From the PC | Answer |
| --- | --- | --- |
| 1 `HELLO` | | Version, packets on their way at most, bytes in each, the range, state and counts |
| 2 `BEGIN` | Address (a multiple of 32), size, CRC-32 | The result. The console goes into reset |
| 3 `DATA` | The packet's number, 1,408 bytes | If bit 31 of the number is set: the first packet that is missing, and which of the 384 from there on are here |
| 4 `CHECK` | | Works, right or damaged. The loader reads the DDR again for it, not what it has in the cache |
| 5 `RUN` | | The console is reset and starts. Refused after a file that is incomplete or damaged |

A damaged packet is found by its UDP sum and counts as lost. A new `BEGIN` takes over from a PC that was sending.

## Tests

- `make check`: the loader's own code on the PC, under the address and undefined-behaviour sanitizers: 4,000 files in random order, with damaged, cut and made-up frames in between.
- `make qemu`: the board's program in QEMU's Zynq. ARP and ping; wrong frames and addresses; files of 1 byte to 64 MB, compared byte for byte; 2, 10 and 40% of all packets hit; the cable out for 5 s. `IMAGE=<file>` takes a game.
- 21 planted faults, one at a time: each was found by at least one of the two (2027-01-01).

**QEMU does not show** the real PHY and its clock delays, the caches, that Greek's reads and writes end well when it is reset, or the speed.
