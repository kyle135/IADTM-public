# Sipeed TANG SDRAM V1.1: Header P1 Pinout

**Rev B, 2026-11-27.** Taken from Sipeed's comparison drawing of the TANG SDRAM V1.1
and the MiSTer SDRAM V3.0 ([`media/tang_sdram_vs_mister_sdram.jpg`](media/tang_sdram_vs_mister_sdram.jpg)).
Checked against the GX150 I/O board's PCB and the GX150 pin file (see below), but not yet
measured on a module with a meter.

## Module

- 64 MB: two 256 Mbit x16 SDR dies on one 16-bit data bus, with shared address, bank,
  clock and control lines.
- One chip select (`CS0`). There is no CKE pin; CKE is tied high on the module.
- `sdram_512m16_controller` addresses it as one 512 Mbit x16 part, with column bit A9
  selecting the die. This mapping comes from the Sipeed reference controller and has not
  been run on hardware (`BUG-023`).
- Connector: 2x20, 2.54 mm, `Conn_02x20_Odd_Even`. The module has a female header.
- Power: VIN on pin 11 and GND on pin 12. The drawing shows the module running at +3V3.

## Pin Table

Odd pins are on one row and even pins on the other. The last column names the
`tang_sdram` port.

| Pin | Net | `tang_sdram` port | | Pin | Net | `tang_sdram` port |
|----:|-----|-------------------|-|----:|-----|-------------------|
| 1 | SDRAM_D0 | `io_sdram_d[0]` | | 2 | SDRAM_D1 | `io_sdram_d[1]` |
| 3 | SDRAM_D2 | `io_sdram_d[2]` | | 4 | SDRAM_D3 | `io_sdram_d[3]` |
| 5 | SDRAM_D4 | `io_sdram_d[4]` | | 6 | SDRAM_D5 | `io_sdram_d[5]` |
| 7 | SDRAM_D6 | `io_sdram_d[6]` | | 8 | SDRAM_D7 | `io_sdram_d[7]` |
| 9 | SDRAM_D15 | `io_sdram_d[15]` | | 10 | SDRAM_D14 | `io_sdram_d[14]` |
| 11 | VIN | (power) | | 12 | GND | (ground) |
| 13 | SDRAM_D13 | `io_sdram_d[13]` | | 14 | SDRAM_D12 | `io_sdram_d[12]` |
| 15 | SDRAM_D11 | `io_sdram_d[11]` | | 16 | SDRAM_D10 | `io_sdram_d[10]` |
| 17 | SDRAM_D9 | `io_sdram_d[9]` | | 18 | SDRAM_D8 | `io_sdram_d[8]` |
| 19 | SDRAM_A12 | `o_sdram_a[12]` | | 20 | SDRAM_CLK | `o_sdram_clk` |
| 21 | SDRAM_A9 | `o_sdram_a[9]` | | 22 | SDRAM_A11 | `o_sdram_a[11]` |
| 23 | SDRAM_A7 | `o_sdram_a[7]` | | 24 | SDRAM_A8 | `o_sdram_a[8]` |
| 25 | SDRAM_A5 | `o_sdram_a[5]` | | 26 | SDRAM_A6 | `o_sdram_a[6]` |
| 27 | SDRAM_WE | `o_sdram_we_n` | | 28 | SDRAM_A4 | `o_sdram_a[4]` |
| 29 | SDRAM_LDM | `o_sdram_ldm` | | 30 | SDRAM_UDM | `o_sdram_udm` |
| 31 | SDRAM_CAS | `o_sdram_cas_n` | | 32 | SDRAM_RAS | `o_sdram_ras_n` |
| 33 | SDRAM_CS0 | `o_sdram_cs0_n` | | 34 | SDRAM_BA0 | `o_sdram_ba[0]` |
| 35 | SDRAM_BA1 | `o_sdram_ba[1]` | | 36 | SDRAM_A10 | `o_sdram_a[10]` |
| 37 | SDRAM_A0 | `o_sdram_a[0]` | | 38 | SDRAM_A1 | `o_sdram_a[1]` |
| 39 | SDRAM_A2 | `o_sdram_a[2]` | | 40 | SDRAM_A3 | `o_sdram_a[3]` |

