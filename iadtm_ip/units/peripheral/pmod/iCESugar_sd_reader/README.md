# sd_reader: Basys 2 SD Card Reader with the iCESugar PMOD-SDCARD

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that talks
to an SD card through the **iCESugar PMOD-SDCARD** module (MuseLab). It uses
the card's **SPI mode**.

Press **BTN0** and the FPGA starts up the card and reads **block 0** (the first
512 bytes) into on-chip memory. The eight slide switches then pick which bytes
appear in hex on the 7-segment display.

**This design only reads.** It never writes to the card, so it's safe to use a
card that has files on it.

## Files

| File | Purpose |
|---|---|
| `hdl/sd_reader.v` | Top module: SD start-up and block read state machine, 512-byte buffer, display |
| `hdl/spi_byte.v` | SPI mode 0 byte engine |
| `syn/sd_reader_basys2.ucf` | Basys 2 pin constraints: clock, BTN0, switches, SD card on Pmod JD, LEDs, 7-segment |
| `doc/media/pmod-sdcard-schematic.png` | The module's schematic (from the iCESugar GitHub repo) |
| `inc/sd_reader_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board
- iCESugar **PMOD-SDCARD v1.0** module (12-pin, 2×6 header)
- A microSD card. Any size works: SDSC, SDHC and SDXC are all handled. A
  formatted card makes the test easiest to check.
- 6 female-to-female jumper wires

### About the module

From the schematic ([`doc/media/pmod-sdcard-schematic.png`](doc/media/pmod-sdcard-schematic.png)):

- It's a **bare card socket**: no chip, no level shifter. The card runs
  straight off **3.3 V**, which matches the Basys 2's pins directly.
- It has **47 kΩ pull-ups** to 3.3 V on CMD and all four data lines, as the SD
  standard requires.
- Its pinout is **not** the same as Digilent's Pmod MicroSD, so Digilent's
  example code won't line up with it.

**Module header J1** (pin numbers as printed in the schematic):

```
   pin 1  SD_D3 (CS)   ● ●  pin 12 SD_D2
   pin 2  SD_CLK       ● ●  pin 11 SD_CMD (MOSI)
   pin 3  SD_D1        ● ●  pin 10 SD_D0  (MISO)
   pin 4  NC           ● ●  pin 9  NC
   pin 5  GND          ● ●  pin 8  GND
   pin 6  3V3          ● ●  pin 7  3V3      ← power end, same on both rows
```

> **Watch the rows.** The second row is numbered backwards (pin 12 is across
> from pin 1), and both rows end with GND and 3V3. That makes the two rows easy
> to swap. Swapping them does no harm, since power still lands in the right
> place, but CS ends up on SD_D2 and the clock on SD_CMD, so the card never
> answers (`Err1`). To fix it without rewiring everything:
> 1. Move the **JD1** wire to the pin directly across from it.
> 2. Do the same with the **JD4** wire.
> 3. **Swap the JD2 and JD3** wires with each other.
>
> Pin 1 is usually the square pad on the back. With a multimeter, check
> continuity to the microSD socket's contacts: CS is card contact 2, CMD is
> contact 3, CLK is contact 5, and D0 is contact 7.

In SPI mode, the SD card's pins take on new jobs:

| Module pin | SD name | SPI role | Used? |
|---|---|---|---|
| 1 | SD_D3 | **CS** (chip select) | ✅ |
| 2 | SD_CLK | **SCLK** | ✅ |
| 11 | SD_CMD | **MOSI** (FPGA → card) | ✅ |
| 10 | SD_D0 | **MISO** (card → FPGA) | ✅ |
| 3, 12 | SD_D1, SD_D2 | not used in SPI mode | leave open (pulled up on the module) |
| 5 or 8 | GND | ground | ✅ (one of them) |
| 6 or 7 | 3V3 | power | ✅ (one of them) |

## Wiring

The module has a **12-pin** (2×6) plug, but the Basys 2's Pmod headers are
**6-pin** (one row). The SPI signals are split across both rows of the module,
so it **can't plug straight in**. Use six jumper wires to Pmod header **JD**:

```
                PMOD-SDCARD J1                         Basys 2
   ┌─────────────────────────────────────┐
   │  1 SD_D3 (CS)    ◄──────────────────┼──────────── JD1  (C12) sd_cs
   │  2 SD_CLK        ◄──────────────────┼──────────── JD2  (A13) sd_sclk
   │ 11 SD_CMD (MOSI) ◄──────────────────┼──────────── JD3  (C13) sd_mosi
   │ 10 SD_D0 (MISO)  ───────────────────┼───────────► JD4  (D12) sd_miso
   │  5 GND           ───────────────────┼──────────── JD5  GND
   │  6 3V3           ◄──────────────────┼──────────── JD6  3.3 V
   └─────────────────────────────────────┘

   Pins 3, 4, 7, 8, 9 and 12 are not connected. Six jumper wires; the SPI
   signals are on both rows of the module.
