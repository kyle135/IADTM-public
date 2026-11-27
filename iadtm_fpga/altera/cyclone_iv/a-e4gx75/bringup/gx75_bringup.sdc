# Bring-up image timing. The board oscillators are unrelated to each other and
# to the PCIe reference. J10 is marked 27 MHz but runs at 100 MHz.
create_clock -name clk_25m_m21  -period 40.000 [get_ports I_CLK_25M_M21]
create_clock -name clk_25m_aa12 -period 40.000 [get_ports I_CLK_25M_AA12]
create_clock -name clk_j10      -period 10.000 [get_ports I_CLK_J10]
create_clock -name clk_user     -period 10.000 [get_ports I_CLK_USER]
create_clock -name pcie_refclk  -period 10.000 [get_ports I_REFCLK]
create_clock -name altera_reserved_tck -period 100.000 [get_ports altera_reserved_tck]
derive_pll_clocks -create_base_clocks
derive_clock_uncertainty

# Generated clocks from the side PLL (clk_25m_m21) and the GXB/hard IP
# (pcie_refclk) stay with their sources.
set_clock_groups -asynchronous \
    -group [get_clocks {clk_25m_m21 u_pcie_pll|*}] \
    -group [get_clocks {u_ddr2_pll|*clk[0] u_ddr2_pll|*clk[1]}] \
    -group [get_clocks {u_ddr2_pll|*clk[2]}] \
    -group [get_clocks {clk_25m_aa12}] \
    -group [get_clocks {clk_j10}] \
    -group [get_clocks {clk_user}] \
    -group [get_clocks {pcie_refclk *u_pcie|*}] \
    -group [get_clocks {altera_reserved_tck}]
set_false_path -from [get_ports {I_PCIE_RST I_K2 I_K3}]
set_false_path -to   [get_ports {O_LED4 O_LED5 O_LED6 O_LED7}]

# DDR2. The capture clock's phase is set at run time, so its input paths are
# calibrated, not timed; the frozen capture history and the BAR0 status window
# are read only while static.
set_false_path -from [get_ports {IO_DDR2_DQ[*]}]