`WE`, `CAS`, `RAS` and `CS0` are active low.

## Not Compatible With the MiSTer SDRAM V3.0

The two boards use the same 2x20 footprint and agree on every pin except 29 and 30.
Sipeed's drawing notes that the TANG module is not compatible with the MiSTer SDRAM V3.0
and asks users to check the schematics.

| Pin | TANG SDRAM V1.1 | MiSTer SDRAM V3.0 |
|----:|-----------------|-------------------|
| 29 | SDRAM_LDM | not connected |
| 30 | SDRAM_UDM | GND |

The MiSTer board ties its DQM low on the board and grounds pin 30. A design for the TANG
module therefore drives an FPGA output (`o_sdram_udm`) into ground if it is plugged into a
MiSTer board, and a MiSTer design leaves the TANG module's DQM lines floating.

## Where It Is Used: GX150 I/O Board

The module plugs into socket **CN3** on the Cyclone IV GX150 I/O board
([`cyclone_iv_ep4cgx150_io_board`](../../../../../iadtm_fpga/altera/boards/cyclone_iv_ep4cgx150_io_board/README.md)).
CN3 is a 2x20 male header with its pins pointing up; the module's female header fits over
it. The carrier's CN1 mates with the core board's J5 (CONN B), so module pin N reaches
CONN B pin N+6. In the
[QMTECH EP4CGX150](../../../../../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/README.md)
build it is SDRAM #2, driven by `apb_sdram` with `SD_512M16` (`sdram_512m16_controller`
at 50 MHz).

On 2026-11-27 the table below was checked three ways, and every signal agreed:

- the carrier PCB (`iadtm_io_board.kicad_pcb`): each CN3 signal pad shares a net with
  exactly one CN1 pad and nothing else;
- the core-board CONN B map in the GX150 README;
- the pin locations in `syn/fpga_top.qsf`.

