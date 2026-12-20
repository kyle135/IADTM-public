# Author: Kyle D. Gilsdorf
# Pre-placement timing of a mapped sky130 netlist of mips32_1 or mips32_1x2, with and without
# the FPU's paths.  The core holds an FPU operation in EX for FPU_LATENCY (25) cycles, but
# synthesis flattens the FPU and drops its net names, so its paths cannot be named with
# -through.  The registers that feed it (FPR file, operand selects, operation) are left out
# as startpoints instead; a one-cycle path from those same registers is left out with them.
# Reset is left out too: its net has no buffers before placement.
#
#   LIB=<sky130_fd_sc_hd__tt_025C_1v80.lib> NETLIST=<top>.nl.v TOP=mips32_1 CLK=i_clk \
#     RST=i_rst_n sta -no_splash -exit sta_fpu_held.tcl
read_liberty $::env(LIB)
read_verilog $::env(NETLIST)
link_design $::env(TOP)
create_clock -name core_clk -period 10 [get_ports $::env(CLK)]
set_clock_uncertainty 0.25 [get_clocks core_clk]
set_input_transition 0.15 [all_inputs]
set_false_path -from [get_ports $::env(RST)]

proc q_net {cell} {
    set net [get_nets -of_objects [get_pins [get_full_name $cell]/Q]]
    if {![llength $net]} { return "" }
    return [get_full_name $net]
}
proc report_worst {title} {
    set path  [lindex [find_timing_paths -path_delay max -sort_by_slack -group_path_count 1] 0]
    set slack [get_property $path slack]
    puts [format "%s: slack %.2f ns, period %.2f ns, %s -> %s" $title $slack [expr {10 - $slack}] \
        [q_net [get_cells -of_objects [get_property $path startpoint]]] \
        [q_net [get_cells -of_objects [get_property $path endpoint]]]]
}

report_worst "all paths in one cycle"
set feeds_fpu {(^|\.)(o_cop2_cmd|ex_cp1_ctrl_adr|ex_cp_gpr_adr|ex_fp_op|u_coprocessor_1\.fpr)\[}
set cells {}
foreach cell [all_registers -cells] {
    if {[regexp $feeds_fpu [q_net $cell]]} { lappend cells $cell }
}
puts "registers feeding the FPU: [llength $cells]"
set_false_path -from $cells
report_worst "without the FPU's paths"
