## ============================================================
## HVS HYVISION PCIE-OPT01 REV F — XC7K70TFBG676-1
## Vivado XDC Constraints — VERIFIED from manufacturer pinout
## Source: hvs_75t.xlsx pin assignment spreadsheet
## ============================================================

## -----------------------------------------------------------
## 50 MHz Single-Ended Clock (Y2, 3.3V)
## -----------------------------------------------------------
set_property PACKAGE_PIN D24 [get_ports sys_clk_50m]
set_property IOSTANDARD LVCMOS33 [get_ports sys_clk_50m]
create_clock -period 20.000 -name sys_clk_50m [get_ports sys_clk_50m]

## -----------------------------------------------------------
## Differential Clock (Y1, 1.8V)
## -----------------------------------------------------------
set_property PACKAGE_PIN AA10 [get_ports sys_clk_200m_p]
set_property PACKAGE_PIN AB10 [get_ports sys_clk_200m_n]
set_property IOSTANDARD LVDS [get_ports sys_clk_200m_p]
set_property IOSTANDARD LVDS [get_ports sys_clk_200m_n]
# MIG infrastructure in this configuration expects a 400 MHz system clock.
create_clock -period 2.500 -name sys_clk_200m [get_ports sys_clk_200m_p]

# MIG drives IDELAYCTRL with a divided refclk. Constrain that node explicitly
# so IDELAYE2/ODELAYE2 REFCLK_FREQUENCY checks use the correct 200 MHz clock.
create_generated_clock -name mig_idelay_refclk -source [get_ports sys_clk_200m_p] -divide_by 2 [get_pins u_mig/u_mig_7series_0_mig/u_iodelay_ctrl/u_idelayctrl_200/REFCLK]
## SMD LEDs — Active HIGH, populated
## Signal: D5=D26, D3=D25, D6=C26, D4=C21
##         D8=G25, D7=F25, D10=E26, D9=E25
## -----------------------------------------------------------
set_property PACKAGE_PIN D26 [get_ports {led_smd[0]}]
set_property PACKAGE_PIN D25 [get_ports {led_smd[1]}]
set_property PACKAGE_PIN C26 [get_ports {led_smd[2]}]
set_property PACKAGE_PIN C21 [get_ports {led_smd[3]}]
set_property PACKAGE_PIN G25 [get_ports {led_smd[4]}]
set_property PACKAGE_PIN F25 [get_ports {led_smd[5]}]
set_property PACKAGE_PIN E26 [get_ports {led_smd[6]}]
set_property PACKAGE_PIN E25 [get_ports {led_smd[7]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led_smd[*]}]
set_property DRIVE 12 [get_ports {led_smd[*]}]
set_property SLEW SLOW [get_ports {led_smd[*]}]

## SMD LEDs — NOT populated
# set_property PACKAGE_PIN J26 [get_ports {led_np[0]}]
# set_property PACKAGE_PIN J25 [get_ports {led_np[1]}]
# set_property PACKAGE_PIN H26 [get_ports {led_np[2]}]
# set_property PACKAGE_PIN G26 [get_ports {led_np[3]}]
# set_property IOSTANDARD LVCMOS33 [get_ports {led_np[*]}]

## DIP LEDs — Active LOW
set_property PACKAGE_PIN E15 [get_ports led_red1]
set_property PACKAGE_PIN E16 [get_ports led_yellow1]
set_property PACKAGE_PIN E17 [get_ports led_red2]
set_property PACKAGE_PIN E18 [get_ports led_yellow2]
set_property IOSTANDARD LVCMOS33 [get_ports led_red1]
set_property IOSTANDARD LVCMOS33 [get_ports led_yellow1]
set_property IOSTANDARD LVCMOS33 [get_ports led_red2]
set_property IOSTANDARD LVCMOS33 [get_ports led_yellow2]

