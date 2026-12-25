# ML505 PCI Express on its own (`HW-031`)

The card's PCI Express link comes up in a PC, but the PC never finds the card. This image
takes everything else off the table: no CPU, DDR2, SRAM or video, only the endpoint, a
4 KB memory behind it, and a packet recorder inside Xilinx's core.

- **If the PC finds this card**, something in the rest of `fpga_top` breaks the link, and
  the pieces go back one at a time.
- **If it fails the same way**, the rest of `fpga_top` is ruled out, and the recorder shows
  how far the two sides got.

It is a separate build: everything goes to `pcie_only/build/`, and the main design's
`../build/` is not touched.

## What is in it

```text
 PC slot ==lane==> GTP --> hard PCIE_EP block --> Xilinx's soft core --> ml505_pcie --> 4 KB RAM
                        |         |                                      (as in fpga_top)
             symbols,   |         | link state, counts, credits
             both ways  v         v
                        pcie_probe  --> JTAG USER2 (state), USER3 (recordings)
```

| File | What it is |
| --- | --- |
| `hdl/pcie_only_top.sv` | The top: 25 MHz clock, `../hdl/ml505_pcie.sv` unchanged, the RAM, USER1, LEDs |
| `hdl/pcie_probe.sv` | The recorder, placed beside the hard block by `scripts/pcie_probe_insert.py` |
| `hdl/pcie_sniffer.sv` | One direction of it: descrambles the lane, counts and stores packets |
| `host/pcie_probe.py` | Reads the recorder through OpenOCD and prints the packets |
| `hvl/` | The benches, below |
| `scripts/pcie_root_port.py` | Turns the endpoint core into a root port, for simulation only |

Every BAR shows the same 4 KB, repeated. IDs and BAR sizes are the main design's.

LEDs: 0 blinks (clock), 1 clock locked, 2 link up, 3 endpoint out of reset, 4 the PC has
given the card a bus number, 5 memory space enabled, 6 a read or write arrived, 7 the
memory answered it.

## What the recorder shows

Before anything else can cross a PCI Express link, each side tells the other how much
buffer space it has, twice: `InitFC1` packets, then `InitFC2`. Only then may configuration
reads follow, and those are how a PC finds a card.

```text
 PC    InitFC1-P, -NP, -Cpl ...   InitFC2-P, -NP, -Cpl ...   CfgRd0 ...
 card  InitFC1-P, -NP, -Cpl ...   InitFC2-P, -NP, -Cpl ...   Ack, CplD (its IDs)
```

The recorder stores both directions from the moment the link comes up (4,096 symbols each,
emptied at every new link), the first 4,096 symbols of transaction packets alone, and 512
changes of the link state with their times.

Two earlier readings need repeating with it. `l0_dll_vc_status` = 0 may mean nothing: in
v1.13 the hard block's `L0DLLVCSTATUS` pin is not connected, and the net of nearly the same
name is never driven; the record does not say which was read. This image connects the real
pin. And `l0_dl_up_down` = 01 was read as "InitFC2" without a source for that meaning.

## Build and load

```sh
make bit             # build/pcie_only.bit, about 13 minutes; fails if timing is missed
make program-hs2     # loads that file over the JTAG-HS2; builds nothing
python3 host/pcie_probe.py --save dump.txt      # read the recorder and print it
python3 host/pcie_probe.py --clear              # empty it, to catch what comes next
python3 ../host/ml505_debug.py                  # the endpoint's status, as for fpga_top
```

The FPGA loses its configuration when the PC's power goes off. After loading over JTAG the
PC has to look for the card again (a warm restart, or
`echo 1 > /sys/bus/pci/rescan` as root).

## Checks

`make check` (Verilator, under a minute):

- `pcie_probe_tb`: the recorder against lane symbols from a separately written scrambler,
  which is first checked against the specification's published sequence. 409 checks; then
  `host/pcie_probe.py` decodes the recording, and all 27 packets come out as sent (the bench
  and the tool compute the DLLP check code alike, so a shared mistake in it would not show).
- `pcie_only_tb`: the top and the TLP engine with the board bench's stand-in for Xilinx's
  core: enumeration, then random writes and reads through every BAR. 1,629 checks.

ISE 14.7 (2026-12-19): timing met. The 250 MHz domain has no margin (+0.000 ns setup,
+0.100 ns hold; the tight paths start at the hard block's own outputs); 9,564 LUTs (33%),
9,849 registers, 25 of 60 block RAMs.

`make link_check` connects the real core to a root port made from the same hard block, with
Xilinx's encrypted models, and does what a PC does: slot power message, configuration
reads and writes, a memory write and read. It runs in Questa (about 35 s): ISE ships the
models of the hard block (`pcie_internal_1_1`) and the GTP (`gtp_dual_fast`) for it in
`secureip/mti`, and they compile into a `secureip` library in `build/link`. In ISim
(`make link_check_isim`) it compiles and starts, but the design is over the size limit of
ISim's Lite licence, which slows it to a standstill; the System Edition licence here covers
the full ISim only up to 2013.01, and ISE 14.7 needs 2013.10.

**Result (2026-12-25, Questa 2021.1): it passes.** Both sides reach L0 at about 180 us
(after one return to Detect each, through Polling and Configuration), the data link layer
comes up (DL 01, VC 01) and so does the transaction layer; the IDs read `10EE:0007`, BAR0
sizes to 64 KB, the configuration writes complete, and a memory write to BAR0 reads back.
So in simulation, against a root port made from the same hard block, flow-control
initialisation completes: the board's InitFC2 stall does not show here. `host/pcie_probe.py
--load build/link/link_ep.txt` (and `link_rp.txt`) decodes the recording of that link, a
reference for the board's: InitFC1 and InitFC2 both ways, then UpdateFC, Acks and the TLPs,
no Naks, no broken packets, no receiver errors. The bench's limits stand: one design on both
sides hides a fault they share, and a PC's root port may order or time things differently. A
link-up limit shorter than training (`LINK_ARGS=+LIMIT_US=100`) fails the bench as it
should.

**Not run on the board yet.**
