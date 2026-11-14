# uart_echo: Basys 2 UART Echo with a CP2102 USB-to-TTL Adapter

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A small test design for the Digilent **Basys 2** (Spartan-3E) FPGA board. It talks
to a PC through a **CP2102 USB-to-TTL serial adapter**. Every character you type in
a serial terminal is sent back to you, and its ASCII code is shown in binary on
LED7–LED0.

The Basys 2's own USB port is only for programming the FPGA and can't carry serial
data, so an external adapter is needed.

## Files

| File | Purpose |
|---|---|
| `hdl/uart_echo.v` | Verilog top module: UART receiver, one-byte buffer, UART transmitter |
| `syn/uart_echo_basys2.ucf` | Basys 2 pin constraints: clock, UART pins on Pmod JA, LEDs |
| `inc/uart_echo_filelist.mk`, `Makefile` | Repository build entry point (`make xilinx_ise_synth`) |
| `README.md` | This file |

## Hardware

- Digilent Basys 2 board (powered and programmed over its own USB cable)
- CP2102 USB-to-TTL module (USB type-A plug, 6-pin header)
- 3 female-to-female jumper wires

### CP2102 module pinout

| Pin | Function |
|---|---|
| A12 | NC (not connected) |
| A13 | +3V3 output (75 mA max) |
| C13 | **TXD**: serial data out of the adapter |
| C12 | **RXD**: serial data into the adapter |
| GND | Ground |
| +5V | USB 5 V output (500 mA max) |

## Wiring

Only **three wires** are needed: TX, RX and ground.

```
     PC                  CP2102 module                     Basys 2
 ┌─────────┐        ┌─────────────────────┐          ┌──────────────────────┐
 │         │  USB   │                     │          │   Pmod JA            │
 │ USB #1  ├────────┤ USB-A               │          │                      │
 │         │        │          A12 NC   ──┼─ x       │                      │
 │         │        │          A13 +3V3 ──┼─ x       │                      │
 │         │        │          C13 TXD  ──┼─────────►│ JA2  (A3)  rx        │
 │         │        │          C12 RXD  ◄─┼──────────┤ JA1  (B2)  tx        │
 │         │        │          GND      ──┼──────────┤ GND  (pin 5)         │
 │         │        │          +5V      ──┼─ x       │                      │
 │         │        └─────────────────────┘          │                      │
 │         │                                         │                      │
 │ USB #2  ├─────────────────────────────────────────┤ USB (power + Adept   │
 │         │                                         │      programming)    │
 └─────────┘                                         └──────────────────────┘

   x = leave unconnected        ► = direction of data
```

### Connection table

| CP2102 pin | Wire | Basys 2 Pmod JA | FPGA pin | Verilog signal |
|---|---|---|---|---|
| C13 **TXD** | ──► | **JA2** | A3 | `rx` (input) |
| C12 **RXD** | ◄── | **JA1** | B2 | `tx` (output) |
| **GND** | ─── | **GND** (pin 5) | — | — |
| A13 +3V3 | — | *not connected* | — | — |
| +5V | — | *not connected* | — | — |
| A12 NC | — | *not connected* | — | — |

TX and RX are **crossed**: the adapter's transmit pin goes to the FPGA's receive
input, and the FPGA's transmit output goes to the adapter's receive pin.

### Pmod JA header map

Looking at the JA connector on the edge of the board:

```
   ┌──────┬──────┬──────┬──────┬──────┬──────┐
   │ JA1  │ JA2  │ JA3  │ JA4  │ GND  │ VCC  │
   │  B2  │  A3  │  J3  │  B5  │      │ 3.3V │
   │  tx  │  rx  │      │      │ GND  │      │
   └──────┴──────┴──────┴──────┴──────┴──────┘
     pin1   pin2   pin3   pin4   pin5   pin6
```

Pin 5 is GND and pin 6 is 3.3 V. **Connect the ground wire to pin 5, not pin 6.**

## ⚠️ Safety notes

- **Never connect +5V to the board.** Spartan-3E I/O pins are not 5 V tolerant.
  The CP2102's TXD/RXD signals are already 3.3 V, so they connect directly with no
  level shifter.