```

### Connection table

| Module pin | Signal | Basys 2 | FPGA pin | Verilog signal |
|---|---|---|---|---|
| 1 | SD_D3 / CS | **JD1** | C12 | `sd_cs` |
| 2 | SD_CLK | **JD2** | A13 | `sd_sclk` |
| 11 | SD_CMD / MOSI | **JD3** | C13 | `sd_mosi` |
| 10 | SD_D0 / MISO | **JD4** | D12 | `sd_miso` |
| 5 | GND | **JD5** | — | — |
| 6 | 3V3 | **JD6** | — | — |

### Pmod JD header map

```
   ┌──────┬──────┬──────┬──────┬──────┬──────┐
   │ JD1  │ JD2  │ JD3  │ JD4  │ GND  │ VCC  │
   │ C12  │ A13  │ C13  │ D12  │      │ 3.3V │
   │  CS  │ SCLK │ MOSI │ MISO │ GND  │ 3V3  │
   └──────┴──────┴──────┴──────┴──────┴──────┘
     pin1   pin2   pin3   pin4   pin5   pin6
```

> **Sharing JD with [iCESugar_microphone](../iCESugar_microphone/README.md):** the
> microphone design also uses JD. If you want both wired up at once, move one of
> them to a free header and update its `.ucf`.

## Notes on safety

- Everything is 3.3 V, so there's no level shifting to worry about. SD cards
  run on **2.7–3.6 V**, and the Basys 2's 3.3 V is right in that range.
- An SD card draws up to ~100 mA during reads, which the Basys 2's 3.3 V supply
  can provide.
- Don't pull the card out while LD5 (busy) is lit.

## Building and running

1. **Project:** in Xilinx ISE, create a project for your Basys 2's FPGA
   (XC3S100E or XC3S250E, CP132 package), then add `hdl/sd_reader.v`,
   `hdl/spi_byte.v` and `syn/sd_reader_basys2.ucf`.
2. **Startup clock:** in *Generate Programming File → Properties → Startup
   Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Build** and program the `.bit` file with Digilent **Adept**.
4. Insert the microSD card.
5. Set **all eight switches up** (SW7–SW0 = `1111 1111`).
6. Press **BTN0**. After a fraction of a second, **LD7** lights and the display
   shows **`55AA`**.

```
djtgcfg prog -d Basys2 -i 0 -f sd_reader.bit
```

`55 AA` is the signature found at bytes 510–511 of block 0 on any normally
formatted card, whether it holds a partition table or a boot sector. Seeing it
means the whole chain works: wiring, SPI, card start-up and block read.

## Reading the outputs

### 7-segment display

| State | Display |
|---|---|
| Idle or busy | `----` |
| Done | 4 hex digits: byte `2×SW` on the left, byte `2×SW+1` on the right |
| Error | `Err` + error code (see table below) |

The switches pick a 2-byte word from the 512-byte block. SW7 is the top bit.

| SW7–SW0 | Bytes shown | What's there (on a typical card) |
|---|---|---|
| `0000 0000` | 0, 1 | Start of the boot code |
| `1101 1111` (0xDF) | 446, 447 | Start of partition 1 entry (MBR cards) |
| `1110 0001` (0xE1) | 450, 451 | Byte 450 = partition type: `0B`/`0C` = FAT32, `07` = exFAT/NTFS |
| `1111 1111` (0xFF) | 510, 511 | Signature `55AA` |

### LEDs

| LED | Meaning |
|---|---|
| LD7 | Done: block read successfully |
| LD6 | Error |
| LD5 | Busy |
| LD4 | Card is SDHC/SDXC (block addressed) |
| LD3 | Card is SD version 2.0 or later (almost every card made since ~2006) |
| LD2–LD0 | Current step, in binary (1–6, see below) |

### Steps and error codes

If something fails, the display shows `Err` plus the step number, and LD2–LD0
show the same step.

| Code | Step | What it does | If it fails |
|---|---|---|---|
| 1 | **CMD0** GO_IDLE_STATE | Resets the card into SPI mode | No card, wiring wrong, or no power |
| 2 | **CMD8** SEND_IF_COND | Checks voltage and card version | Card rejected 3.3 V, or bad reply |
| 3 | **ACMD41** SD_SEND_OP_COND | Starts the card (repeats until ready, up to ~3 s) | Card didn't finish starting, or it's an old MMC card |
| 4 | **CMD58** READ_OCR / **CMD16** | Reads card capacity type (v2) or sets 512-byte blocks (v1) | Card rejected the command |
| 5 | **CMD17** READ_SINGLE_BLOCK | Asks for block 0 | Card rejected the read |
| 6 | Data token | Waits for the 0xFE "data starts" byte, then reads 512 bytes | Timeout, or the card sent an error token |

## How the design works

```
         ┌───────────────────────────── sd_reader ─────────────────────────────┐
 BTN0 ──►│ debounce ─► go                                                      │
         │               │                                                     │
         │               ▼                                                     │
         │   ┌──────────────────────┐ tx/start ┌───────────────┐               │──► sd_cs
         │   │  SD state machine    ├─────────►│ SPI byte      │──── sclk ────►│──► sd_sclk
         │   │  power-up, CMD0,     │◄─────────┤ engine        │──── mosi ────►│──► sd_mosi
         │   │  CMD8, ACMD41,       │ rx/done  │ (250 kHz)     │◄─── miso ─────│◄── sd_miso
         │   │  CMD58/16, CMD17     │          └───────────────┘               │
         │   └──────────┬───────────┘                                          │
         │              │ write 512 bytes                                      │
         │              ▼                                                      │
 SW7..0─►│   ┌──────────────────────┐   2 bytes   ┌──────────────────┐         │
         │   │ 512 × 8 block RAM    ├────────────►│ 7-seg hex driver ├────────►│──► seg, an
         │   └──────────────────────┘             └──────────────────┘         │
         │                                  status ───────────────────────────►│──► LEDs
         └─────────────────────────────────────────────────────────────────────┘
