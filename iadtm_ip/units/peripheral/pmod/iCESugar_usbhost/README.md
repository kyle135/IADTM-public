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
- XInput (Xbox 360 style) pads too: their first interface is vendor class `FF`, subclass
  `5D`, protocol `01`, polled the same way, after the start request they wait for

**Status: Hardware Verified** on the ZedBoard, 2026-12-09, both sockets: a low-speed SNES-style USB
controller enumerates and is polled every 8 ms with no failed polls. Right after plug-in it
ignores the first attempt while it wakes up and answers the next one, 0.3 s after plug-in.
The bench passes in Vivado's xsim. Not yet tried on the board: a full-speed device, a
keyboard or mouse, or two devices at once. An XInput pad (the izdtech AD-T408) works on the
board since 2026-12-25 (below).

Since 2026-12-25 enumeration starts as Windows and Linux do and asks what they ask: the
first device-descriptor read asks for 64 bytes and stops after one packet, a second bus reset
follows a frame later, and after the whole device descriptor come the device qualifier (a
STALL from a full-speed device), the configuration's first 9 bytes and then all of it
(wTotalLength, up to 255), string 0 and the product string, and for HID SET_IDLE(0) and the
report descriptor. **The izdtech AD-T408 works on the board with this** (2026-12-25, an SMS
image: "gamepad looks good", as reported by the user), and the SNES-style controller still
does. The AD-T408 picks its mode from that start: to the old one (an 8-byte first read, no
second reset) it answered as HID `0079:18AE` and sent only its at-rest report; to Linux's it
answers as `0079:18AF` ("ZD-T android"), reads a little, leaves the bus about 0.1 s after
its report descriptor, and comes back about 1.5 s later as an Xbox 360 pad (`045e:028e`),
which the host then enumerates as XInput. Recorded on the PC with `tcpdump -i usbmon0`
(2026-12-25). The longer start does not fit beside the ZedBoard PS1: its rev 1.31 build
with this host did not route (2026-12-25), so the PS1 keeps the older host and the SNES-style
controller.

**New to this, or debugging another interface?** [`doc/USB_BRINGUP.md`](doc/USB_BRINGUP.md)
tells the whole bring-up as an illustrated lesson, with recordings from the board.

## The module

