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
#
# Two separate false-path groups are needed:
#   (a) clk_27m  — the raw 27 MHz board oscillator (drives the CPU PLL reference)
#   (b) CPU PLL derived clock (*u_cpu_pll*|clk[0], 100 MHz) — created by
#       derive_pll_clocks; used as i_src_clk in ddr_local_async_bridge.
#       TimeQuest treats this as a separate clock from clk_27m, so it must be
#       cut explicitly; otherwise the Gray-pointer FIFO crossings are analysed
#       as regular timing paths and flagged as CDC violations.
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

# CPU PLL-derived clock (100 MHz, u_cpu_pll c0) <-> DDR ALTMEMPHY clocks.
# The bridge ddr_local_async_bridge uses an async FIFO with Gray-coded pointer
# synchronizers; cut at clock boundaries so TimeQuest treats the synchronizer
# two-stage chain as MTBF-constrained rather than a timing-path violation.
set_false_path -from [get_clocks {*u_cpu_pll*|clk\[0\]}] -to [get_clocks {
	*|pll1|clk\[1\]
	*|pll1|clk\[2\]
	*|pll1|clk\[3\]
	*|pll1|clk\[4\]
}]
set_false_path -from [get_clocks {
	*|pll1|clk\[1\]
	*|pll1|clk\[2\]
	*|pll1|clk\[3\]
	*|pll1|clk\[4\]
}] -to [get_clocks {*u_cpu_pll*|clk\[0\]}]

# CPU PLL-derived clock and PCIe core clock are asynchronous domains.
# Crossings are handled via explicit CDC logic, so cut timing between domains.
set_false_path -from [get_clocks {*u_cpu_pll*|clk\[0\]}] -to [get_clocks {*coreclkout*}]
set_false_path -from [get_clocks {*coreclkout*}] -to [get_clocks {*u_cpu_pll*|clk\[0\]}]

# CP1 floating-point arithmetic is intentionally multi-cycle.
# coprocessor_1 holds cp1_ready low for 24 cycles after ADD/SUB/MUL/DIV/SQRT
# issue, and mips32_1 stalls the EX/RD pipeline while cp1_ready is low. This
# keeps the FP operand and destination state stable long enough for the fully
# combinational FP datapath to settle.
#
# The RTL documents FPU_LATENCY = 25, so allow 25 setup cycles and the matching
# 24-cycle hold adjustment for CP1-launched paths inside the stalled CPU core.
set_multicycle_path -setup 25 \
	-from [get_registers {
		*|ex_fp_*
		*|ex_cp1_*
		*|ex_mem_address[*]
		*|coprocessor_1:u_coprocessor_1|fpr[*][*]
		*|coprocessor_1:u_coprocessor_1|fpr_hi[*][*]
	}] \
	-to   [get_registers {mips32_1x2:u_cpu|*}]
set_multicycle_path -hold 24 \
	-from [get_registers {
		*|ex_fp_*
		*|ex_cp1_*
		*|ex_mem_address[*]
		*|coprocessor_1:u_coprocessor_1|fpr[*][*]
		*|coprocessor_1:u_coprocessor_1|fpr_hi[*][*]
	}] \
	-to   [get_registers {mips32_1x2:u_cpu|*}]

# periph_top AHB reads are intentionally two-cycle.
# The peripheral slave registers the address phase into ahb_*_r, drives HREADY
# low for one wait state, then returns HRDATA during the following data phase.
# That protocol gives the registered peripheral decode one additional cycle
# before the CPU consumes the read result.
set_multicycle_path -setup 2 \
	-from [get_registers {periph_top:u_periph|ahb_*_r*}] \
	-to   [get_registers {mips32_1x2:u_cpu|*}]
set_multicycle_path -hold 1 \
	-from [get_registers {periph_top:u_periph|ahb_*_r*}] \
	-to   [get_registers {mips32_1x2:u_cpu|*}]

# The direct-mapped cache controller latches cpu_addr into req_addr in S_IDLE
# and only returns cpu_ack/cpu_rdata later in S_RESPOND after TAG_CHECK
# (and potentially WRITEBACK/FILL). Even a cache hit therefore has at least a
# two-cycle request-to-response latency.
set_multicycle_path -setup 2 \
	-from [get_registers {*|direct_mapped_cache_controller:u_cache|req_addr[*]}] \
	-to   [get_registers {mips32_1x2:u_cpu|*}]
set_multicycle_path -hold 1 \
	-from [get_registers {*|direct_mapped_cache_controller:u_cache|req_addr[*]}] \
	-to   [get_registers {mips32_1x2:u_cpu|*}]

# reset_phy_clk_1x_n asynchronously asserts the CPU reset synchronizer; cut
# recovery/removal into the synchronizer flops themselves.
set_false_path -from [get_pins -hierarchical {*|reset_phy_clk_1x_n}] -to [get_registers {r_cpu_rst_n_sync[*]}]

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
