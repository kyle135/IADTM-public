# iCESugar_ethernet: 10BASE-T from FPGA Pins with the iCESugar PMOD-Ethernet

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

A ZedBoard (Zynq-7000) test that puts the FPGA on an Ethernet cable with no PHY chip.
The MuseLab/iCESugar **PMOD-Ethernet v1.0** is only an RJ45 jack with built-in
magnetics (HanRun HR911130A). Its four twisted pairs go straight to the Pmod pins, so
the FPGA does the PHY's job itself, at **10BASE-T** (Manchester coding, 10 Mbit/s):

- It answers **ARP** and **ping** for `192.168.10.2` (MAC `02:49:41:44:54:4D`).
- With SW0 up, it sends a **UDP broadcast** to port 5000 every second with its
  counters.
- It sends **link pulses** every 16 ms, so the PC reports a 10 Mbit/s half-duplex
  link.

**Status: Hardware Verified** on the ZedBoard, 2026-12-05, cabled straight to a PC's
port (Realtek, Linux r8169 driver, auto MDI-X). The PC reported a 10 Mbit/s half-duplex
link and pinged the board with no loss, both with the first version (its own framing)
and with the current one, built on the repository's [`ethernet`](../../../ethernet/README.md)
MAC. See [Result](#result). Also Simulation Verified (`make iverilog_all`).

## Block diagram

```
 ┌───────────────────────────────────────────────────────────────────────┐
 │ PC: Ethernet port, 192.168.10.1/24, auto MDI-X, 10 Mbit/s half duplex │
 └───────────────▲────────────────────────────────────────┬──────────────┘
                 │ RJ45 pins 1/2                          │ RJ45 pins 3/6
 ┌───────────────┴────────────────────────────────────────▼──────────────┐
 │ iCESugar PMOD-Ethernet v1.0: HR911130A jack + magnetics, no PHY       │
 └───────────────▲────────────────────────────────────────┬──────────────┘
                 │ MDI0: JB4 (+), JB10 (-)                │ MDI1: JB9 (RD+), JB3 (RD-)
═════════════════╪════════════════════════════════════════╪═══════════════════════════
                 │  ZedBoard XC7Z020 · eth10_zedboard     │
 ┌───────────────┴───────────────┐      ┌─────────────────▼──────────────┐
 │ eth10_tx               (PHY)  │      │ 2-flop synchronisers           │
 │  800 ns byte slots            │      │  pad pull-up / pull-down bias  │
 │  Manchester, TP_IDL 300 ns    │      ├────────────────────────────────┤
 │  link pulse every 16 ms       │      │ eth10_rx               (PHY)   │
 │  SW1: swap polarity           │      │  Manchester decode, SFD lock   │
 └───────────────▲───────┬───────┘      │  link pulse detect             │
                 │       │              │  SW2: swap polarity            │
                 │       │              └─────────────────┬──────────────┘
  gmii_txd[7:0], │       │ gmii_tx_ce                     │ gmii_rxd[7:0], gmii_rx_dv,
      gmii_tx_en │       │ (once per 800 ns)              │ gmii_rx_ce
 ┌───────────────┴───────▼────────────────────────────────▼──────────────┐
 │ ethernet_mac                                  (units/ethernet)        │
 │  TX: preamble + SFD, pad to 60 bytes, FCS, 12-byte IFG                │
 │  RX: SFD, FCS check and strip, 64-1522 bytes, 64-entry FIFO           │
 └───────────────▲────────────────────────────────────────┬──────────────┘
                 │ axis_tx: tdata, tvalid,                │ axis_rx: tdata, tvalid,
                 │          tready, tlast                 │          tlast, tuser (bad)
 ┌───────────────┴────────────────────────────────────────▼──────────────┐
 │ eth10_responder                                         (host)        │
 │  2 KB frame buffer + 42-byte header registers                         │
 │  ARP reply and ICMP echo reply for 192.168.10.2                       │
 │  UDP beacon to port 5000 every second (SW0)                           │
 │  frame and reply counters ──► LD0-LD7                                 │
 └───────────────────────────────────────────────────────────────────────┘
```

The FPGA side runs on the 100 MHz GCLK alone; the two receive wires are
synchronised to it. The MAC's GMII side normally moves a byte every clock. Its `gmii_tx_ce` and
`gmii_rx_ce` clock enables, added for this design, let the PHY pace it at one byte
every 800 ns.

## Files

| File | Purpose |
|---|---|
| `hdl/eth10_tx.sv` | Transmit PHY: 800 ns byte slots and the MAC's `gmii_tx_ce`, Manchester, TP_IDL, link pulses; P/N outputs |
| `hdl/eth10_rx.sv` | Receive PHY: line level from both wires, Manchester decoding, SFD lock, link pulse detection; GMII bytes with `gmii_rx_ce` |
| `hdl/eth10_responder.sv` | Host on the MAC's AXI-Stream: 2 KB frame buffer, ARP and ICMP echo replies, UDP beacon, counters |
| `hdl/eth10_zedboard.sv` | ZedBoard top: PHY, MAC and host; synchronisers, switches, status LEDs |
| `../../../ethernet/hdl/ethernet_mac.sv` | The MAC (from the file list; not copied) |
| `hvl/eth10_zedboard_tb.sv` | Self-checking bench that plays the PC |
| `syn/eth10_zedboard.xdc` | ZedBoard pins: GCLK, switches, LEDs, the module on JB |
| `doc/pmod-ethernet-v1.0.pdf` | Module schematic ([wuxx/icesugar](https://github.com/wuxx/icesugar/blob/master/schematic/pmod-ethernet-v1.0.pdf)) |
| `inc/iCESugar_ethernet_filelist.mk`, `Makefile` | Build entry points |

## The module

From the schematic: header J1 (2 × 6) and an HR911130A jack with magnetics, Bob Smith
termination (75 Ω, 1000 pF / 2 kV) and two LEDs. The LEDs aren't wired to the header.
The transformer centre taps on the header side go to ground through 0.1 µF.

| Module J1 | Signal | RJ45 | ZedBoard (plugged straight in) |
|---|---|---|---|
| 1 | MDI3+ | 7 | JB1 (unused) |
| 2 | MDI2+ | 4 | JB2 (unused) |
| 3 | MDI1+ | 3 | **JB3: receive (RD−, see below)** |
| 4 | MDI0+ | 1 | **JB4: transmit +** |
| 5, 8 | GND | | GND |
| 6, 7 | 3V3 | | VCC |
| 9 | MDI0− | 2 | **JB10: transmit −** |
| 10 | MDI1− | 6 | **JB9: receive (RD+, see below)** |
| 11 | MDI2− | 5 | JB8 (unused) |
| 12 | MDI3− | 8 | JB7 (unused) |

J1 numbers its bottom row from the other end (12 sits under 1), so each pair's two
wires sit one above the other on the Pmod: MDI0 on JB4/JB10, MDI1 on JB3/JB9.

**Receive polarity:** on the board, the PC's signal arrived inverted on MDI1+/MDI1−.
Every frame failed its FCS until SW2 swapped the pair. The constraints therefore take
RD+ from JB9 and RD− from JB3, so the test works with every switch down; SW2 swaps them
back. Transmit polarity needed no change.

This board is an MDI port: it transmits on RJ45 pins 1/2 and receives on 3/6, like a
PC. A PC port with auto MDI-X (almost all of them) sorts that out. Otherwise use a
crossover cable.

## Electrical

**Transmit:** two LVCMOS33 outputs, the minus wire the inverse of the plus wire:
positive (1, 0), negative (0, 1), idle (0, 0). Driving both low at idle keeps DC out
of the winding. The drive is 12 mA with slow slew, giving roughly ±2 V across the PC's
100 Ω, against 2.2–2.8 V in the spec. There is no output filter, so the harmonics are
above what the standard allows; that is fine for a bench test.

**Receive:** the pair is AC-coupled to ground at the centre tap and swings about
±2.5 V around 0 V, which would drive the FPGA pins below ground. In the design:

- JB3 has the pad's pull-up and JB9 its pull-down. The transformer winding joins
  them at DC, so the whole pair sits near mid-supply, and each wire swings about
  ±1.25 V around it, inside the rails.
- Each wire is read by an ordinary LVCMOS33 input. The line counts as positive when
  JB3 reads 1 and JB9 reads 0, and the other way round for negative. When they read
  the same (idle, or one wire switching a moment before the other), the last level is
  held.

**Recommended: a 100 Ω resistor across JB3 and JB9** (module J1 pins 3 and 10,
which sit one above the other). It terminates the pair the way a PHY would. Without
it the PC's signal roughly doubles at the open end, and the pins swing a little past
the rails, held by the clamp diodes, with the PC's output resistance limiting the
current to a few mA. The board test below ran **without** it, on a short cable, with
no errors. It's still worth fitting for anything long-term. Any small resistor works:
solder it on the back of J1, or put it between the module and the header.

## Building and running

1. `make iverilog_all` runs the bench (about 6 s).
2. `make xilinx_bit` builds with Vivado and `make xilinx_program` loads it over JTAG.
   Vivado 2024.2: 1,269 LUTs, 1,097 flip-flops, half a block RAM; timing met at
   100 MHz (setup slack 2.17 ns, hold 0.102 ns).
3. Give the PC's Ethernet port the static address `192.168.10.1/24`
   (`sudo ip addr add 192.168.10.1/24 dev <port>`), then connect the cable.
4. All switches down: `ping 192.168.10.2`. With SW0 up, read the beacon with any UDP
   listener on port 5000.

## Result

ZedBoard, the module plugged straight into JB, a short patch cable to a Linux PC
(static `192.168.10.1/24`), no termination resistor fitted:

| Check | Result |
|---|---|
| Link | PC reports 10 Mbit/s half duplex (from the link pulses) |
| Beacon (SW0 up) | One frame a second, decoded by the PC's UDP stack; PC NIC: 0 receive, CRC or frame errors |
| First receive attempt | All 111 frames from the PC failed the FCS: receive polarity reversed |
| SW2 up (polarity swapped) | ARP answered; 210 / 210 pings of 56, 512 and 1472 bytes (1514-byte frames) |
| Receive pins swapped in the XDC, all switches down | 300 / 300 pings of 56, 1000 and 1472 bytes; FPGA bad-frame count unchanged throughout |
| Round trip | 0.22 ms (56 bytes), 1.74 ms (1000), 2.50 ms (1472) |

The FPGA's own counts, from the beacon, after the last run: 207 good frames, 3 bad (all
while SW2 was being switched), 2 ARP replies, 200 ping replies.

**Current version** (PHY + `ethernet_mac` + host), same setup, all switches down except
SW0: link at 10 Mbit/s half duplex; 150 / 150 pings of 56, 1000 and 1472 bytes (round
trip 0.23, 1.74 and 2.50 ms); the FPGA counted 163 good frames and 0 bad, 1 ARP reply
and 150 ping replies; the PC's NIC counted no receive or CRC errors.

## Controls

| Control | Function |
|---|---|
| SW0 | Send the beacon (UDP broadcast, port 5000) every second |
| SW1 | Swap the transmit polarity (module's rows the other way round) |
| SW2 | Swap the receive polarity |
| LD0 | Heartbeat (about 0.75 Hz) |
| LD1 | Link pulses or any activity from the PC in the last 50 ms |
| LD2 | Receiving (stretched to 50 ms) |
| LD3 | Good frame received |
| LD4 | Bad frame received (the MAC's `tuser`: FCS or length) |
| LD5 | ARP reply sent |
| LD6 | Ping reply sent |
| LD7 | Frame sent (reply or beacon) |

The beacon's 20-byte payload is `IADTM10T`, a 32-bit sequence number, then 16-bit
counts of good frames, bad frames, ARP replies and ping replies, all big endian. In
Wireshark it shows as UDP 192.168.10.2:5000 → 255.255.255.255:5000.

## How the design works

**Transmit (`eth10_tx`):** at 100 MHz a half bit is 5 clocks, a byte slot 80. The
slots run freely. On the last clock of each slot the PHY strobes the MAC's
`gmii_tx_ce` and takes the byte the MAC presented at the previous strobe, then sends it
during the next slot, LSB first. The MAC supplies the preamble (7 × `0x55`), SFD
(`0xD5`), padding and FCS; its 12-byte IFG becomes 9.6 µs, which is what 10BASE-T
needs. Manchester per IEEE 802.3: the first half of a cell is the complement of the
bit, the second half the bit. After the last byte the line stays positive for 300 ns
(TP_IDL), then goes idle. While idle, a 100 ns positive link pulse goes out at the
start of a slot every 16 ms. The PC sees link pulses and no autonegotiation bursts, so
by parallel detection it picks 10 Mbit/s half duplex.

**Receive (`eth10_rx`):** after a mid-bit transition, transitions are ignored for 70 ns.
The next one is the next mid-bit (100 ns later), and the bit is the level after it.
No mid-bit for 150 ns ends the carrier. A carrier starts at the first sample where the
wires differ, without counting an edge, so the first preamble transition is caught.
After 8 alternating preamble bits, two ones in a row mark the end of the SFD. A
carrier that starts positive with at most one transition is a link pulse. Towards the
MAC, the PHY presents `0x55` and `0xD5` on two `gmii_rx_ce` strobes at the SFD (the
MAC's receive framing looks for them), then one strobe per byte, then one strobe with
`gmii_rx_dv` low when the carrier ends.

**MAC (`ethernet_mac`):** CRC-32 FCS (polynomial `0xEDB88320`), checked and stripped
on receive with the 64–1518-byte limits (1522 with a VLAN tag); a bad frame is marked
with `tuser` on its last byte. On transmit it adds the preamble and SFD, pads to 60
bytes and appends the FCS.

**Responder (`eth10_responder`):** it always accepts the MAC's receive stream. Each
frame goes into a 2 KB buffer and its first 42 bytes into registers. A good frame
(`tuser` clear) is classified from the registers:

- **ARP request** for `192.168.10.2`: an ARP reply (42 bytes; the MAC pads it).
- **ICMP echo request** to our MAC and IP (IHL 5, not fragmented): the frame sent
  back with the MACs and IPs swapped and type 0. The ICMP checksum gets +`0x0800` with
  end-around carry. The IP checksum is unchanged, because swapping the addresses
  doesn't change the sum.

Replies are built byte by byte from the registers and the buffer, on the MAC's
transmit stream. A frame is started only after the line has been quiet for 12 µs.
While a reply waits or goes out, new frames are counted but not stored.

## Simulation

`hvl/eth10_zedboard_tb.sv` plays the PC. Into the receive pair it sends
Manchester frames from its own encoder, with the bit period 0.05% long, ±3 ns of
random jitter on every transition, P and N switching 2 ns apart, and both wires
reading 1 between frames. It decodes the transmit pair by sampling the middle of each
half bit. It checks that each cell's halves are complementary, and checks the
preamble, the SFD, TP_IDL (300 ns), and each FCS. The bench's CRC is first checked
against the CRC-32 check value (`0xCBF43926`).

| Check | Result |
|---|---|
| Link pulses out: 100 ns, every `NLP_PERIOD` | 32.0 µs (bench setting, 40 byte slots) |
| Link pulses in light LD1 and aren't counted as frames | pass |
| ARP request for 192.168.10.2 | reply matches byte for byte |
| ARP request for 192.168.10.3 | ignored |
| Ping, 56 bytes | echo matches (ICMP checksum recomputed in the bench) |
| Ping with a bad FCS | ignored, counted as bad (the MAC's `tuser`) |
| Ping, 1000 bytes | echo matches |
| Both polarity switches, with the bench's pairs swapped | echo matches |
| Beacon: addresses, ports, lengths, IP checksum, counters, sequence | pass |

## Notes

- 100BASE-TX can't be done this way: it needs a three-level line driver and analog
  equalisation.
- Receive works on short cables. The decision point is the inputs' switching
  threshold, around the bias the pulls set, and a long cable's smaller,
  slower-edged signal will meet it less cleanly. There is no squelch: an idle line
  that hovers right at the threshold can produce noise carriers. Those fail the SFD
  or FCS check and are dropped.
- Only half duplex, with no collision detection. The PC waits for each reply, so
  ping and ARP don't collide; the beacon waits for a quiet line.