```

- **SPI byte engine:** sends one byte and receives one byte at the same time,
  in SPI mode 0. The clock is 250 kHz, because SD cards must start up at
  100–400 kHz. MOSI rests high between bytes, as the card expects.
- **SD state machine:** follows the standard SPI-mode start-up:
  1. 80 clocks with CS high, so the card powers up.
  2. **CMD0** puts it into SPI mode and idle state.
  3. **CMD8** checks it's a v2 card that accepts 3.3 V. Old v1 cards reject
     this command, and the design handles that too.
  4. **CMD55 + ACMD41**, repeated until the card says it's ready.
  5. **CMD58** reads whether the card is high capacity (SDHC/SDXC); or, for
     v1 cards, **CMD16** sets 512-byte blocks.
  6. **CMD17** reads block 0, waits for the `0xFE` start token, stores 512 data
     bytes, and skips the 2 CRC bytes.

  Each command is sent as 6 bytes (command, 4-byte argument, CRC). Only CMD0
  and CMD8 need a correct CRC in SPI mode; the rest use a placeholder.
- **Block RAM:** the 512 bytes land in a Spartan-3E block RAM. The display
  logic reads two bytes from it, chosen by the switches.

### Reading other blocks

To read a different block, change the 4-byte argument of CMD17 in the
`S_READ` state:

```verilog
cmd <= 48'h51_0000_0000_01;   // 0x51 = CMD17, then address, then CRC
```

- **SDHC/SDXC cards (LD4 on):** the argument is the **block number**.
- **SDSC cards (LD4 off):** the argument is the **byte address** (block
  number × 512).

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| `Err1` | No card, wiring wrong (check CS/SCLK/MOSI/MISO), or no 3.3 V on module pin 6. The commonest mistake is the two header rows swapped; see "Watch the rows" above. |
| `Err2` | Card gave an unexpected reply to CMD8. Try another card. |
| `Err3` | Card never finished starting. Try reseating it, or another card. Very old MMC cards aren't supported. |
| `Err5` / `Err6` | Card started up but the read failed. Check MISO (JD4 ← module pin 10). |
| Done, but not `55AA` at SW = `FF` | Card is blank or unformatted. Format it on a PC and try again. |
| Display stays `----` | Bitstream not loaded, BTN0 not pressed, or startup clock not set to JTAG Clock |
| Works sometimes | Loose jumper wire, or wires too long. Keep them short (under ~15 cm). |

## Notes

- The pin numbers in `syn/sd_reader_basys2.ucf` match the repository's Basys 2
  constraints, [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
- `make xilinx_ise_synth` synthesizes the design with ISE 14.7 XST for the
  board's XC3S100E-4CP132. On 2026-11-13 the full ISE flow (XST through
  BitGen, with the UCF) placed and routed it in 331 of 960 slices and 1 of 4 block RAMs (the sector buffer), with
  a worst path of 11.0 ns against the 20 ns clock constraint.
- The module's pinout comes from MuseLab's schematic,
  [pmod-sdcard-v1.0.pdf](https://github.com/wuxx/icesugar/blob/master/schematic/pmod-sdcard-v1.0.pdf) (in the `wuxx/icesugar`
  GitHub repo). If your board is a different revision,
  check its pin labels.
- The SD commands follow the SD Physical Layer Simplified Specification for
  SPI mode.
- Known issue: a card that answers CMD0 but gives no reply to CMD8 is treated
  as a version 1 card (the timeout value 0xFF has the "illegal command" bit
  set), so it fails at step 3 and shows `Err3` instead of `Err2`.
- The design has not been tested on hardware. Its bench is `hvl/sd_reader_tb.sv`.

## Simulation

`hvl/sd_reader_tb.sv` (`make verilator_all`, passes in Verilator 5.48) runs six cards side by side against `hvl/sd_card_model.sv`: SDHC v2, SDSC v2 and v1 cards read block 0; no card, a data error token and a wrong CMD8 echo end in Err1, Err6 and Err2. For each it checks the 74 power-up clocks, the CMD0/CMD8 CRC7s, ACMD41 after CMD55 with HCS only for v2 cards, CMD17 of block 0, no write command, SCLK <= 400 kHz, the command order, the LEDs and the display.