| Part | What it does |
|---|---|
| J1 (2x6 Pmod) | Four signals: both sockets' D+ and D- |
| USB-1 (top socket) | D+ on JC2, D- on JC8 (see [Pin order](#pin-order)) |
| USB-2 (bottom socket) | D+ on JC1, D- on JC7 |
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
| `hvl/usb_hid_dev_model.sv` | Behavioural full/low-speed HID device with fault injection; or (`XINPUT`) an Xbox 360 style pad |
| `hvl/usbh_hid_host_tb.sv` | Self-checking bench: a low-speed keyboard, a full-speed mouse and a full-speed XInput pad |
| `syn/usbhost_zedboard.xdc` | ZedBoard pins: GCLK, BTNC, switches, LEDs, the module on JC |
| `syn/usbhost_zedboard_debug.tcl` | The recorder (`make xilinx_bit ILA=1`) |
| `sw/usb_ila_decode.py` | Recording to USB packets |
| `doc/USB_BRINGUP.md` | The bring-up, as a lesson |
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
| SW4 = 1 | Pin check: both ports idle, LD0-LD3 = JC1-JC4, LD4-LD7 = JC7-JC10 |
| BTNC | Reset |

For a boot keyboard, byte 0 is the modifier keys (bit 1 = left Shift) and byte 2 the
first key code (`a` = 0x04). For a boot mouse, byte 0 is the buttons and bytes 1 and 2
the X and Y movement.

## Controller report

The SNES-style USB controller tested here is a low-speed HID device with no boot protocol
(LD5-LD4 stay off). It sends eight bytes, `7F 7F 00 80 80 0F 00 00` with nothing pressed:

| Byte (SW2-SW0) | Meaning |
|---|---|
| 0 | `00` Left, `7F` centre, `FF` Right |
| 1 | `00` Up, `7F` centre, `FF` Down |
| 5 | bit 7 Y, bit 6 B, bit 5 A, bit 4 X; low half always `F` |
| 6 | bit 5 Start, bit 4 Select, bit 1 R, bit 0 L |

Recorded on the board on 2026-12-09, every button. Other controllers use other layouts: record yours the same way, as
[`doc/USB_BRINGUP.md`](doc/USB_BRINGUP.md#8-the-last-rung-what-the-bytes-mean) explains.

### XInput pads

Many PC pads, such as the izdtech AD-T408 (a PlayStation-shaped pad), are not HID devices
at all: they present themselves as a wired Xbox 360 controller (`045e:028e`), with four
vendor-class interfaces. As read on a PC (`lsusb -v`, 2026-12-20), the AD-T408 is full
speed, has an 8-byte endpoint 0 and a 139-byte configuration; its first interface
(`FF`/`5D`/`01`) has interrupt IN endpoint `0x81` (32 bytes, every 4 ms) and interrupt
OUT endpoint `0x02` (for the LEDs and rumble, unused here). Before the host can see it,
the 64-byte configuration read must reach that endpoint, which it does at byte 35.

After `SET_CONFIGURATION` the host sends the vendor request `C1 01 0100 0000 0014` (read
20 bytes), as Windows and Linux do: some third-party pads send nothing until they get it.
A STALL there is accepted. The pad then reports 20 bytes:

| Byte | Meaning |
|---|---|
| 0, 1 | `00 14`: an input report, 20 bytes (other kinds, such as LED status `01 03`, also arrive on this endpoint) |
| 2 | bit 0 Up, 1 Down, 2 Left, 3 Right, 4 Start, 5 Back, 6 left stick press, 7 right stick press |
| 3 | bit 0 LB, 1 RB, 2 Guide, 4 A, 5 B, 6 X, 7 Y |
| 4, 5 | left and right triggers, 0-255 |
| 6-13 | sticks: left X, left Y, right X, right Y, signed 16 bits, low byte first |

Only the first eight bytes reach `o_report`, so the buttons and triggers but not the
sticks.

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
(or of class `FF`, subclass `5D`, protocol `01`: XInput) and that interface's first
interrupt IN endpoint; `SET_CONFIGURATION`; and, for a boot-subclass interface,
`SET_PROTOCOL(boot)`, or for XInput the vendor request above, where a STALL is accepted. Polling then
sends an IN to the HID endpoint every `bInterval` frames, or every 8 frames if
`bInterval` is longer.

**Errors.** NAKs are retried in the next frame. A time-out, bad packet or unexpected
STALL is counted. Eight failures in a row, or SE0 for 10 µs while nobody is sending
(unplug), send the port back to waiting for a device.

## Pin order

The module numbers its 2x6 header with pin 12 across from pin 1 (GND on 5 and 8,
3.3 V on 6 and 7). The schematic puts J1.1 (USB-2 D-) and J1.2 (USB-1 D-) on the first row,
with each D+ straight across from its D-. On the board the pairs came out exchanged, as if
the two rows were mirrored:

| ZedBoard pin | Signal | Checked |
|---|---|---|
| JC2 | USB-1 D+ | on the board, 2026-12-09 |
| JC8 | USB-1 D- | on the board, 2026-12-09 |
| JC1 | USB-2 D+ | on the board, 2026-12-09 |
| JC7 | USB-2 D- | on the board, 2026-12-09 |
| JC3, JC4, JC9, JC10 | not connected | |

If a device shows up as the wrong speed (LD1) or never enumerates (LD0 flickers), that
socket's D+/D- pair is probably swapped: swap its two lines in the XDC.

## Debugging with the recorder

`make xilinx_bit ILA=1` adds a logic analyser that stores both USB pairs, who is driving
them and the host's state whenever any of them changes. Capture it with
`iadtm_ip/tools/run_xilinx_ila.tcl` (qualifier `r_dbg_chg`) and turn the CSV into packets
with [`sw/usb_ila_decode.py`](sw/usb_ila_decode.py). The commands are in
[`doc/USB_BRINGUP.md`](doc/USB_BRINGUP.md#10-try-it-yourself).

## Limitations

- One device per socket, no hubs (no PRE packets for low-speed devices behind a hub)
- Only the first HID (or XInput) interface and its first interrupt IN endpoint are used;
  for a composite keyboard that is normally the boot keyboard
- XInput: nothing is sent to the OUT endpoint, so the pad's player LEDs keep blinking and
  there is no rumble; the Xbox One protocol (GIP, class `FF`/`47`/`D0`) is not supported
- Reports longer than 64 bytes are not supported; only the first eight bytes reach
  `o_report`
- No remote wake-up, suspend or resume

## Verification

`hvl/usbh_hid_host_tb.sv` runs three ports against the behavioural device:

- **Port A:** a low-speed boot keyboard with an 8-byte endpoint 0. The first IN of
  every control data stage is NAKed, and the first report is sent once with a bad
  CRC16.
- **Port B:** a full-speed boot mouse with a 64-byte endpoint 0. A vendor interface
  with its own interrupt endpoint comes before the HID interface, and `SET_PROTOCOL`
  is STALLed.
- **Port C:** a full-speed XInput pad with the AD-T408's device and configuration
  descriptors byte for byte (139 bytes, longer than the 64 the host reads). The first IN
  of every control data stage is NAKed; reports are 20 bytes.

The bench checks the exact sequence of SETUP packets, the final address and
configuration, the speed and HID protocol found, the XInput start request (once), each
report arriving once and in order, the error counts (1 for the bad CRC, 0 otherwise) and
unplug detection. Run with port C's start request STALLed it still passes; with the host
no longer matching subclass `5D` it fails (2026-12-20).

The bench passes in xsim (2026-12-08; with port C, 2026-12-20). It needs `xelab -timescale 1ns/1ps`. The host's Icarus
Verilog is too old for it, so `make iverilog_all` fails there.
