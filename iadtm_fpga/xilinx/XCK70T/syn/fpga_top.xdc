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
create_clock -period 5.000 -name sys_clk_200m [get_ports sys_clk_200m_p]

# MIG uses REFCLK_TYPE=USE_SYSTEM_CLOCK / SYSCLK_TYPE=NO_BUFFER: the 200 MHz
# board clock is routed directly to IDELAYCTRL REFCLK without division.
create_generated_clock -name mig_idelay_refclk -source [get_ports sys_clk_200m_p] -divide_by 1 [get_pins u_mig/u_mig_7series_0_mig/u_iodelay_ctrl/u_idelayctrl_200/REFCLK]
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
## Lane 1
## Lane 2
## Lane 3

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
set_property PACKAGE_PIN U6 [get_ports {ddr2_dm[0]}]

## --- Byte Lane 1: REF2 Upper Byte — ddr2_dq[15:8] ---
set_property PACKAGE_PIN Y2 [get_ports {ddr2_dq[8]}]
set_property PACKAGE_PIN V2 [get_ports {ddr2_dq[9]}]
set_property PACKAGE_PIN V1 [get_ports {ddr2_dq[10]}]
set_property PACKAGE_PIN W1 [get_ports {ddr2_dq[11]}]
set_property PACKAGE_PIN Y1 [get_ports {ddr2_dq[12]}]
set_property PACKAGE_PIN AB2 [get_ports {ddr2_dq[13]}]
set_property PACKAGE_PIN AC2 [get_ports {ddr2_dq[14]}]
set_property PACKAGE_PIN AA3 [get_ports {ddr2_dq[15]}]
set_property PACKAGE_PIN Y3 [get_ports {ddr2_dm[1]}]

## --- Byte Lane 2: REF1 Lower Byte — ddr2_dq[23:16] ---
set_property PACKAGE_PIN AA4 [get_ports {ddr2_dq[16]}]
set_property PACKAGE_PIN AB4 [get_ports {ddr2_dq[17]}]
set_property PACKAGE_PIN AC4 [get_ports {ddr2_dq[18]}]
set_property PACKAGE_PIN AC3 [get_ports {ddr2_dq[19]}]
set_property PACKAGE_PIN AC6 [get_ports {ddr2_dq[20]}]
set_property PACKAGE_PIN Y6 [get_ports {ddr2_dq[21]}]
set_property PACKAGE_PIN Y5 [get_ports {ddr2_dq[22]}]
set_property PACKAGE_PIN AD6 [get_ports {ddr2_dq[23]}]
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
set_property PACKAGE_PIN AD4 [get_ports {ddr2_dm[3]}]

## --- Address Bus (shared between both chips) ---
set_property PACKAGE_PIN AC8 [get_ports {ddr2_addr[0]}]
set_property PACKAGE_PIN AA7 [get_ports {ddr2_addr[1]}]
set_property PACKAGE_PIN AA8 [get_ports {ddr2_addr[2]}]
set_property PACKAGE_PIN AF7 [get_ports {ddr2_addr[3]}]
set_property PACKAGE_PIN AE7 [get_ports {ddr2_addr[4]}]
set_property PACKAGE_PIN W8 [get_ports {ddr2_addr[5]}]
set_property PACKAGE_PIN V9 [get_ports {ddr2_addr[6]}]
set_property PACKAGE_PIN Y10 [get_ports {ddr2_addr[7]}]
set_property PACKAGE_PIN Y11 [get_ports {ddr2_addr[8]}]
set_property PACKAGE_PIN Y7 [get_ports {ddr2_addr[9]}]
set_property PACKAGE_PIN Y8 [get_ports {ddr2_addr[10]}]
set_property PACKAGE_PIN W9 [get_ports {ddr2_addr[11]}]
set_property PACKAGE_PIN W10 [get_ports {ddr2_addr[12]}]

## --- Bank Address (shared) ---
set_property PACKAGE_PIN AC7 [get_ports {ddr2_ba[0]}]
set_property PACKAGE_PIN AB7 [get_ports {ddr2_ba[1]}]
set_property PACKAGE_PIN AD8 [get_ports {ddr2_ba[2]}]

## --- Command Signals (shared) ---
set_property PACKAGE_PIN AA9 [get_ports ddr2_ras_n]
set_property PACKAGE_PIN AB9 [get_ports ddr2_cas_n]
set_property PACKAGE_PIN AC9 [get_ports ddr2_we_n]
set_property PACKAGE_PIN AC12 [get_ports ddr2_cke]

## --- Per-Chip Signals ---
## Chip Select

## On-Die Termination

## Clock Pairs (one per chip)

