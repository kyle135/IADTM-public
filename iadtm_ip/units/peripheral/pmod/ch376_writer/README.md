# ch376_writer: Basys 2 USB Flash Drive Writer with a CH376S Module

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A test design for the Digilent **Basys 2** (Spartan-3E) FPGA board that writes a
file to a **USB flash drive** through a **CH376S USB host module**. The CH376S
handles USB and the FAT file system itself. The FPGA sends it simple commands
over a serial (UART) link.

Press **BTN0** and the FPGA creates `FPGA.TXT` in the root of the drive,
containing:

```
HELLO FROM BASYS 2
```

The LEDs show which step it is on, and whether it finished or failed.

## Files

| File | Purpose |
|---|---|
| `hdl/ch376_writer.v` | Top module: command ROM, sequencer, button debounce, LEDs |
| `hdl/uart_rx.v`, `hdl/uart_tx.v` | 8N1 UART receiver and transmitter |
| `syn/ch376_writer_basys2.ucf` | Basys 2 pin constraints: clock, BTN0, SW0, CH376S on Pmod JB, LEDs |
| `inc/ch376_writer_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board (powered and programmed over its own USB cable)
- CH376S "U disk read/write" module (blue board, USB-A socket, 2×8 header)
- A 5 V supply for the module. The **+5V pin of the CP2102 adapter** from the
  [UART echo project](../uart_echo/README.md) works well.
- A USB flash drive formatted **FAT32** (or FAT16). exFAT and NTFS won't work.
  A drive of 32 GB or less is the safest choice.
- Female-to-female jumper wires

### About the CH376S module

- **Power:** the module wants **5 V** on its 5V pin. The 5 V goes to the USB
  socket for the flash drive. An onboard **AMS1117 3.3 V regulator** powers the
  CH376S chip itself.
- **Logic level:** because the chip runs at 3.3 V, its TXD and RXD pins are
  3.3 V signals, which match the FPGA directly. **Check this on your board**
  (see "Before you connect" below).
- **Mode jumper:** the module usually ships with a **jumper between TXD and
  GND**. That jumper selects *parallel* mode. **Remove it.** With TXD left high
  at power-up, the CH376S starts in *serial* mode, which is what this design
  uses.
- **Serial settings:** 9600 baud, 8N1 by default. Every command starts with the
  two sync bytes `0x57 0xAB`.

Find the pins labelled **5V, GND, TXD and RXD** on the module's 2×8 header. They
are the only four this design uses.

## Wiring

```
                        CP2102 adapter
   PC USB #1 ═══════  ┌────────────────┐
                      │ +5V        ────┼──────────────┐
                      │ GND        ────┼───────────┐  │
                      │ TXD, RXD, 3V3  │  x        │  │
                      └────────────────┘           │  │
                                                   │  │   (power only)
                      CH376S module                │  │
   USB flash  ═════  ┌────────────────┐            │  │
   drive (FAT32)     │ 5V         ◄───┼────────────┼──┘
                     │ GND        ────┼────────────┤
                     │                │            │
                     │ TXD  (3.3 V) ──┼──────────┐ │
                     │ RXD          ◄─┼────────┐ │ │
                     │ other pins     │  x     │ │ │
                     └────────────────┘        │ │ │
                                               │ │ │
                     Basys 2  Pmod JB          │ │ │
                     ┌────────────────┐        │ │ │
                     │ JB1 (C6) ch_tx ┼────────┘ │ │
                     │ JB2 (B6) ch_rx ◄──────────┘ │
                     │ GND  (pin 5)  ─┼────────────┘
                     └────────────────┘
   PC USB #2 ═══════  Basys 2 USB port (power + Adept programming)

   x = leave unconnected        ► / ◄ = direction of data
```

### Connection table

| From | To | Purpose |
|---|---|---|
| CH376S **TXD** | Basys 2 **JB2** (FPGA pin B6, `ch_rx`) | CH376S → FPGA data |
| CH376S **RXD** | Basys 2 **JB1** (FPGA pin C6, `ch_tx`) | FPGA → CH376S data |
| CH376S **GND** | Basys 2 **JB GND** (pin 5) | Shared ground |
| CH376S **GND** | CP2102 **GND** | Shared ground |
| CH376S **5V** | CP2102 **+5V** | Module power |

**All three grounds (CP2102, CH376S, Basys 2) must be connected together.**

TX and RX are crossed, as with any UART link.

### Pmod JB header map

```
   ┌──────┬──────┬──────┬──────┬──────┬──────┐
   │ JB1  │ JB2  │ JB3  │ JB4  │ GND  │ VCC  │
   │  C6  │  B6  │  C5  │  B7  │      │ 3.3V │
   │ch_tx │ch_rx │      │      │ GND  │      │
   └──────┴──────┴──────┴──────┴──────┴──────┘
     pin1   pin2   pin3   pin4   pin5   pin6