| P1 pin | Net | Carrier CN3 → CN1 / CONN B | FPGA ball | Bank | `fpga_top` port |
|-------:|-----|---------------------------:|-----------|:----:|-----------------|
| 1 | SDRAM_D0 | 7 | AF24 | 4 | `T_SD2_DQ[0]` |
| 2 | SDRAM_D1 | 8 | AF25 | 4 | `T_SD2_DQ[1]` |
| 3 | SDRAM_D2 | 9 | AC21 | 4 | `T_SD2_DQ[2]` |
| 4 | SDRAM_D3 | 10 | AD21 | 4 | `T_SD2_DQ[3]` |
| 5 | SDRAM_D4 | 11 | AE23 | 4 | `T_SD2_DQ[4]` |
| 6 | SDRAM_D5 | 12 | AF23 | 4 | `T_SD2_DQ[5]` |
| 7 | SDRAM_D6 | 13 | AE22 | 4 | `T_SD2_DQ[6]` |
| 8 | SDRAM_D7 | 14 | AF22 | 4 | `T_SD2_DQ[7]` |
| 9 | SDRAM_D15 | 15 | AD20 | 4 | `T_SD2_DQ[15]` |
| 10 | SDRAM_D14 | 16 | AE21 | 4 | `T_SD2_DQ[14]` |
| 11 | VIN | carrier +3V3 (CN1.17 not connected) | (AF20 unused) | | |
| 12 | GND | carrier GND (CN1.18 not connected) | (AF21 unused) | | |
| 13 | SDRAM_D13 | 19 | AE19 | 4 | `T_SD2_DQ[13]` |
| 14 | SDRAM_D12 | 20 | AF19 | 4 | `T_SD2_DQ[12]` |
| 15 | SDRAM_D11 | 21 | AC19 | 4 | `T_SD2_DQ[11]` |
| 16 | SDRAM_D10 | 22 | AD19 | 4 | `T_SD2_DQ[10]` |
| 17 | SDRAM_D9 | 23 | AE18 | 4 | `T_SD2_DQ[9]` |
| 18 | SDRAM_D8 | 24 | AF18 | 4 | `T_SD2_DQ[8]` |
| 19 | SDRAM_A12 | 25 | AC18 | 4 | `O_SD2_A[12]` |
| 20 | SDRAM_CLK | 26 | AD18 | 4 | `O_SD2_CLK` |
| 21 | SDRAM_A9 | 27 | AE17 | 4 | `O_SD2_A[9]` |
| 22 | SDRAM_A11 | 28 | AF17 | 4 | `O_SD2_A[11]` |
| 23 | SDRAM_A7 | 29 | AC17 | 4 | `O_SD2_A[7]` |
| 24 | SDRAM_A8 | 30 | AD17 | 4 | `O_SD2_A[8]` |
| 25 | SDRAM_A5 | 31 | AF15 | 4 | `O_SD2_A[5]` |
| 26 | SDRAM_A6 | 32 | AF16 | 4 | `O_SD2_A[6]` |
| 27 | SDRAM_WE | 33 | AC16 | 4 | `O_SD2_WE_N` |
| 28 | SDRAM_A4 | 34 | AD16 | 4 | `O_SD2_A[4]` |
| 29 | SDRAM_LDM | 35 | AE14 | 4 | `O_SD2_LDQM` |
| 30 | SDRAM_UDM | 36 | AE15 | 4 | `O_SD2_UDQM` |
| 31 | SDRAM_CAS | 37 | AC15 | 4 | `O_SD2_CAS_N` |
| 32 | SDRAM_RAS | 38 | AD15 | 4 | `O_SD2_RAS_N` |
| 33 | SDRAM_CS0 | 39 | AC14 | 4 | `O_SD2_CS_N` |
| 34 | SDRAM_BA0 | 40 | AD14 | 4 | `O_SD2_BS[0]` |
| 35 | SDRAM_BA1 | 41 | AF11 | 3 | `O_SD2_BS[1]` |
| 36 | SDRAM_A10 | 42 | AF12 | 3 | `O_SD2_A[10]` |
| 37 | SDRAM_A0 | 43 | AC10 | 3 | `O_SD2_A[0]` |
| 38 | SDRAM_A1 | 44 | AD10 | 3 | `O_SD2_A[1]` |
| 39 | SDRAM_A2 | 45 | AE9 | 3 | `O_SD2_A[2]` |
| 40 | SDRAM_A3 | 46 | AF9 | 3 | `O_SD2_A[3]` |

### Fitting the Module

1. Before fitting the module, power the carrier and measure CN3.11 to CN3.12: it should
   read 3.3 V. This pin is fed from the carrier's 3V3 buck, not from the core board.
2. With power off, check pin 1. The module's P1.1 (SDRAM_D0) must land on CN3.1. Rotated
   180 degrees, the module's VIN (P1.11) would land on CN3.30, which the FPGA drives as
   UDQM, and its GND (P1.12) on CN3.29 (LDQM).
3. With power off and the module fitted, check for a short between CN3.11 and CN3.12.
4. The module has no CKE pin. The controller's JEDEC init still runs (a 200 us wait,
   PRECHARGE ALL, eight AUTO REFRESHes, LOAD MODE), so the module needs no extra setup.

## Revision History

| Rev | Date | Change |
|-----|------|--------|
| A | 2026-11-27 | First version, from the Sipeed comparison drawing. |
| B | 2026-11-27 | Added the GX150 I/O board chain (CN3, CONN B pin, FPGA ball, port), checked against the carrier PCB and `fpga_top.qsf`, and a checklist for fitting the module. |
