# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Place and route mips32_1 alone with Vivado (out of context: no pins, no I/O buffers).
#
# vivado -mode batch -source pnr_vivado.tcl -tclargs \
#     <part> <period ns> <sources.f> <includes.f> [NAME=VALUE ...]
#
# Each NAME=VALUE is a parameter of mips32_1.  Paths from and to the ports are not timed:
# their other half is in the system around the core.  Writes summary.txt and the reports to
# the current directory.
#----------------------------------------------------------------------------------------
proc read_list {path} {
    set handle [open $path r]
    set items [split [string trim [read $handle]] "\n"]
    close $handle
    return $items
}

lassign $argv part period source_list include_list
set parameters [lrange $argv 4 end]
foreach source [read_list $source_list] {
    if {[file extension $source] ni {.vh .svh}} { read_verilog -sv $source }
}
set_msg_config -id {Synth 8-4445} -new_severity ERROR
set command [list synth_design -mode out_of_context -top mips32_1 -part $part \
    -include_dirs [lsearch -all -inline -regexp [read_list $include_list] .] \
    -verilog_define SYNTHESIS -verilog_define XILINX_VIVADO]
foreach parameter $parameters { lappend command -generic $parameter }
{*}$command

create_clock -name core_clk -period $period [get_ports i_clk]
# coprocessor_1 holds an FPU operation in EX for FPU_LATENCY = 25 cycles and keeps the nets
# its datapath ends on, so only paths through them get the allowance.  The names are exact:
# Vivado derives others from them inside the FPU (fp_result[0]_inferred_i_1_n_0).  With
# FPU_ENABLE = 0 they are still there here; opt_design removes them with the FPU.
set fpu_nets {}
foreach name {fp_result fp_overflow fp_underflow fp_invalid fp_div_by_zero fp_inexact
              fp_sqrt_result fp_sqrt_invalid fp_sqrt_inexact
              fp_cvt_ws_result fp_cvt_ws_invalid fp_cvt_ws_inexact
              fp_cvt_sw_result fp_cvt_sw_inexact} {
    lappend fpu_nets {*}[get_nets -quiet -hierarchical -regexp ".*u_coprocessor_1/${name}(\\\[\[0-9\]+\\\])?"]
}
puts "FPU nets: [llength $fpu_nets]"
if {[llength $fpu_nets] != 138} {
    error "expected 138 FPU result nets: the multicycle constraint would be wrong"
}
set_multicycle_path -setup 25 -through $fpu_nets
set_multicycle_path -hold  24 -through $fpu_nets

opt_design
place_design
phys_opt_design
route_design
phys_opt_design

report_utilization      -file utilization.rpt
report_utilization      -hierarchical -hierarchical_depth 3 -file utilization_hier.rpt
report_timing_summary   -file timing_summary.rpt
report_timing -max_paths 20 -nworst 1 -file setup_paths.rpt
report_route_status     -file route_status.rpt

set setup [lindex [get_timing_paths -setup] 0]
set hold  [lindex [get_timing_paths -hold] 0]
set slack [get_property SLACK $setup]
set handle [open summary.txt w]
puts $handle "part $part  parameters {$parameters}"
puts $handle [format "period %.3f  setup slack %.3f  hold slack %.3f" \
    $period $slack [get_property SLACK $hold]]
puts $handle [format "shortest period %.3f ns = %.1f MHz" \
    [expr {$period - $slack}] [expr {1000.0 / ($period - $slack)}]]
puts $handle "worst path [get_property STARTPOINT_PIN $setup] -> [get_property ENDPOINT_PIN $setup]"
puts $handle "logic levels [get_property LOGIC_LEVELS $setup]  logic [get_property DATAPATH_LOGIC_DELAY $setup]  net [get_property DATAPATH_NET_DELAY $setup]"
close $handle
puts [exec cat summary.txt]