- **Don't connect +3V3 either.** The Basys 2 has its own 3.3 V supply from its USB
  cable. Joining two 3.3 V supplies can make them fight, and 75 mA is far too
  little to run the board anyway.
- **Ground must be shared.** Without a common GND the serial signals have no
  reference and the link won't work reliably.

## Building and running

1. **Driver:** install the Silicon Labs CP210x VCP driver if your PC doesn't see the
   adapter. It appears as a COM port on Windows (check Device Manager) or as
   `/dev/ttyUSB0` on Linux.
2. **Project:** in Xilinx ISE, create a project for your Basys 2's FPGA
   (XC3S100E or XC3S250E, CP132 package), then add `hdl/uart_echo.v` and
   `syn/uart_echo_basys2.ucf`.
3. **Startup clock:** in *Generate Programming File → Properties → Startup Options*,
   set **FPGA Start-Up Clock** to **JTAG Clock**.
4. **Build:** run *Generate Programming File* to produce `uart_echo.bit`.
5. **Program:** download the `.bit` file to the board with Digilent **Adept**.
6. **Terminal:** open PuTTY, Tera Term, `screen`, etc. on the adapter's port:

   | Setting | Value |
   |---|---|
   | Baud rate | 9600 |
   | Data bits | 8 |
   | Parity | None |
   | Stop bits | 1 |
   | Flow control | None |

   On Linux: `screen /dev/ttyUSB0 9600`

7. **Test:** type a character. It should come back in the terminal, and the LEDs
   should show its ASCII code. Typing `A` (0x41) lights `0100 0001`, which is
   LED6 and LED0.

## How the design works

```
          ┌─────────────────────────── uart_echo ───────────────────────────┐
   rx ───►│ 2-FF sync ─► UART RX ──rx_done──► 1-byte buffer ──► UART TX ─────┼──► tx
          │                         │                                       │
          │                         └──────────────► led[7:0] ──────────────┼──► LEDs
          └─────────────────────────────────────────────────────────────────┘
                        clock: mclk (50 MHz), DIV = 50,000,000 / 9600 = 5208
```

- **Synchronizer:** two flip-flops on `rx` protect against metastability, since
  the incoming signal isn't related to the FPGA clock.
- **Receiver:** waits for a falling edge (start bit), waits half a bit time to
  reach the middle of that bit, then samples 8 data bits LSB-first, one bit time
  apart, and checks for a high stop bit.
- **Buffer:** holds one received byte so it isn't lost if the transmitter is
  still busy with the previous one.
- **Transmitter:** sends a 10-bit frame (start `0`, 8 data bits LSB-first,
  stop `1`). The line idles high.

### Changing the baud rate or clock

Both are parameters at the top of `hdl/uart_echo.v`:

```verilog
parameter CLK_HZ = 50_000_000,
parameter BAUD   = 9600
```

For example, set `BAUD = 115200` for faster serial, and match it in your terminal.
If your Basys 2's clock jumper is set to 25 or 100 MHz instead of the default
50 MHz, change `CLK_HZ` to match, and update the `PERIOD` constraint in the UCF.

## Troubleshooting

| Symptom | Likely cause |
|---|---|
| Nothing comes back, LEDs don't change | TX and RX swapped, or GND not connected |
| LEDs change but nothing comes back | Adapter RXD not connected to JA1 |
| Garbled characters | Baud rate mismatch, or `CLK_HZ` doesn't match the board clock |
| No COM port appears | CP210x driver not installed, or a charge-only USB cable/port |
| Design doesn't start after programming | Startup clock not set to JTAG Clock |

## Notes

- The pin numbers in `syn/uart_echo_basys2.ucf` match the repository's Basys 2
  constraints, [`basys2.ucf`](../../../../../iadtm_fpga/xilinx/basys2_xc3s100e/basys2.ucf).
- `make xilinx_ise_synth` synthesizes the design with ISE 14.7 XST for the
  board's XC3S100E-4CP132. On 2026-11-13 the full ISE flow (XST through
  BitGen, with the UCF) placed and routed it in 73 of 960 slices, with
  a worst path of 8.2 ns against the 20 ns clock constraint.
- The design has not been simulated or tested on hardware.
