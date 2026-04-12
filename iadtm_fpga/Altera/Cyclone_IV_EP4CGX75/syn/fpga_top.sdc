## ---------------------------------------------------------------------------
## SDC Timing Constraints — EP4CGX75CF23I7N  (Cyclone IV GX)
## Project : IADTM  fpga_top
## Tool    : Quartus Prime 18.0 Standard Edition  (TimeQuest)
## ---------------------------------------------------------------------------

#*************************************************************
# Time Format
#*************************************************************
set_time_format -unit ns -decimal_places 3


#*************************************************************
# Input Clocks
#*************************************************************

# 25 MHz differential reference -> ALTMEMPHY DDR2 PLL
create_clock -name {clk_25m} -period 40.000 [get_ports {I_CLK_25P00MHZ_P}]

# 27 MHz single-ended -> GXB calibration block
create_clock -name {clk_27m} -period 37.037 [get_ports {I_CLK_27P00MHZ}]

# 100 MHz PCIe reference clock (enters through GXB dedicated input)
create_clock -name {pcie_ref} -period 10.000 [get_ports {I_REFCLK}]


#*************************************************************
# Generated Clocks (derived by IP — constrain after IP output)
#*************************************************************

# Make generated clocks visible before the system-level exceptions below.
derive_pll_clocks
derive_clock_uncertainty


#*************************************************************
# Clock Groups  (asynchronous domains)
#*************************************************************

# CPU/control logic runs on clk_27m and crosses to DDR/PCIe domains via
# explicit CDC structures (async FIFOs / synchronizers).
# Note: Quartus 18.0 TimeQuest does not support -include_generated_clocks
# on get_clocks; use explicit clock-to-clock false paths below instead.


#*************************************************************
# False Paths
#*************************************************************

# Push-buttons are asynchronous inputs - no timing requirement.
set_false_path -from [get_ports {I_K2}]
set_false_path -from [get_ports {I_K3}]

# Async FIFO CDC between DDR-generated clocks and CPU/control logic.
# Generated clock names include square brackets, so use wildcard patterns with
# escaped brackets to match the clocks the DDR IP derives internally.
set_false_path -from [get_clocks {clk_27m}] -to [get_clocks {
	*|pll1|clk\[1\]
	*|pll1|clk\[2\]
	*|pll1|clk\[3\]
	*|pll1|clk\[4\]
	*|scan_clk|q_clock
	*ddr_capture
	*ddr_mimic
}]
set_false_path -from [get_clocks {
	*|pll1|clk\[1\]
	*|pll1|clk\[2\]
	*|pll1|clk\[3\]
	*|pll1|clk\[4\]
	*|scan_clk|q_clock
	*ddr_capture
	*ddr_mimic
}] -to [get_clocks {clk_27m}]

# reset_phy_clk_1x_n asynchronously asserts the CPU reset synchronizer; cut
# recovery/removal into the synchronizer flops themselves.
set_false_path -from [get_pins -hierarchical {*|reset_phy_clk_1x_n}] -to [get_registers {r_cpu_rstn_sync[*]}]

# LEDs are output-only status signals - no timing requirement.
set_false_path -to [get_ports {O_LED4}]
set_false_path -to [get_ports {O_LED5}]
set_false_path -to [get_ports {O_LED6}]
set_false_path -to [get_ports {O_LED7}]


#*************************************************************
# I/O Timing  (set when PCB trace delays are known)
#*************************************************************

# set_input_delay  -clock {clk_25m} -max 2.0 [get_ports {...}]
# set_output_delay -clock {clk_25m} -max 2.0 [get_ports {...}]
