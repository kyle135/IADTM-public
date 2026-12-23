# Author: Kyle D. Gilsdorf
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

# CPU: CP1 floating-point arithmetic is multi-cycle: coprocessor_1 holds an ADD, SUB,
# MUL, DIV, SQRT or conversion in EX for FPU_LATENCY = 25 clocks while its combinational
# datapath settles, and captures the result and flags on the last one. Only paths
# through that arithmetic's outputs (the nets coprocessor_1 marks FP_KEEP) get 25 clocks
# (1 us at the 25 MHz CPU clock). MFC1, MOV/NEG/ABS and C.cond stay single-cycle. Do not
# name the cells inside the FP units: they include the compare, and synthesis shares
# others with it. Update the numbers if FPU_LATENCY changes.
set cp1_fp_pins [get_pins -nowarn -compatibility_mode {__none__}]
foreach n {
    fp_result fp_overflow fp_underflow fp_invalid fp_div_by_zero fp_inexact
    fp_sqrt_result fp_sqrt_invalid fp_sqrt_inexact
    fp_cvt_ws_result fp_cvt_ws_invalid fp_cvt_ws_inexact
    fp_cvt_sw_result fp_cvt_sw_inexact
} {
    set p [get_pins -nowarn -compatibility_mode "*u_coprocessor_1|${n}*|combout"]
    if {[get_collection_size $p] == 0} {
        post_message -type critical_warning "gx75_bringup.sdc: no pins for coprocessor_1 $n; its paths are timed as single-cycle"
    }
    set cp1_fp_pins [add_to_collection $cp1_fp_pins $p]
}
set_multicycle_path -setup 25 -through $cp1_fp_pins
set_multicycle_path -hold  24 -through $cp1_fp_pins

# DDR2 read capture: the per-lane slot select r_cfg is loaded only in S_IDLE,
# together with r_t <= 0, and the capture registers sample the slot multiplexer
# at r_t = 22, so r_cfg is steady for at least 22 cycles. Two cycles is plenty.
set ddr2_cfg [get_registers -nowarn {*u_ddr2|r_cfg[*]}]
set ddr2_cap [get_registers -nowarn {*u_ddr2|r_rbeat[*] *u_ddr2|r_burst[*] *u_ddr2|o_bus_rdata[*]}]
set_multicycle_path -setup 2 -from $ddr2_cfg -to $ddr2_cap
set_multicycle_path -hold  1 -from $ddr2_cfg -to $ddr2_cap