## -----------------------------------------------------------
## DIP Switches
## -----------------------------------------------------------
set_property PACKAGE_PIN D19 [get_ports sw1]
set_property PACKAGE_PIN C19 [get_ports sw2]
set_property IOSTANDARD LVCMOS33 [get_ports sw1]
set_property IOSTANDARD LVCMOS33 [get_ports sw2]

## -----------------------------------------------------------
## Test Points
## -----------------------------------------------------------
# set_property PACKAGE_PIN A15 [get_ports tp1]
# set_property PACKAGE_PIN C16 [get_ports tp2]
# set_property PACKAGE_PIN B15 [get_ports tp3]
# set_property PACKAGE_PIN D16 [get_ports tp4]
# set_property PACKAGE_PIN B14 [get_ports tp5]
# set_property PACKAGE_PIN A14 [get_ports tp6]
# set_property PACKAGE_PIN C17 [get_ports tp7]
# set_property PACKAGE_PIN D18 [get_ports tp8]
# set_property PACKAGE_PIN C18 [get_ports tp9]

## -----------------------------------------------------------
## SPI Configuration Flash (Micron N25Q64, 3.3V, X2 mode)
## -----------------------------------------------------------
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 2 [current_design]
set_property CONFIG_MODE SPIx2 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 33 [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN PULLUP [current_design]

## ============================================================
## PCIe Gen2 x4 (GTX Quad 116) — Note: serdes order reversed
## ============================================================

## PCIe Reference Clock (from PCIe slot, 100 MHz)
set_property PACKAGE_PIN D6 [get_ports pcie_refclk_p]
set_property PACKAGE_PIN D5 [get_ports pcie_refclk_n]
create_clock -period 10.000 -name pcie_refclk [get_ports pcie_refclk_p]

## PCIe PERST# (check baseboard for actual pin)
# set_property PACKAGE_PIN <PIN> [get_ports pcie_perst_n]
# set_property IOSTANDARD LVCMOS33 [get_ports pcie_perst_n]
# set_property PULLUP true [get_ports pcie_perst_n]

## Lane 0
set_property PACKAGE_PIN G4 [get_ports {pcie_rxp[0]}]
set_property PACKAGE_PIN G3 [get_ports {pcie_rxn[0]}]
set_property PACKAGE_PIN F2 [get_ports {pcie_txp[0]}]
set_property PACKAGE_PIN F1 [get_ports {pcie_txn[0]}]
## Lane 1
set_property PACKAGE_PIN E4 [get_ports {pcie_rxp[1]}]
set_property PACKAGE_PIN E3 [get_ports {pcie_rxn[1]}]
set_property PACKAGE_PIN D2 [get_ports {pcie_txp[1]}]
set_property PACKAGE_PIN D1 [get_ports {pcie_txn[1]}]
## Lane 2
set_property PACKAGE_PIN C4 [get_ports {pcie_rxp[2]}]
set_property PACKAGE_PIN C3 [get_ports {pcie_rxn[2]}]
set_property PACKAGE_PIN B2 [get_ports {pcie_txp[2]}]
set_property PACKAGE_PIN B1 [get_ports {pcie_txn[2]}]
## Lane 3
set_property PACKAGE_PIN B6 [get_ports {pcie_rxp[3]}]
set_property PACKAGE_PIN B5 [get_ports {pcie_rxn[3]}]
set_property PACKAGE_PIN A4 [get_ports {pcie_txp[3]}]
set_property PACKAGE_PIN A3 [get_ports {pcie_txn[3]}]

## ============================================================
## DDR2 Memory — 32-bit, 256 MB
## 2x Samsung K4T1G16 (1 Gbit x16 each), 1.8V
## REF2 = ddr2_dq[15:0], REF1 = ddr2_dq[31:16]
## ============================================================

## --- Byte Lane 0: REF2 Lower Byte — ddr2_dq[7:0] ---
set_property PACKAGE_PIN U5 [get_ports {ddr2_dq[0]}]
set_property PACKAGE_PIN U2 [get_ports {ddr2_dq[1]}]
set_property PACKAGE_PIN U1 [get_ports {ddr2_dq[2]}]
set_property PACKAGE_PIN V3 [get_ports {ddr2_dq[3]}]
set_property PACKAGE_PIN W3 [get_ports {ddr2_dq[4]}]
set_property PACKAGE_PIN U7 [get_ports {ddr2_dq[5]}]
set_property PACKAGE_PIN V6 [get_ports {ddr2_dq[6]}]
set_property PACKAGE_PIN V4 [get_ports {ddr2_dq[7]}]
set_property PACKAGE_PIN W5 [get_ports {ddr2_dqs_p[0]}]
set_property PACKAGE_PIN W6 [get_ports {ddr2_dqs_n[0]}]
set_property PACKAGE_PIN U6 [get_ports {ddr2_dm[0]}]

## --- Byte Lane 1: REF2 Upper Byte — ddr2_dq[15:8] ---
set_property PACKAGE_PIN Y2  [get_ports {ddr2_dq[8]}]
set_property PACKAGE_PIN V2  [get_ports {ddr2_dq[9]}]
set_property PACKAGE_PIN V1  [get_ports {ddr2_dq[10]}]
set_property PACKAGE_PIN W1  [get_ports {ddr2_dq[11]}]
set_property PACKAGE_PIN Y1  [get_ports {ddr2_dq[12]}]
set_property PACKAGE_PIN AB2 [get_ports {ddr2_dq[13]}]
set_property PACKAGE_PIN AC2 [get_ports {ddr2_dq[14]}]
set_property PACKAGE_PIN AA3 [get_ports {ddr2_dq[15]}]
set_property PACKAGE_PIN AC1 [get_ports {ddr2_dqs_p[1]}]
set_property PACKAGE_PIN AB1 [get_ports {ddr2_dqs_n[1]}]
set_property PACKAGE_PIN Y3  [get_ports {ddr2_dm[1]}]

## --- Byte Lane 2: REF1 Lower Byte — ddr2_dq[23:16] ---
set_property PACKAGE_PIN AA4 [get_ports {ddr2_dq[16]}]
set_property PACKAGE_PIN AB4 [get_ports {ddr2_dq[17]}]
set_property PACKAGE_PIN AC4 [get_ports {ddr2_dq[18]}]
set_property PACKAGE_PIN AC3 [get_ports {ddr2_dq[19]}]
set_property PACKAGE_PIN AC6 [get_ports {ddr2_dq[20]}]
set_property PACKAGE_PIN Y6  [get_ports {ddr2_dq[21]}]
set_property PACKAGE_PIN Y5  [get_ports {ddr2_dq[22]}]
set_property PACKAGE_PIN AD6 [get_ports {ddr2_dq[23]}]
set_property PACKAGE_PIN AB5 [get_ports {ddr2_dqs_p[2]}]
set_property PACKAGE_PIN AA5 [get_ports {ddr2_dqs_n[2]}]
set_property PACKAGE_PIN AB6 [get_ports {ddr2_dm[2]}]

## --- Byte Lane 3: REF1 Upper Byte — ddr2_dq[31:24] ---
set_property PACKAGE_PIN AD1 [get_ports {ddr2_dq[24]}]
set_property PACKAGE_PIN AE1 [get_ports {ddr2_dq[25]}]
set_property PACKAGE_PIN AE3 [get_ports {ddr2_dq[26]}]
set_property PACKAGE_PIN AE2 [get_ports {ddr2_dq[27]}]
set_property PACKAGE_PIN AE6 [get_ports {ddr2_dq[28]}]
set_property PACKAGE_PIN AE5 [get_ports {ddr2_dq[29]}]
set_property PACKAGE_PIN AF3 [get_ports {ddr2_dq[30]}]
set_property PACKAGE_PIN AF2 [get_ports {ddr2_dq[31]}]
set_property PACKAGE_PIN AF4 [get_ports {ddr2_dqs_p[3]}]
set_property PACKAGE_PIN AF5 [get_ports {ddr2_dqs_n[3]}]
set_property PACKAGE_PIN AD4 [get_ports {ddr2_dm[3]}]

## --- Address Bus (shared between both chips) ---
set_property PACKAGE_PIN AC8 [get_ports {ddr2_addr[0]}]
set_property PACKAGE_PIN AA7 [get_ports {ddr2_addr[1]}]
set_property PACKAGE_PIN AA8 [get_ports {ddr2_addr[2]}]
set_property PACKAGE_PIN AF7 [get_ports {ddr2_addr[3]}]
set_property PACKAGE_PIN AE7 [get_ports {ddr2_addr[4]}]
set_property PACKAGE_PIN W8  [get_ports {ddr2_addr[5]}]
set_property PACKAGE_PIN V9  [get_ports {ddr2_addr[6]}]
set_property PACKAGE_PIN Y10 [get_ports {ddr2_addr[7]}]
set_property PACKAGE_PIN Y11 [get_ports {ddr2_addr[8]}]
set_property PACKAGE_PIN Y7  [get_ports {ddr2_addr[9]}]
set_property PACKAGE_PIN Y8  [get_ports {ddr2_addr[10]}]
set_property PACKAGE_PIN W9  [get_ports {ddr2_addr[11]}]
set_property PACKAGE_PIN W10 [get_ports {ddr2_addr[12]}]

## --- Bank Address (shared) ---
set_property PACKAGE_PIN AC7 [get_ports {ddr2_ba[0]}]
set_property PACKAGE_PIN AB7 [get_ports {ddr2_ba[1]}]
set_property PACKAGE_PIN AD8 [get_ports {ddr2_ba[2]}]

## --- Command Signals (shared) ---
set_property PACKAGE_PIN AA9  [get_ports ddr2_ras_n]
set_property PACKAGE_PIN AB9  [get_ports ddr2_cas_n]
set_property PACKAGE_PIN AC9  [get_ports ddr2_we_n]
set_property PACKAGE_PIN AC12 [get_ports ddr2_cke]

## --- Per-Chip Signals ---
## Chip Select
set_property PACKAGE_PIN AB12 [get_ports {ddr2_cs_n[0]}]
set_property PACKAGE_PIN AD9  [get_ports {ddr2_cs_n[1]}]

## On-Die Termination
set_property PACKAGE_PIN AA12 [get_ports {ddr2_odt[0]}]
set_property PACKAGE_PIN AA13 [get_ports {ddr2_odt[1]}]

## Clock Pairs (one per chip)
set_property PACKAGE_PIN V8  [get_ports {ddr2_ck_p[0]}]
set_property PACKAGE_PIN V7  [get_ports {ddr2_ck_n[0]}]
set_property PACKAGE_PIN V11 [get_ports {ddr2_ck_p[1]}]
set_property PACKAGE_PIN W11 [get_ports {ddr2_ck_n[1]}]

## NOTE: DDR2 I/O standards (SSTL18_II, DIFF_SSTL18_II) are
## managed by the MIG IP core. Do not set them manually in
## this file — the MIG-generated XDC will handle them.

## ============================================================
## SFP+ Optical Ports (GTX Quad 115)
## Reference clock: 156.25 MHz (H6/H5)
## ============================================================

set_property PACKAGE_PIN H6 [get_ports sfp_refclk_p]
set_property PACKAGE_PIN H5 [get_ports sfp_refclk_n]
create_clock -period 6.400 -name sfp_refclk [get_ports sfp_refclk_p]

## Lane 0
set_property PACKAGE_PIN R4 [get_ports {sfp_rxp[0]}]
set_property PACKAGE_PIN R3 [get_ports {sfp_rxn[0]}]
set_property PACKAGE_PIN P2 [get_ports {sfp_txp[0]}]
set_property PACKAGE_PIN P1 [get_ports {sfp_txn[0]}]
## Lane 1
set_property PACKAGE_PIN N4 [get_ports {sfp_rxp[1]}]
set_property PACKAGE_PIN N3 [get_ports {sfp_rxn[1]}]
set_property PACKAGE_PIN M2 [get_ports {sfp_txp[1]}]
set_property PACKAGE_PIN M1 [get_ports {sfp_txn[1]}]
## Lane 2 (bottom SFP cage)
set_property PACKAGE_PIN L4 [get_ports {sfp_rxp[2]}]
set_property PACKAGE_PIN L3 [get_ports {sfp_rxn[2]}]
set_property PACKAGE_PIN K2 [get_ports {sfp_txp[2]}]
set_property PACKAGE_PIN K1 [get_ports {sfp_txn[2]}]
## Lane 3 (top SFP cage)
set_property PACKAGE_PIN J4 [get_ports {sfp_rxp[3]}]
set_property PACKAGE_PIN J3 [get_ports {sfp_rxn[3]}]
set_property PACKAGE_PIN H2 [get_ports {sfp_txp[3]}]
set_property PACKAGE_PIN H1 [get_ports {sfp_txn[3]}]

## Upper SFP Cage Control
set_property PACKAGE_PIN A9  [get_ports sfp_upper_tx_fault]
set_property PACKAGE_PIN B9  [get_ports sfp_upper_tx_disable]
set_property PACKAGE_PIN A10 [get_ports sfp_upper_sda]
set_property PACKAGE_PIN B10 [get_ports sfp_upper_scl]
set_property PACKAGE_PIN C9  [get_ports sfp_upper_mod_abs]
set_property PACKAGE_PIN D9  [get_ports sfp_upper_rs0]
set_property PACKAGE_PIN C11 [get_ports sfp_upper_los]
set_property PACKAGE_PIN D11 [get_ports sfp_upper_rs1]
set_property IOSTANDARD LVCMOS33 [get_ports sfp_upper_*]

## Lower SFP Cage Control
set_property PACKAGE_PIN C12 [get_ports sfp_lower_tx_fault]
set_property PACKAGE_PIN E12 [get_ports sfp_lower_tx_disable]
set_property PACKAGE_PIN E13 [get_ports sfp_lower_sda]
set_property PACKAGE_PIN D13 [get_ports sfp_lower_scl]
set_property PACKAGE_PIN C13 [get_ports sfp_lower_mod_abs]
set_property PACKAGE_PIN F14 [get_ports sfp_lower_rs0]
set_property PACKAGE_PIN C14 [get_ports sfp_lower_los]
set_property PACKAGE_PIN D14 [get_ports sfp_lower_rs1]
set_property IOSTANDARD LVCMOS33 [get_ports sfp_lower_*]

## ============================================================
## DVP Camera Interface (active when using camera input)
## ============================================================
# set_property PACKAGE_PIN J23 [get_ports {dvp_b[0]}]
# set_property PACKAGE_PIN H24 [get_ports {dvp_b[1]}]
# set_property PACKAGE_PIN L23 [get_ports {dvp_b[2]}]
# set_property PACKAGE_PIN K23 [get_ports {dvp_b[3]}]
# set_property PACKAGE_PIN G24 [get_ports {dvp_b[4]}]
# set_property PACKAGE_PIN F24 [get_ports {dvp_b[5]}]
# set_property PACKAGE_PIN F23 [get_ports {dvp_b[6]}]
# set_property PACKAGE_PIN E23 [get_ports {dvp_b[7]}]
# set_property PACKAGE_PIN M19 [get_ports {dvp_g[0]}]
# set_property PACKAGE_PIN C24 [get_ports {dvp_g[1]}]
# set_property PACKAGE_PIN C22 [get_ports {dvp_g[2]}]
# set_property PACKAGE_PIN N21 [get_ports {dvp_g[3]}]
# set_property PACKAGE_PIN M21 [get_ports {dvp_g[4]}]
# set_property PACKAGE_PIN L22 [get_ports {dvp_g[5]}]
# set_property PACKAGE_PIN K22 [get_ports {dvp_g[6]}]
# set_property PACKAGE_PIN J21 [get_ports {dvp_g[7]}]
# set_property PACKAGE_PIN H22 [get_ports {dvp_r[0]}]
# set_property PACKAGE_PIN G22 [get_ports {dvp_r[1]}]
# set_property PACKAGE_PIN F22 [get_ports {dvp_r[2]}]
# set_property PACKAGE_PIN E21 [get_ports {dvp_r[3]}]
# set_property PACKAGE_PIN D21 [get_ports {dvp_r[4]}]
# set_property PACKAGE_PIN N19 [get_ports {dvp_r[5]}]
# set_property PACKAGE_PIN P20 [get_ports {dvp_r[6]}]
# set_property PACKAGE_PIN P21 [get_ports {dvp_r[7]}]
# set_property PACKAGE_PIN R22 [get_ports {dvp_ccd[0]}]
# set_property PACKAGE_PIN T22 [get_ports {dvp_ccd[1]}]
# set_property PACKAGE_PIN R21 [get_ports {dvp_ccd[2]}]
# set_property PACKAGE_PIN T20 [get_ports {dvp_ccd[3]}]
# set_property PACKAGE_PIN U20 [get_ports dvp_lval]
# set_property PACKAGE_PIN T18 [get_ports dvp_fval]
# set_property PACKAGE_PIN M20 [get_ports dvp_dval]
# set_property PACKAGE_PIN D23 [get_ports dvp_pclk]
# set_property PACKAGE_PIN T19 [get_ports dvp_dtx]
# set_property PACKAGE_PIN U19 [get_ports dvp_drx]
# set_property IOSTANDARD LVCMOS33 [get_ports dvp_*]

## ============================================================
## J9 Expansion Connector
## Row 1: L24 M24 N22 P24 T23 K25 M25 N26
## Row 2: M22 N24 P23 R23 T24 K26 M26 P26
## ============================================================
# set_property PACKAGE_PIN L24 [get_ports {j9[0]}]
# set_property PACKAGE_PIN M24 [get_ports {j9[1]}]
# set_property PACKAGE_PIN N22 [get_ports {j9[2]}]
# set_property PACKAGE_PIN P24 [get_ports {j9[3]}]
# set_property PACKAGE_PIN T23 [get_ports {j9[4]}]
# set_property PACKAGE_PIN K25 [get_ports {j9[5]}]
# set_property PACKAGE_PIN M25 [get_ports {j9[6]}]
# set_property PACKAGE_PIN N26 [get_ports {j9[7]}]
# set_property PACKAGE_PIN M22 [get_ports {j9[8]}]
# set_property PACKAGE_PIN N24 [get_ports {j9[9]}]
# set_property PACKAGE_PIN P23 [get_ports {j9[10]}]
# set_property PACKAGE_PIN R23 [get_ports {j9[11]}]
# set_property PACKAGE_PIN T24 [get_ports {j9[12]}]
# set_property PACKAGE_PIN K26 [get_ports {j9[13]}]
# set_property PACKAGE_PIN M26 [get_ports {j9[14]}]
# set_property PACKAGE_PIN P26 [get_ports {j9[15]}]
# set_property IOSTANDARD LVCMOS33 [get_ports {j9[*]}]

## ============================================================
## Timing Closure
## ============================================================

## Async I/O paths — no timing relationship to any clock
set_false_path -from [get_ports {sw1 sw2}]
set_false_path -to   [get_ports {led_smd[*] led_red1 led_yellow1 led_red2 led_yellow2}]
set_false_path -to   [get_ports {sfp_upper_tx_disable sfp_lower_tx_disable}]
set_false_path -from [get_ports {sfp_upper_tx_fault sfp_upper_mod_abs sfp_upper_los
                                  sfp_lower_tx_fault sfp_lower_mod_abs sfp_lower_los}]

## Independent clock domains — no paths between them
set_clock_groups -asynchronous \
    -group [get_clocks {sys_clk_50m}] \
    -group [get_clocks {sys_clk_200m mig_idelay_refclk}] \
    -group [get_clocks {pcie_refclk}] \
    -group [get_clocks {sfp_refclk}]

## ============================================================
## End of constraints
## ============================================================
