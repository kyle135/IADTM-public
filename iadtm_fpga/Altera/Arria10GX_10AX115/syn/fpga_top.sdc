# SDC Timing Constraints — Arria 10 GX 1150 (10AX115S2F45I1SG)
# Project : IADTM fpga_top
# Tool    : Quartus Prime Pro Edition (TimeQuest Timing Analyzer)

set_time_format -unit ns -decimal_places 3

# Input clocks
create_clock -name clk_100m    -period 10.000 [get_ports {I_CLK_100MHZ}]
create_clock -name pcie_refclk -period 10.000 [get_ports {I_PCIE_REFCLK_P}]

# Generated clocks (CPU PLL, DDR4 EMI, PCIe HIP)
derive_pll_clocks
derive_clock_uncertainty

# Asynchronous inputs
set_false_path -from [get_ports {I_USER_PB0}]
set_false_path -from [get_ports {I_USER_PB1}]
set_false_path -from [get_ports {I_PCIE_PERST_N}]

# LED outputs — no timing required
set_false_path -to [get_ports {O_USER_LED*}]

# UART — relaxed (not timing-critical at 115200 baud)
set_false_path -from [get_ports {I_UART0_RXD}]
set_false_path -to   [get_ports {O_UART0_TXD}]

# CDC false paths — CPU clock <-> DDR4 EMI clock (bridge handles via async FIFO)
set_false_path -from [get_clocks {*cpu_pll_0*}] -to [get_clocks {*ddr4_0*}]
set_false_path -from [get_clocks {*ddr4_0*}]    -to [get_clocks {*cpu_pll_0*}]

# CDC false paths — CPU clock <-> PCIe coreclkout (PCIe uses separate domain)
set_false_path -from [get_clocks {*cpu_pll_0*}] -to [get_clocks {*pcie_0*}]
set_false_path -from [get_clocks {*pcie_0*}]    -to [get_clocks {*cpu_pll_0*}]
