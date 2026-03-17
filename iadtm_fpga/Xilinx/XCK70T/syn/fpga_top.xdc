## ============================================================
## HVS HYVISION PCIE-OPT01 REV F  —  XC7K70TFBG676-1
## Vivado XDC Constraints (Template)
## ============================================================
##
## WARNING: Pin assignments below are representative based on
## the FBG676 package and described peripherals. Verify critical
## pins against your board schematic before committing a design.
## ============================================================

## -----------------------------------------------------------
## 50 MHz Single-Ended Clock (General Purpose)
## -----------------------------------------------------------
set_property PACKAGE_PIN AA4 [get_ports sys_clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk_50m]
create_clock -period 20.000 -name sys_clk_50m [get_ports sys_clk_50m]

## -----------------------------------------------------------
## 200 MHz Differential Clock (DDR2 / MIG Reference)
## -----------------------------------------------------------
set_property PACKAGE_PIN AB11 [get_ports sys_clk_200m_p]
set_property PACKAGE_PIN AC11 [get_ports sys_clk_200m_n]
set_property IOSTANDARD LVDS_25 [get_ports sys_clk_200m_p]
set_property IOSTANDARD LVDS_25 [get_ports sys_clk_200m_n]
create_clock -period 5.000 -name sys_clk_200m [get_ports sys_clk_200m_p]

## -----------------------------------------------------------
## 156.25 MHz Differential Clock (GTX Transceiver Reference)
## -----------------------------------------------------------
## This clock connects to MGTREFCLK pins (not standard I/O).
## No IOSTANDARD property needed for GT reference clocks.
## set_property PACKAGE_PIN D6 [get_ports gtx_refclk_p]
## set_property PACKAGE_PIN D5 [get_ports gtx_refclk_n]
## create_clock -period 6.400 -name gtx_refclk [get_ports gtx_refclk_p]

## -----------------------------------------------------------
## LEDs (Active Low, typical)
## -----------------------------------------------------------
set_property PACKAGE_PIN Y18  [get_ports {led[0]}]
set_property PACKAGE_PIN Y19  [get_ports {led[1]}]
set_property PACKAGE_PIN AB20 [get_ports {led[2]}]
set_property PACKAGE_PIN AC20 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[*]}]
set_property DRIVE 12 [get_ports {led[*]}]
set_property SLEW SLOW [get_ports {led[*]}]

## -----------------------------------------------------------
## Reset Button (if present on board)
## -----------------------------------------------------------
# set_property PACKAGE_PIN <PIN> [get_ports sys_rst_n]
# set_property IOSTANDARD LVCMOS33 [get_ports sys_rst_n]
# set_property PULLUP true [get_ports sys_rst_n]

## -----------------------------------------------------------
## SPI Configuration Flash (Winbond W25Q064A, 64 Mbit)
## -----------------------------------------------------------
set_property PACKAGE_PIN U19 [get_ports spi_cs_n]
set_property PACKAGE_PIN D18 [get_ports spi_mosi]
set_property PACKAGE_PIN D19 [get_ports spi_miso]
set_property IOSTANDARD LVCMOS33 [get_ports spi_cs_n]
set_property IOSTANDARD LVCMOS33 [get_ports spi_mosi]
set_property IOSTANDARD LVCMOS33 [get_ports spi_miso]

## -----------------------------------------------------------
## SPI Flash Configuration Settings
## -----------------------------------------------------------
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 1 [current_design]
set_property CONFIG_MODE SPIx1 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN PULLUP [current_design]

## -----------------------------------------------------------
## DDR2 Memory (32-bit, 256 MB, 800 MT/s)
## -----------------------------------------------------------
## DDR2 pin assignments are managed by the MIG IP wizard.
## When running the MIG wizard in Vivado:
##   Part:       xc7k70tfbg676-1
##   Memory:     DDR2 SDRAM
##   Data Width: 32
##   Clock:      400 MHz (800 MT/s effective)
##   I/O Std:    SSTL18_II / DIFF_SSTL18_II
##
## Import the manufacturer's .prj file if available, or let
## MIG auto-assign pins. Key reference signals:
##   ddr2_ck_p   -> AB9
##   ddr2_ck_n   -> AC9
##   ddr2_cke    -> AA9
##   ddr2_reset_n -> N16

## -----------------------------------------------------------
## PCIe Gen2 x4 (GTX Transceivers)
## -----------------------------------------------------------
## PCIe lane and reference clock assignments are managed by
## the Xilinx 7 Series PCIe IP core.
##
## Configure in IP Integrator:
##   Link Speed:       5.0 GT/s (Gen2)
##   Link Width:       x4
##   Reference Clock:  100 MHz (from PCIe slot)
##
## PCIe reset signal (directly active-low from edge connector):
# set_property PACKAGE_PIN <PIN> [get_ports pcie_perst_n]
# set_property IOSTANDARD LVCMOS33 [get_ports pcie_perst_n]
# set_property PULLUP true [get_ports pcie_perst_n]

## -----------------------------------------------------------
## SFP+ Optical Ports (2x, GTX Transceivers)
## -----------------------------------------------------------
## SFP transceiver pins are managed by the Aurora or
## custom GTX wrapper IP.
##
## Reference clock: 156.25 MHz differential (D6/D5)
## Max line rate: 6.6 Gbps (XC7K70T -1 speed grade limit)
##
## SFP control signals (accent if present on board):
# set_property PACKAGE_PIN <PIN> [get_ports sfp0_tx_disable]
# set_property IOSTANDARD LVCMOS33 [get_ports sfp0_tx_disable]
# set_property PACKAGE_PIN <PIN> [get_ports sfp0_los]
# set_property IOSTANDARD LVCMOS33 [get_ports sfp0_los]

## -----------------------------------------------------------
## User I/O (50+ HR 3.3V pins on expansion headers)
## -----------------------------------------------------------
## These pins are on Bank 13 / Bank 15 (HR banks).
## Assign as needed for your design:
# set_property PACKAGE_PIN <PIN> [get_ports {gpio[0]}]
# set_property IOSTANDARD LVCMOS33 [get_ports {gpio[0]}]

## -----------------------------------------------------------
## Timing Constraints
## -----------------------------------------------------------
## False paths for clock domain crossings (add as needed):
# set_false_path -from [get_clocks sys_clk_50m] -to [get_clocks sys_clk_200m]
# set_false_path -from [get_clocks sys_clk_200m] -to [get_clocks sys_clk_50m]

## ============================================================
## End of constraints
## ============================================================
