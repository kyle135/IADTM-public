# iCESugar_usbhost: USB 1.1 HID Host in the Fabric with the iCESugar PMOD-USBHOST

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A USB host for the Avnet/Digilent **ZedBoard** (Zynq-7000) built entirely in the
programmable logic: no USB chip, no processor. It plugs a keyboard, mouse or game pad
into the FPGA through a MuseLab/iCESugar **PMOD-USBHOST v1.0** (also sold under other
names, such as FireChip's "PMOD-USBHOST FPGA Expansion Board"), enumerates it, and
shows its HID reports on the LEDs.

- Full speed (12 Mbit/s) and low speed (1.5 Mbit/s) devices, detected automatically
- One device per socket, attached directly (no hubs); both sockets run at once
- Enumeration in hardware: device descriptor, address, configuration descriptor walk,
  configuration, boot protocol
- Interrupt-IN polling of the first HID interface's endpoint, DATA0/DATA1 tracking,
  CRC5/CRC16, NAK, STALL, retries, unplug detection

**Status: not yet built or run.** The RTL, constraints, bench and build entry point
are written. None of it has been through a simulator, Vivado or the board yet: no
simulator was available when it was written. Run `make iverilog_all` first.

## The module

| Part | What it does |
|---|---|
| J1 (2x6 Pmod) | Four signals: both sockets' D+ and D- |
| USB-1 (top socket) | D+ on J1.11, D- on J1.2 |
| USB-2 (bottom socket) | D+ on J1.12, D- on J1.1 |
| U1 ME2188A50 + 22 µH | Boost converter: 5 V VBUS for both sockets from the Pmod's 3.3 V |

There are **no resistors** on the module: no 15 kΩ host pull-downs and no series
resistors. The XDC turns on the pads' pull-downs instead, so an empty socket reads SE0
and a device's 1.5 kΩ pull-up still wins clearly. The D+/D- pads are plain LVCMOS33
outputs while the host sends, and inputs otherwise.

The device's 5 V comes from the Pmod's 3.3 V through the boost converter, so a device
drawing 100 mA takes roughly 170 mA or more from the ZedBoard's 3.3 V Pmod supply. Start
with a plain keyboard or mouse.

## Files

| File | Purpose |
|---|---|
| `hdl/usbh_phy.sv` | Line interface: NRZI, bit stuffing, SYNC/EOP, keep-alive, bus reset; 4x oversampled receive with edge-locked bit recovery |
| `hdl/usbh_xact.sv` | Transactions: SOF, SETUP, OUT, IN; CRC5 and CRC16; handshakes; time-outs |
| `hdl/usbh_hid_host.sv` | One host port: connect detection, bus reset, 1 ms frames, enumeration, HID polling |
| `hdl/usbhost_zedboard.sv` | ZedBoard top: MMCM (48 MHz), two ports, tri-state pads, LEDs |
| `hvl/usb_hid_dev_model.sv` | Behavioural full/low-speed HID device with fault injection |
| `hvl/usbh_hid_host_tb.sv` | Self-checking bench: a low-speed keyboard and a full-speed mouse |
| `syn/usbhost_zedboard.xdc` | ZedBoard pins: GCLK, BTNC, switches, LEDs, the module on JC |
| `doc/pmod-usbhost-v1.0.pdf` | Module schematic ([wuxx/icesugar](https://github.com/wuxx/icesugar/blob/master/schematic/pmod-usbhost-v1.0.pdf)) |
| `inc/iCESugar_usbhost_filelist.mk`, `Makefile` | Build entry points |

## Hardware

- Avnet/Digilent ZedBoard, JTAG over micro-USB J17
- PMOD-USBHOST in **JC**, plugged straight in (JA and JB stay free for the
  [`iCESugar_vga`](../iCESugar_vga/README.md) module)
- A USB keyboard or mouse (a boot-protocol device shows the clearest reports)

## Building and running

```
make iverilog_all     # bench (Icarus Verilog)
make xilinx_bit       # Vivado: synthesis, place and route, timing gate, bitstream
make xilinx_program   # load the bitstream over JTAG
```

| Control | Function |
|---|---|
| SW7 | Port on the LEDs: 0 = USB-1 (top socket), 1 = USB-2 (bottom) |
| SW3 = 0 | Status: LD0 connected, LD1 low speed, LD2 configured, LD3 HID interface found, LD5-LD4 protocol (`01` keyboard, `10` mouse), LD6 toggles on each report, LD7 heartbeat |
| SW3 = 0, SW6 = 1 | The port's failed-transaction count |
| SW3 = 1 | Byte SW2-SW0 of the last report |
| BTNC | Reset |

For a boot keyboard, byte 0 is the modifier keys (bit 1 = left Shift) and byte 2 the
first key code (`a` = 0x04). For a boot mouse, byte 0 is the buttons and bytes 1 and 2
the X and Y movement.

## How the design works

```
             ┌──────────────────────── usbh_hid_host (one per socket) ───────────────────┐
 D+/D- pads  │ usbh_phy                    usbh_xact                 host FSM            │
 ◄──────────►│  48 MHz, tick = 4x bit rate  token + CRC5             detach / reset       │
 (tri-state, │  TX: SYNC, NRZI, stuffing,   DATA0/1 + CRC16          1 ms frames: SOF or  │
  pull-downs)│      EOP, keep-alive, reset  handshakes, time-outs     keep-alive, then one │
             │  RX: 2-flop sync, edge-      IN payload buffer ──────► transaction         │
             │      locked sampling,        (64 bytes)               enumeration steps    │
             │      unstuff, SYNC/EOP                                descriptor walk      │
             └───────────────────────────────────────────────────────── report ──────────┘
```

**Line interface.** The whole port runs on 48 MHz, with a tick at four times the bit
rate (every clock at full speed, every eighth at low speed). The transmitter sends
SYNC, the bytes LSB first with a stuffed 0 after six 1s, NRZI-encoded, then two bit
times of SE0 and one of J before letting go of the pair. The receiver restarts a
four-tick phase counter at every J/K change and samples each bit 2.5 ticks after the
edge before it, so it follows the device's clock with no PLL.

**Transactions.** One request runs one transaction: a token with CRC5, then (SETUP and
OUT) a data packet with CRC16 and the handshake, or (IN) the device's data, NAK or STALL.
Good IN data, checked by the CRC16 residual `0xB001`, is answered with ACK. The host
leaves four bit times between its packets and gives the device 24 bit times to answer.

**Frames.** Every millisecond the port sends a SOF (full speed) or keep-alive EOP (low
speed), then at most one transaction. A transaction can therefore never run into the
next SOF, at the cost of one transaction per frame, which is plenty for a HID device.

**Enumeration.** After a device's pull-up holds for 100 ms, the port resets the bus for
20 ms, sends SOFs for 20 ms, then runs: `GET_DESCRIPTOR(device, 8)` for the endpoint 0
packet size; `SET_ADDRESS(1)` and a 2 ms wait; `GET_DESCRIPTOR(configuration, 64)`,
walked as it arrives for the configuration value, the first interface of class 3 (HID)
and that interface's first interrupt IN endpoint; `SET_CONFIGURATION`; and, for a
boot-subclass interface, `SET_PROTOCOL(boot)`, where a STALL is accepted. Polling then
sends an IN to the HID endpoint every `bInterval` frames, or every 8 frames if
`bInterval` is longer.

**Errors.** NAKs are retried in the next frame. A time-out, bad packet or unexpected
STALL is counted. Eight failures in a row, or SE0 for 10 µs while nobody is sending
(unplug), send the port back to waiting for a device.

## Pin order

The module numbers its 2x6 header with pin 12 across from pin 1 (GND on 5 and 8,
3.3 V on 6 and 7), so its pins 12 and 11 sit on the host's pins 7 and 8. From the
schematic:

| ZedBoard pin | Module pin | Signal |
|---|---|---|
| JC1 | J1.1 | USB-2 D- |
| JC2 | J1.2 | USB-1 D- |
| JC7 | J1.12 | USB-2 D+ |
| JC8 | J1.11 | USB-1 D+ |
| JC3, JC4, JC9, JC10 | J1.3, J1.4, J1.10, J1.9 | not connected |

If a device on one socket shows up as the wrong speed (LD1) or never enumerates while
the other socket works, the D+/D- pair of that socket is probably swapped: swap its two
lines in the XDC.

## Limitations

- One device per socket, no hubs (no PRE packets for low-speed devices behind a hub)
- Only the first HID interface and its first interrupt IN endpoint are used; for a
  composite keyboard that is normally the boot keyboard
- Reports longer than 64 bytes are not supported; only the first eight bytes reach
  `o_report`
- No remote wake-up, suspend or resume

## Verification

`hvl/usbh_hid_host_tb.sv` runs two ports against the behavioural device:

- **Port A:** a low-speed boot keyboard with an 8-byte endpoint 0. The first IN of
  every control data stage is NAKed, and the first report is sent once with a bad
  CRC16.
- **Port B:** a full-speed boot mouse with a 64-byte endpoint 0. A vendor interface
  with its own interrupt endpoint comes before the HID interface, and `SET_PROTOCOL`
  is STALLed.

The bench checks the exact sequence of SETUP packets, the final address and
configuration, the speed and HID protocol found, each report arriving once and in
order, the error counts (1 for the bad CRC, 0 otherwise) and unplug detection.

**Not yet run:** no simulator was available when the bench was written.