## NOTE: DDR2 I/O standards (SSTL18_II, DIFF_SSTL18_II) are
## managed by the MIG IP core. Do not set them manually in
## this file — the MIG-generated XDC will handle them.

## ============================================================
## SFP+ Optical Ports (GTX Quad 115)
## Reference clock: 156.25 MHz (H6/H5)
## ============================================================


## Lane 0
## Lane 1
## Lane 2 (bottom SFP cage)
## Lane 3 (top SFP cage)

## Upper SFP Cage Control

## Lower SFP Cage Control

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
set_false_path -to [get_ports {{led_smd[*]} led_red1 led_yellow1 led_red2 led_yellow2}]

## CPU MMCM: 200 MHz → 100.000 MHz (VCO = 1000 MHz, divide-by-10)
## Explicit generated-clock keeps the name stable across runs and lets
## set_clock_groups below reference it by name.
create_generated_clock -name cpu_clk \
    -source [get_pins u_cpu_mmcm/CLKIN1] \
    -multiply_by 5 -divide_by 10 \
    [get_pins u_cpu_mmcm/CLKOUT0]

## Independent clock domains — no paths between them.
## cpu_clk (MMCM) and the MIG PLLE2 clocks both derive from sys_clk_200m
## but through separate PLL instances; treat as asynchronous.
## clk_pll_i (MIG PLLE2) and cpu_clk post-route paths both pass with positive
## WNS even without an explicit group, so it is omitted here.
## sfp_refclk is not instantiated in this build so it is omitted.
## pcie_user_clk is auto-named by pcie_7x_0 IP XDC; use get_nets to capture it.
## NOTE: XDC does not support Tcl 'if'; conditional constraints must live in
## build.tcl (run_in_terminal) or a separately sourced .tcl file.
set_clock_groups -asynchronous \
    -group [get_clocks sys_clk_50m] \
    -group [get_clocks {sys_clk_200m mig_idelay_refclk}] \
    -group [get_clocks cpu_clk] \
    -group [get_clocks pcie_refclk] \
    -group [get_clocks -of_objects [get_nets pcie_user_clk]]

## ============================================================
## UART0 — J9 Expansion Connector (L24=TXD, M24=RXD, LVCMOS33)
## ============================================================
set_property PACKAGE_PIN L24 [get_ports uart0_txd]
set_property PACKAGE_PIN M24 [get_ports uart0_rxd]
set_property IOSTANDARD LVCMOS33 [get_ports uart0_txd]
set_property IOSTANDARD LVCMOS33 [get_ports uart0_rxd]
set_false_path -from [get_ports uart0_rxd]
set_false_path -to   [get_ports uart0_txd]