```

Pmod JA stays free, so the CP2102 echo project can stay wired up if you like.
Only the CP2102's +5V and GND pins are used here.

## ⚠️ Before you connect

1. **Remove the TXD–GND jumper** on the CH376S module.
2. **Measure the CH376S TXD voltage.** Power the module with 5 V and GND only,
   with nothing else connected. Measure TXD to GND with a multimeter.
   - **About 3.3 V:** good, wire it straight to JB2.
   - **About 5 V:** your module runs the chip at 5 V. **Don't connect TXD
     directly**, because Spartan-3E pins aren't 5 V tolerant. Put a voltage
     divider in the line: a 1 kΩ resistor from TXD to JB2, and a 2 kΩ resistor
     from JB2 to GND. That brings 5 V down to about 3.3 V. Or use a level
     shifter module.
3. **Never connect 5 V to any Basys 2 Pmod pin.** The Pmod VCC pin (pin 6) is a
   3.3 V *output* from the board. Don't use it to power the CH376S.
4. **Power the CH376S from the CP2102 (or another 5 V supply), not the Basys 2.**
   The Basys 2 doesn't bring 5 V out to its Pmod headers.

## Building and running

1. **Project:** in Xilinx ISE, create a project for your Basys 2's FPGA
   (XC3S100E or XC3S250E, CP132 package), then add the three files in `hdl/`
   and `syn/ch376_writer_basys2.ucf`.
2. **Startup clock:** in *Generate Programming File → Properties → Startup
   Options*, set **FPGA Start-Up Clock** to **JTAG Clock**.
3. **Build** and program the `.bit` file with Digilent **Adept**.
4. Plug the FAT32 flash drive into the CH376S module.
5. Make sure **SW0 is down**, then press **BTN0**.
6. Wait for **LD7** to light (about a second). Move the drive to a PC and open
   `FPGA.TXT`.

Pressing BTN0 again overwrites the file with the same contents.

## Reading the LEDs

**SW0 down: status display**

| LED | Meaning |
|---|---|
| LD7 | Done: file written successfully |
| LD6 | Error: unexpected reply, or no reply within 3 s |
| LD5 | Running |
| LD4 | (unused) |
| LD3–LD0 | Stage number in binary (see table below) |

**SW0 up: debug display.** LD7–LD0 show the last byte the CH376S sent back, in
binary.

### Stages

| # | LD3..0 | CH376S command | Expected reply |
|---|---|---|---|
| 1 | `0001` | `CHECK_EXIST` (0x06) with 0x55 | 0xAA (the byte inverted) |
| 2 | `0010` | `SET_USB_MODE` (0x15) = 6, USB host | 0x51 (`CMD_RET_SUCCESS`) |
| 3 | `0011` | `DISK_CONNECT` (0x30) | 0x14 (`USB_INT_SUCCESS`) |
| 4 | `0100` | `DISK_MOUNT` (0x31) | 0x14 |
| 5 | `0101` | `SET_FILE_NAME` (0x2F) `/FPGA.TXT` | (none) |
| 6 | `0110` | `FILE_CREATE` (0x34) | 0x14 |
| 7 | `0111` | `BYTE_WRITE` (0x3C), length 20 | 0x1E (`USB_INT_DISK_WRITE`) |
| 8 | `1000` | `WR_REQ_DATA` (0x2D), then 20 data bytes | 20 (bytes requested) |
| 9 | `1001` | `BYTE_WR_GO` (0x3D) | 0x14 |
| 10 | `1010` | `FILE_CLOSE` (0x36) with 1 = update size | 0x14 |

After `SET_USB_MODE`, the design waits 0.5 s and ignores anything received.
That gives the flash drive time to start up, and discards the `USB_INT_CONNECT`
(0x15) notice the CH376S sends when it sees a drive.

## How the design works

```
         ┌──────────────────────────── ch376_writer ─────────────────────────────┐
 BTN0 ──►│ debounce ─► go ─┐                                                     │
         │                 ▼                                                     │
         │        ┌─────────────────┐  pc   ┌──────────────┐                     │
         │        │   sequencer     ├──────►│ command ROM  │                     │
         │        │   (FSM)         │◄──────┤ op + byte    │                     │
         │        └──┬───────────▲──┘       └──────────────┘                     │
         │   tx_data │           │ rx_data                                       │
         │           ▼           │                                               │
         │     ┌──────────┐ ┌──────────┐                                         │
 ch_tx ◄─┼─────┤ UART TX  │ │ UART RX  │◄────────────────────────────────────────┼── ch_rx
         │     └──────────┘ └──────────┘                                         │
         │        stage / status / last byte ───────────────────────────────────►┼── LEDs
         └───────────────────────────────────────────────────────────────────────┘
