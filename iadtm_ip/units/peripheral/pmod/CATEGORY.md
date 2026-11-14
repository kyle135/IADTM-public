# Pmod Demo Unit Category

This directory groups small board-level demos that each drive one add-on module
through a Pmod header. It is not a standalone HDL unit; each child directory
owns its RTL (`hdl/`), file list (`inc/`), constraints (`syn/`), build entry
point, and README.

Each top runs from a 50 MHz `mclk` and drives the Digilent Basys 2's switches,
buttons, LEDs, and seven-segment display. The RTL uses no vendor primitives, but
the only constraints so far are for the Basys 2 (`syn/<unit>_basys2.ucf`), and
`make xilinx_ise_synth` targets its XC3S100E-4CP132. None of the units has a
simulation bench, and none has been tested on hardware.

| Unit | Add-on module | Basys 2 header |
| --- | --- | --- |
| [`uart_echo`](uart_echo/README.md) | CP2102 USB-to-TTL serial adapter | JA1-JA2 |
| [`ch376_writer`](ch376_writer/README.md) | CH376S USB host module (writes a file to a FAT flash drive) | JB1-JB2 |
| [`da3_wavegen`](da3_wavegen/README.md) | Digilent PmodDA3 (AD5541A 16-bit DAC) | JB (plugs in) |
| [`joystick_xy`](joystick_xy/README.md) | KY-023 joystick through a Digilent Pmod AD1 (AD7476A ADCs) | JC (Pmod AD1), JD1 (button) |
| [`sd_reader`](sd_reader/README.md) | iCESugar PMOD-SDCARD (SD card in SPI mode, read only) | JD1-JD4 |
| [`digilent_oledrgb`](digilent_oledrgb/README.md) | Digilent Pmod OLEDrgb (96 x 64 RGB OLED, SSD1331), a 12-pin Pmod | JA (top row), JB (bottom row, jumper wires) |
| [`digilent_da4_wavegen`](digilent_da4_wavegen/README.md) | Digilent Pmod DA4 (AD5628, eight 12-bit DACs) | JC (plugs in) |

`ch376_writer` and `da3_wavegen` both use JB, and `joystick_xy` and `sd_reader`
both use JD. `digilent_oledrgb` uses JA and JB, so it overlaps `uart_echo`,
`ch376_writer` and `da3_wavegen`. `digilent_da4_wavegen` and `joystick_xy` both
use JC. To wire two of them at once, move one to a free header and edit its
UCF.
