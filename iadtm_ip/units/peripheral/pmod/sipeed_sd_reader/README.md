# sipeed_sd_reader: Basys 2 SD Card Reader with a Sipeed PMOD_TF-CARD

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

The [iCESugar_sd_reader](../iCESugar_sd_reader/README.md) design, wired to a
Sipeed **PMOD_TF-CARD** (microSD) module. It reads block 0 of the card in SPI
mode and shows it on the 7-segment display. It is **read only**: nothing is
ever written to the card.

This unit has no RTL of its own: its file list uses
`../iCESugar_sd_reader/hdl/sd_reader.v` and `spi_byte.v`. The FPGA pins are also
the same as in the iCESugar version, so **the same bitstream works for both
modules**. Only the module end of the wires changes.

For how to use it (BTN0 to read, `55AA` on success, the switches, the error
codes), see the [iCESugar_sd_reader README](../iCESugar_sd_reader/README.md).

## Pictures

| Front | Back (pin labels) |
| --- | --- |
| ![Sipeed PMOD_TF-CARD, front](doc/media/sipeed_pmod_tf_card_front.jpg) | ![Sipeed PMOD_TF-CARD, back, with the pin labels](doc/media/sipeed_pmod_tf_card_back.jpg) |

Photos: Sipeed wiki, MIT License. See [`doc/media/SOURCES.md`](doc/media/SOURCES.md).

## Files

| File | Purpose |
|---|---|
| `doc/media/` | Photos of the module, front and back (Sipeed wiki, MIT License; see `SOURCES.md`) |
| `syn/sd_reader_sipeed_basys2.ucf` | Basys 2 pin constraints. Identical pins to the iCESugar version, with comments naming the Sipeed labels. |
| `inc/sipeed_sd_reader_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`). The file list points at `../iCESugar_sd_reader/hdl`. |
| `NO_HDL.md` | Says where the RTL lives |
| `README.md` | This file |

## The module

The back of the module names every pin. With the header at the top, the two
rows read:

```
   D3   CLK  NC   DET  GND  3V3
   D2   CMD  D0   D1   GND  3V3
```

- **D0–D3, CMD, CLK:** the card's data, command and clock lines.
- **DET:** the card-detect switch.
- **NC:** not connected.

These labels match the pins Sipeed's Tang Primer 25K NES example uses for this
module (`sd_clk`, `sd_cmd`, `sd_dat0`–`sd_dat3`).

In SPI mode, four of the card's pins take on new jobs:

| Module label | SD name | SPI role |
|---|---|---|
| D3 | DAT3 | **CS** (chip select) |
| CLK | CLK | **SCLK** |
| CMD | CMD | **MOSI** (FPGA → card) |
| D0 | DAT0 | **MISO** (card → FPGA) |
| D1, D2 | DAT1, DAT2 | not used |
| DET | card detect | not used by this design |

## Wiring

Use **six jumper wires** to header **JD**, exactly as for the iCESugar module:

```
        Sipeed PMOD_TF-CARD                   Basys 2
   ┌────────────────────────────┐
   │  D3     ◄──────────────────┼──────────── JD1  (C12) sd_cs
   │  CLK    ◄──────────────────┼──────────── JD2  (A13) sd_sclk
   │  NC     not connected      │
   │  DET    not connected      │
   │  GND    ───────────────────┼──────────── JD5  GND
   │  3V3    ◄──────────────────┼──────────── JD6  3.3 V
   │                            │
   │  D2     not connected      │
   │  CMD    ◄──────────────────┼──────────── JD3  (C13) sd_mosi
   │  D0     ───────────────────┼───────────► JD4  (D12) sd_miso
   │  D1     not connected      │
   │  GND    not connected      │
   │  3V3    not connected      │
   └────────────────────────────┘

   Labels as printed on the back. Six jumper wires to JD (one GND and one
   3V3 are enough).
```

### Connection table

| Module label | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|
| D3 | JD1 | **C12** | `sd_cs` |
| CLK | JD2 | **A13** | `sd_sclk` |
| CMD | JD3 | **C13** | `sd_mosi` |
| D0 | JD4 | **D12** | `sd_miso` (FPGA pull-up on) |
| GND (either) | JD5 | — | — |
| 3V3 (either) | JD6 | — | — |

Leave D1, D2, DET and NC unconnected. Wire with the Basys 2 unplugged.
JA, JB and JC stay free, so the [Pmod DA4](../digilent_da4_wavegen/README.md)
on JC can stay plugged in.

## Building and running

- `make xilinx_ise_synth` in this directory synthesizes it for the
  XC3S100E-4CP132.
- **Program:** `djtgcfg prog -d Basys2 -i 0 -f sd_reader_sipeed.bit`.
  `sd_reader.bit` from the iCESugar unit is equivalent.
- Insert a card, press **BTN0**, and look for `55AA` with all switches up.

## Notes

- I couldn't find a schematic for this module, so whether it has pull-up
  resistors on CMD and the data lines is unknown. The design turns on the
  FPGA's pull-up on D0 (MISO). SD cards have their own pull-up on DAT3. The
  unused DAT1 and DAT2 are left as they are on the module.
- Sources: the PMOD_TF-CARD entry and photos in the Sipeed wiki
  (`docs/hardware/en/tang/tang-PMOD/FPGA_PMOD.md` in
  [sipeed/sipeed_wiki](https://github.com/sipeed/sipeed_wiki)), and
  `nestang-25k/src/nestang.cst` in
  [sipeed/TangPrimer-25K-example](https://github.com/sipeed/TangPrimer-25K-example).
- On 2026-11-14 the full ISE flow placed and routed it in 331 of 960 slices,
  with a worst path of 11.0 ns against 20 ns, the same as the iCESugar build.
- The known issue in the iCESugar README applies here too: a CMD8 timeout is
  reported as Err3 instead of Err2.
- Not tested on hardware with this module.
