# SPDX-License-Identifier: CERN-OHL-P-2.0
# Author: Kyle D. Gilsdorf
# Avnet/Digilent ZedBoard (xc7z020clg484-1) constraints for hdl/usbhost_zedboard.sv:
# MuseLab/iCESugar PMOD-USBHOST v1.0 in JC. Pin sites from the ZedBoard master XDC
# (https://github.com/Digilent/digilent-xdc/blob/master/Zedboard-Master.xdc) and this
# repository's other ZedBoard constraints. JC is in bank 13, fixed at 3.3 V; the LEDs
# are in bank 33 (3.3 V); the switches and buttons run from VADJ, 1.8 V with jumper
# J18 in its default position.

## Clock: 100 MHz GCLK
set_property -dict { PACKAGE_PIN Y9   IOSTANDARD LVCMOS33 } [get_ports { i_clk_100 }]
create_clock -period 10.000 -name gclk [get_ports { i_clk_100 }]
# The MMCM's 48 MHz output clock is derived by Vivado from gclk.

## BTNC: reset (bank 34, VADJ)
set_property -dict { PACKAGE_PIN P16  IOSTANDARD LVCMOS18 } [get_ports { i_btn_c }]

## Switches (bank 35, VADJ)
set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[0] }]
set_property -dict { PACKAGE_PIN G22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[1] }]
set_property -dict { PACKAGE_PIN H22  IOSTANDARD LVCMOS18 } [get_ports { i_sw[2] }]
set_property -dict { PACKAGE_PIN F21  IOSTANDARD LVCMOS18 } [get_ports { i_sw[3] }]
set_property -dict { PACKAGE_PIN H19  IOSTANDARD LVCMOS18 } [get_ports { i_sw[4] }]
set_property -dict { PACKAGE_PIN H18  IOSTANDARD LVCMOS18 } [get_ports { i_sw[5] }]
set_property -dict { PACKAGE_PIN H17  IOSTANDARD LVCMOS18 } [get_ports { i_sw[6] }]
set_property -dict { PACKAGE_PIN M15  IOSTANDARD LVCMOS18 } [get_ports { i_sw[7] }]

## LEDs LD0-LD7 (bank 33)
set_property -dict { PACKAGE_PIN T22  IOSTANDARD LVCMOS33 } [get_ports { o_led[0] }]
set_property -dict { PACKAGE_PIN T21  IOSTANDARD LVCMOS33 } [get_ports { o_led[1] }]
set_property -dict { PACKAGE_PIN U22  IOSTANDARD LVCMOS33 } [get_ports { o_led[2] }]
set_property -dict { PACKAGE_PIN U21  IOSTANDARD LVCMOS33 } [get_ports { o_led[3] }]
set_property -dict { PACKAGE_PIN V22  IOSTANDARD LVCMOS33 } [get_ports { o_led[4] }]
set_property -dict { PACKAGE_PIN W22  IOSTANDARD LVCMOS33 } [get_ports { o_led[5] }]
set_property -dict { PACKAGE_PIN U19  IOSTANDARD LVCMOS33 } [get_ports { o_led[6] }]
set_property -dict { PACKAGE_PIN U14  IOSTANDARD LVCMOS33 } [get_ports { o_led[7] }]

## PMOD-USBHOST in JC (bank 13), plugged straight in. The module numbers its 2x6
## header with pin 12 across from pin 1 (GND 5/8, 3V3 6/7). The schematic
## (pmod-usbhost-v1.0.pdf, wuxx/icesugar) has J1.1 = USB2_N, J1.2 = USB1_N, J1.12 = USB2_P,
## J1.11 = USB1_P, but on the board (2026-12-09) D+ and D- are exchanged, as if the two rows
## were mirrored: the pins below are the measured ones, both sockets working (USB-1 is the
## top one, USB-2 the bottom). J1.3/4/9/10 are not connected. The module has no resistors: the pads' pull-downs stand in for the host's
## 15 kohm pull-downs, so a detached socket reads SE0.
set_property -dict { PACKAGE_PIN AB7  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dp }] ; # JC1  USB2_P
set_property -dict { PACKAGE_PIN AB6  IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dp }] ; # JC2  USB1_P
set_property -dict { PACKAGE_PIN R6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb2_dn }] ; # JC7  USB2_N
set_property -dict { PACKAGE_PIN T6   IOSTANDARD LVCMOS33 SLEW SLOW DRIVE 8 PULLDOWN true } [get_ports { io_usb1_dn }] ; # JC8  USB1_N

## Board I/O: the switches and BTNC are synchronised and the LEDs are static. The USB
## pads are oversampled four times a bit (two-flop synchronisers in usbh_phy) and
## driven from registers at 48 MHz, with no I/O timing to meet.
set_property -dict { PACKAGE_PIN Y4   IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports { i_jc_spare[0] }] ; # JC3  (pin check)
set_property -dict { PACKAGE_PIN AA4  IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports { i_jc_spare[1] }] ; # JC4  (pin check)
set_property -dict { PACKAGE_PIN T4   IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports { i_jc_spare[2] }] ; # JC9  (pin check)
set_property -dict { PACKAGE_PIN U4   IOSTANDARD LVCMOS33 PULLDOWN true } [get_ports { i_jc_spare[3] }] ; # JC10 (pin check)

set_false_path -from [get_ports { i_btn_c i_sw[*] i_jc_spare[*] }]
set_false_path -to   [get_ports { o_led[*] }]
set_false_path -from [get_ports { io_usb* }]
set_false_path -to   [get_ports { io_usb* }]