```

- **Command ROM:** the whole job is a list of steps. Each step is an operation
  plus a byte:
  - `SEND`: send the byte to the CH376S
  - `EXPECT`: wait for a reply byte and check it matches
  - `FLUSH`: wait 0.5 s and throw away whatever arrives
  - `STAGE`: update the stage number on the LEDs
  - `END`: finished
- **Sequencer:** steps through the ROM. Any wrong reply, or no reply within 3 s,
  stops it with the error LED on.
- **UARTs:** the same 8N1 receiver and transmitter as the CP2102 echo project,
  at 9600 baud.

### Changing the file name or contents

Edit the `rom` function in `hdl/ch376_writer.v`:

- **File name:** stage 5. Use an uppercase 8.3 name (e.g. `LOG.TXT`), keep the
  leading `/` (0x2F) and the trailing `0x00`.
- **Contents:** stage 8. Change the data bytes. Also update the length in stage
  7 (`BYTE_WRITE`) and the expected reply in stage 8. Up to 255 bytes fits in
  one `WR_REQ_DATA` request.

Renumber the ROM addresses if you add or remove steps (7 address bits allow up
to 128 entries).

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Error at stage 1, debug LEDs all off | No reply. Check the TX/RX crossover and ground. Make sure the TXD–GND jumper is removed. |
| Error at stage 1, other value | Baud rate mismatch, or the module is in the wrong mode |
| Error at stage 3 | No flash drive, or the drive is not getting 5 V |
| Error at stage 4 | Drive not FAT16/FAT32, or slow to mount. Press BTN0 again. Some drives need a second try. |
| Error at stage 6 | Drive is write-protected or full |
| Nothing happens on BTN0 | Bitstream not loaded, or the startup clock is not set to JTAG Clock |
| File is empty on the PC | `FILE_CLOSE` failed (stage 10). Don't unplug the drive while LD5 is lit. |

Reply codes shown on the debug LEDs (SW0 up):

| Code | Name | Meaning |
|---|---|---|
| 0x14 | `USB_INT_SUCCESS` | Success |
| 0x15 | `USB_INT_CONNECT` | Drive plugged in |
| 0x16 | `USB_INT_DISCONNECT` | Drive removed |
| 0x1E | `USB_INT_DISK_WRITE` | Ready for write data |
| 0x1F | `USB_INT_DISK_ERR` | Drive error (try mounting again) |
| 0x42 | `ERR_MISS_FILE` | File not found |
| 0x51 | `CMD_RET_SUCCESS` | Command accepted |
| 0x5F | `CMD_RET_ABORT` | Command failed |

## Notes

- The pin numbers in `syn/ch376_writer_basys2.ucf` match the repository's Basys 2
  constraints, [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
- `make xilinx_ise_synth` synthesizes the design with ISE 14.7 XST for the
  board's XC3S100E-4CP132. On 2026-11-13 the full ISE flow (XST through
  BitGen, with the UCF) placed and routed it in 172 of 960 slices and 1 of 4 block RAMs (the command ROM), with
  a worst path of 13.1 ns against the 20 ns clock constraint.
- The CH376S command codes and reply sequence follow the WCH CH376 datasheet
  and common Arduino examples.
- The design has not been simulated or tested on hardware.
- CH376S modules vary between sellers. Confirm your module's pin labels, mode
  jumper and TXD voltage before wiring.
