# Pmod Demo Unit Category

This directory groups small board-level demos that each drive one add-on module
through a Pmod header. It is not a standalone HDL unit; each child directory
has its own file list (`inc/`), constraints (`syn/`), build entry point, and
README. Most also own their RTL (`hdl/`). The two Sipeed units reuse the RTL of
their iCESugar counterparts (see their `NO_HDL.md`).

Each Basys 2 top runs from a 50 MHz `mclk` and drives the Digilent Basys 2's
switches, buttons, LEDs, and seven-segment display. `sipeed_dtx2` and `digilent_kypd`
also have a ZedBoard (Zynq-7000) top, and `sipeed_btn4`, `sipeed_sd_reader`,
`digilent_sd`, `iCESugar_ethernet`, `iCESugar_vga`, `iCESugar_hdmi` and `iCESugar_usbhost` are ZedBoard-only (100 MHz GCLK; the SD top makes 50 MHz with an MMCM). They build with `make xilinx_bit` (Vivado) and load with `make xilinx_program`. Apart from `sipeed_dvi`, which needs a
DCM and ODDR2 cells for its 250 Mbit/s outputs, and `sipeed_sd_reader`'s MMCM, the RTL
uses no vendor primitives. Basys 2 constraints are `syn/<unit>_basys2.ucf`, and
`make xilinx_ise_synth` targets its XC3S100E-4CP132; ZedBoard constraints are
`syn/<top>_zedboard.xdc`. Every unit has a simulation bench
(`make verilator_all`); `sipeed_led8` and `digilent_sd` run the one of the unit they share RTL with. 🔌 marks a unit that has worked on the board; each unit's README records its
hardware results.