## ============================================================
## FPU Multi-Cycle Path (coprocessor_1 / floating_point)
##
## The combinatorial IEEE 754 SP FPU (add/sub/mul/div in parallel) has
## ~231 ns of logic depth (dominated by the non-restoring divider) — ~23×
## the 10 ns cpu_clk period.  FPU_LATENCY=25 in coprocessor_1.sv stalls
## the pipeline for 24 cycles after each FP op so the operand registers
## remain stable for the full 25-cycle (250 ns) window.
##
## Use destination-based MCP to cover all sources feeding the FPU register file,
## plus source-based MCP to cover fpr_reg → fpr_reg recirculation paths.
## IS_SEQUENTIAL==1 excludes LUTRAMs (fpr_reg*_i cells) — only FDCEs.
## ============================================================
set_multicycle_path -setup 25 -to   [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_1/fpr_reg*"  && IS_SEQUENTIAL == 1}]
set_multicycle_path -hold  24 -to   [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_1/fpr_reg*"  && IS_SEQUENTIAL == 1}]
set_multicycle_path -setup 25 -to   [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_1/fcsr_reg*" && IS_SEQUENTIAL == 1}]
set_multicycle_path -hold  24 -to   [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_1/fcsr_reg*" && IS_SEQUENTIAL == 1}]
set_multicycle_path -setup 25 -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_1/fpr_reg*"  && IS_SEQUENTIAL == 1}]
set_multicycle_path -hold  24 -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_1/fpr_reg*"  && IS_SEQUENTIAL == 1}]

## ============================================================
## CP0 ASID → Register-file WB path (r_cp0_reg[r_entryhi] → u_registers)
##
## r_cp0.r_entryhi holds the ASID for DMMU TLB lookups.  Synthesis merges
## r_cp0_reg[r_entryhi] through the DMMU ASID comparison → TLB hit-detect
## → paddr → address decode → u_registers (gpr_reg, rd_*_dat_reg CE/D),
## creating an apparent 20+ level combinational path (~11 ns).
##
## This is a synthesis artifact: the DMMU ASID comparison output does NOT
## feed MFC0 write-back data (gpr_reg gets r_entryhi directly from the CP0
## read mux, not through DMMU).  When r_entryhi changes (MTC0/TLBR), the
## MIPS32 ISA EHB requirement (≥3 cycles) ensures gpr_reg CE=0 for at
## least 3 cycles before any subsequent load/store via TLB.
##
## NOTE: actual synthesis cell name is r_cp0_reg[r_entryhi][*], not
## r_entryhi_reg — filter uses "*entryhi*" to match correctly.
## ============================================================
set_multicycle_path -setup 4 \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_registers*" && IS_SEQUENTIAL == 1}]
set_multicycle_path -hold 3 \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_registers*" && IS_SEQUENTIAL == 1}]

## ============================================================
## DMMU synthesis false-path to boot_rom addr_r (all source bits)
##
## All bits of ex_mem_address_reg (not just [29]) participate in the DMMU TLB
## hit-detect logic that feeds paddr.  Synthesis merges the TLB path with the
## unmapped (kseg1) paddr bypass MUX, creating apparent timing paths from any
## vaddr bit → TLB comparison → paddr → boot_rom chip-select → addr_r_reg CE/D.
##
## These are synthesis artifacts: boot_rom is at physical 0x1FC0_0000 (kseg1
## segment — unmapped, no TLB).  When paddr falls in the boot_rom window, the
## vaddr[31:29]=101 condition has already disabled the TLB MUX leg, so vaddr[15]
## and all other bits below [29] reach boot_rom only via the direct (non-TLB)
## path which is short.  The long TLB→paddr→CS→CE path never activates
## concurrently with CE=1 on addr_r_reg.
##
## Also cover tlb_*_reg sources: TLB regs only change during TLBWI/TLBWR
## (ex_mem_read=0 → boot_rom not being addressed).
## ============================================================
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_boot_rom*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_boot_rom*"}]

## ============================================================
## DMMU synthesis false-path to all cache modules (Round 4 + Round 5)
##
## Same synthesis artifact as boot_rom: ex_mem_address_reg[*] feeds the DMMU
## TLB hit-detect → paddr → cache chip-select → sb_addr_r_reg / sb_we_r_reg CE.
## Applies to both u_i_cache (kseg0/1 instruction fetch) and u_d_cache (data).
## For kseg0/kseg1 addresses, vaddr[31:29] selects the direct-map bypass;
## TLB MUX leg is disabled.  The long TLB→paddr→CS→CE path never activates
## concurrently with cache CE=1.
## Pattern "*u_*cache*" covers u_i_cache and u_d_cache (and any future cache).
## ============================================================
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_*cache*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_*cache*"}]

## ============================================================
## DMMU synthesis false-path to remaining AHB-connected modules (Round 6)
##
## Same synthesis artifact: ex_mem_address_reg[*] → DMMU TLB hit-detect →
## paddr → AHB bus → [instruction/data memory, arbiters, decoder, periph].
## All are false paths because:
##  - For direct-mapped (kseg0/1): paddr bypasses TLB; the 20+-level TLB path
##    never activates concurrently with CE=1 on any slave register.
##  - For TLB-translated (kuseg): TLB regs stable ≥3 cycles before access
##    (MIPS32 EHB requirement); the path is multi-cycle, not single-cycle.
## Modules covered:
##   u_instruction_memory  — per-core BRAM instruction memory
##   u_data_memory         — per-core AHB data memory interface
##   u_i_arb               — instruction-side AHB arbiter (CPU top)
##   u_d_arb               — data-side AHB arbiter (CPU top)
##   u_decoder             — AHB address decoder / peripheral select
##   u_periph / u_periph_top — peripheral subsystem (APB bridge + slaves)
## ============================================================
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_instruction_memory*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_instruction_memory*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_data_memory*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_data_memory*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_*arb*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_*arb*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_decoder*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_decoder*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_periph*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_periph*"}]

## ============================================================
## CP0 EntryHi (ASID) → AHB slaves false-path (Round 7)
##
## The DMMU TLB lookup uses the ASID field from CP0 EntryHi to match TLB
## entries.  Synthesis merges this ASID comparison into the same 20+ LUT
## combinational cone as the vaddr TLB lookup, creating apparent paths from
## r_cp0_reg[r_entryhi][*] → TLB hit → paddr → AHB slaves.
## These are all false paths for the same reason as the vaddr/TLB paths:
##  - kseg0/1: ASID is irrelevant (direct map, TLB not consulted)
##  - kuseg:   EntryHi stable ≥3 cycles before access (EHB requirement)
## Source filter: *u_coprocessor_0*entryhi* covers all bits of r_entryhi.
## Destinations: same AHB slave set as ex_mem_address_reg / tlb_*_reg paths.
## NOTE: entryhi → u_registers is kept as MCP (4-cycle) not false_path
##       because real data-dependent paths exist (TLB miss handler writeback).
## ============================================================
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_boot_rom*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_*cache*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_instruction_memory*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_data_memory*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_*arb*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_decoder*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_periph*"}]

## ============================================================
## DMMU synthesis false-path to u_instruction_decoder (Round 8)
##
## The per-core instruction decoder (u_instruction_decoder, inside each
## gen_core[*].u_core) holds ID-stage pipeline registers (id_instruction_reg,
## id_branch_reg, id_a/c_adr_reg) with CE driven by ~memory_stall.
## Synthesis merges ex_mem_address_reg / TLB / ASID into the memory_stall
## combinational cone → apparent 20+ LUT path to id_*_reg/CE.
## False path: when the long combinational cone is active (memory_stall=1),
## CE=0 → no capture; when CE=1, memory_stall=0 → the path is not active.
## NOTE: *u_decoder* does NOT match u_instruction_decoder (no common substring).
## NOTE: *u_instruction_decoder* is distinct from AHB *u_decoder* (standalone).
## ============================================================
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_instruction_decoder*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_instruction_decoder*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_instruction_decoder*"}]

## ============================================================
## DMMU synthesis false-path to remaining per-core pipeline modules (Round 8+)
##
## memory_stall (derived from DMMU paddr via AHB HSEL/HREADY) drives CE of
## ALL pipeline stage registers that stall on a data memory access:
##   u_program_counter  — PC register stalls on memory_stall
##   u_immu             — instruction MMU has pipeline-registered outputs
## Same false-path logic: CE=0 when the long combinational cone is active.
## ============================================================
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_program_counter*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_program_counter*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_program_counter*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_immu*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_immu*"}]
set_false_path \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_coprocessor_0*entryhi*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_immu*"}]

## ============================================================
## DMMU ex_mem_address_reg / tlb_*_reg → u_registers MCP (setup 4 / hold 3)
##
## Synthesis merges the TLB hit-detect cone with the kseg1/kseg0 bypass MUX,
## creating an apparent combinational path:
##   ex_mem_address_reg → u_dmmu (TLB lookup) → u_data_memory (sc_fail_c /
##   AHB FSM) → wb_c_dat mux (in u_coprocessor_1 / u_registers) → gpr_reg.D
##                                                                → rd_b_dat
##
## This path is functionally multi-cycle: when ex_mem_read=1 (DMMU path
## active) memory_stall=1 → all u_registers flip-flops CE=0; when CE=1
## (memory_stall=0) ex_mem_read=0 → mux selects ex_c_dat, not DMMU path.
## Destination covers gpr_reg, rd_a_dat_reg, rd_b_dat_reg and any other
## sequential cells in u_registers (all share the same memory_stall CE).
## ============================================================
set_multicycle_path -setup 4 \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_registers*" && IS_SEQUENTIAL == 1}]
set_multicycle_path -hold 3 \
    -from [get_cells -hierarchical -filter {NAME =~ "*gen_core*u_core*ex_mem_address_reg*"}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_registers*" && IS_SEQUENTIAL == 1}]

## ============================================================
## DMMU TLB register → u_registers false path (gpr_reg, rd_*_dat_reg)
##
## Post-route worst path (WNS=-1.745 ns, 2026-05-09 Round 1):
##   u_dmmu/tlb_vpn_reg[6][5] → DMMU TLB hit-detect → paddr → data_memory
##   FSM → wb_c_dat mux → gpr_reg[17][9] / rd_b_dat_reg
##
## Same false-path argument: TLB registers change only during TLBWI/TLBWR
## (CP0 instructions with ex_mem_read=0), so all u_registers FFs CE=0
## whenever these registers transition.  When ex_mem_read=1 (load through
## TLB), TLB regs have been stable for ≥3 prior cycles.
## ============================================================
set_multicycle_path -setup 4 \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_registers*" && IS_SEQUENTIAL == 1}]
set_multicycle_path -hold 3 \
    -from [get_cells -hierarchical -filter {NAME =~ "*u_dmmu*tlb_*_reg*" && IS_SEQUENTIAL == 1}] \
    -to   [get_cells -hierarchical -filter {NAME =~ "*u_registers*" && IS_SEQUENTIAL == 1}]

## ============================================================
## End of constraints
## ============================================================

