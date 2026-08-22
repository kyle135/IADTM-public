# Digilent Cmod A7-35T (xc7a35tcpg236-1) constraints for the TG16 target.
# Pin sites verified against Digilent's official master XDC:
#   https://github.com/Digilent/digilent-xdc/blob/master/Cmod-A7-Master.xdc
# This is a bare 48-pin DIP module with no onboard VGA DAC, no onboard
# slide switches, and only 2 buttons / 2 LEDs -- see cmod_a7_top.sv and the
# board README for the external wiring this constraints file assumes.

## Configuration boilerplate required by Vivado for 3.3V-only 7-series designs
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

## Clock: 12 MHz onboard oscillator
set_property -dict { PACKAGE_PIN L17 IOSTANDARD LVCMOS33 } [get_ports { sysclk }]
create_clock -period 83.333 -name sysclk [get_ports { sysclk }]

## Reset button (active-high, onboard pull -- no PULLUP/PULLDOWN needed)
set_property -dict { PACKAGE_PIN A18 IOSTANDARD LVCMOS33 } [get_ports { btn0 }]
# btn1 (PACKAGE_PIN B18) is intentionally left unconstrained/unused.

## CKEY: two external tactile switches on spare GPIO (pio1/pio2), wired to
## GND. Internal PULLUP makes idle=1, pressed=0 -- already active-low, so
## cmod_a7_top.sv passes these straight into i_ckey with no inversion.
set_property -dict { PACKAGE_PIN M3 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { ckey_n[0] }] ; # pio1
set_property -dict { PACKAGE_PIN L3 IOSTANDARD LVCMOS33 PULLUP true } [get_ports { ckey_n[1] }] ; # pio2

## LEDs (active-high; core drives them active-low, inverted in cmod_a7_top.sv)
set_property -dict { PACKAGE_PIN A17 IOSTANDARD LVCMOS33 } [get_ports { led[0] }]
set_property -dict { PACKAGE_PIN C16 IOSTANDARD LVCMOS33 } [get_ports { led[1] }]

## VGA on Pmod JA (8 pins, no onboard DAC -- build an external resistor
## ladder on this header): hsync, vsync, then 2 bits/channel R:G:B.
set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports { ja[0] }] ; # hsync
set_property -dict { PACKAGE_PIN G19 IOSTANDARD LVCMOS33 } [get_ports { ja[1] }] ; # vsync
set_property -dict { PACKAGE_PIN N18 IOSTANDARD LVCMOS33 } [get_ports { ja[2] }] ; # red[1]
set_property -dict { PACKAGE_PIN L18 IOSTANDARD LVCMOS33 } [get_ports { ja[3] }] ; # red[0]
set_property -dict { PACKAGE_PIN H17 IOSTANDARD LVCMOS33 } [get_ports { ja[4] }] ; # green[1]
set_property -dict { PACKAGE_PIN H19 IOSTANDARD LVCMOS33 } [get_ports { ja[5] }] ; # green[0]
set_property -dict { PACKAGE_PIN J19 IOSTANDARD LVCMOS33 } [get_ports { ja[6] }] ; # blue[1]
set_property -dict { PACKAGE_PIN K18 IOSTANDARD LVCMOS33 } [get_ports { ja[7] }] ; # blue[0]