| Unit | Add-on module | Header (Basys 2 unless noted) |
| --- | --- | --- |
| [`digilent_da3_wavegen`](digilent_da3_wavegen/README.md) | Digilent PmodDA3 (AD5541A 16-bit DAC) | JD (plugs in) |
| [`iCESugar_sd_reader`](iCESugar_sd_reader/README.md) | iCESugar PMOD-SDCARD (SD card in SPI mode, read only) | JD1-JD4 |
| [`iCESugar_ethernet`](iCESugar_ethernet/README.md) 🔌 | iCESugar PMOD-Ethernet v1.0 (RJ45 jack with magnetics, no PHY), a 12-pin Pmod; 10BASE-T from FPGA pins on the `ethernet` MAC, ZedBoard only | ZedBoard: JB |
| [`iCESugar_microphone`](iCESugar_microphone/README.md) 🔌 | MuseLab PMOD-Microphone v1.0 (MSM261S4030H0R, I2S), a 12-pin Pmod | JD (signal row), JC (power row, optional) |
| [`digilent_oledrgb`](digilent_oledrgb/README.md) 🔌 | Digilent Pmod OLEDrgb (96 x 64 RGB OLED, SSD1331), a 12-pin Pmod | JA (top row), JB (bottom row, jumper wires) |
| [`digilent_da4_wavegen`](digilent_da4_wavegen/README.md) | Digilent Pmod DA4 (AD5628, eight 12-bit DACs) | JC (plugs in) |
| [`digilent_kypd`](digilent_kypd/README.md) 🔌 | Digilent PmodKYPD (16-key hex keypad), a 12-pin Pmod; 🔌 on the ZedBoard | Basys 2: JA (top row), JB (bottom row, jumper wires); ZedBoard: JA |
| [`iCESugar_led8`](iCESugar_led8/README.md) 🔌 | iCESugar PMOD-LED v1.1 (eight LEDs), a 12-pin Pmod | JA (row 1), JB (row 2, jumper wires) |
| [`sipeed_led8`](sipeed_led8/README.md) 🔌 | Sipeed PMOD_LEDx8 (eight LEDs), a 12-pin Pmod; RTL from `iCESugar_led8` | JA (row L7..L1), JB (row L8..L2, jumper wires) |
| [`sipeed_dtx2`](sipeed_dtx2/README.md) 🔌 | Sipeed PMOD-DTx2 (two-digit 7-segment display), a 12-pin Pmod; 🔌 on the ZedBoard (pin order found on the board) | Basys 2: JA, JB (jumper wires); ZedBoard: JA |
| [`sipeed_btn4`](sipeed_btn4/README.md) 🔌 | Sipeed Tang PMOD-BTN (four keys); a PMOD-DTx2 is its display | ZedBoard: JB (keys), JA (DTx2) |
| [`sipeed_dvi`](sipeed_dvi/README.md) 🔌 | Sipeed PMOD DVI (HDMI connector; 640x480 over four TMDS pairs at 250 Mbit/s), a 12-pin Pmod; 🔌 on the ZedBoard | Basys 2: JA (row D2N..CKN), JB (row D2P..CKP), both rows by equal-length jumpers; ZedBoard: JD (plugged straight in) |
| [`sipeed_sd_reader`](sipeed_sd_reader/README.md) 🔌 | Sipeed PMOD_TF-CARD (microSD in SPI mode, read only), ZedBoard only: the iCESugar SD reader's `sd_reader` with a pin search (order found on the board) and a PMOD-DTx2 as its display | ZedBoard: JC (module), JA (DTx2) |
| [`digilent_sd`](digilent_sd/README.md) 🔌 | Digilent PmodSD (microSD in SPI mode, read only), ZedBoard only; the `sipeed_sd_reader` design with its own constraints | ZedBoard: JC (module), JA (DTx2, optional) |
| [`iCESugar_vga`](iCESugar_vga/README.md) | MuseLab/iCESugar PMOD-VGA v1.1 (two 74HCT245s, 4-bit R-2R ladders, DE-15), two 12-pin Pmods; ZedBoard only, 640x480 test patterns also on the on-board VGA port. Simulated; not yet built with Vivado or run | ZedBoard: JA (J2: R, B), JB (J3: G, HS, VS) |
| [`iCESugar_hdmi`](iCESugar_hdmi/README.md) | MuseLab/iCESugar PMOD-HDMI (HDMI connector, AC-coupled, 5 V boost, no HDMI chip), a 12-pin Pmod; ZedBoard only, 640x480 over four TMDS pairs at 250 Mbit/s, SW7 exchanges P and N. Pin order from the v1.1 schematic. Simulated; not yet built with Vivado or run | ZedBoard: JD (plugged straight in) |
| [`iCESugar_usbhost`](iCESugar_usbhost/README.md) | MuseLab/iCESugar PMOD-USBHOST v1.0 (two USB-A sockets, 5 V boost, no USB chip), a 12-pin Pmod; ZedBoard only: a USB 1.1 full/low-speed HID (and XInput pad, in simulation) host in the fabric (`usbh_phy`, `usbh_xact`, `usbh_hid_host`), one port per socket. **Hardware Verified** 2026-12-09 (a low-speed SNES-style USB controller, both sockets); bench passes in xsim. Its [bring-up](iCESugar_usbhost/doc/USB_BRINGUP.md) is written up as an illustrated lesson | ZedBoard: JC |

Vendor schematics and datasheets are not kept in the repository; each unit's
README links to its module's schematic in the
[wuxx/icesugar](https://github.com/wuxx/icesugar/tree/master/schematic) repo.

On the ZedBoard, `iCESugar_vga` (JA, JB) and `iCESugar_usbhost` (JC) can be plugged in
together; `sipeed_dvi` and `iCESugar_hdmi` both use JD.

On the Basys 2, `da3_wavegen`, `sd_reader` and `iCESugar_microphone` all use JD.
`digilent_oledrgb`, `digilent_kypd`, `iCESugar_led8`, `sipeed_led8`, `sipeed_dtx2` and
`sipeed_dvi` all use JA and JB (with the same jumper wiring), so they overlap each other.
To wire two of them at once, move one to a free header and edit its UCF.
