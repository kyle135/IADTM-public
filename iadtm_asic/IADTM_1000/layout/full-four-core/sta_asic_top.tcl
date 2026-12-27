# Pre-placement timing of asic_top's mapped netlist, typical corner (method of mips32_1/syn/sta_fpu_held.tcl)
set fh [open $::env(OUT)_paths.txt w]
read_liberty $::env(LIB)
read_verilog $::env(NETLIST)
link_design asic_top
create_clock -name core_clk -period 10 [get_ports i_clk]
set_clock_uncertainty 0.25 [get_clocks core_clk]
set_input_transition 0.15 [all_inputs]
set_false_path -from [get_ports i_rst_n]
proc q_net {cell} {
    set p [get_pins -quiet [get_full_name $cell]/Q]
    if {![llength $p]} { return [get_full_name $cell] }
    set net [get_nets -of_objects $p]
    if {![llength $net]} { return "" }
    return [get_full_name $net]
}
proc report_worst {title {d max}} {
    set path  [lindex [find_timing_paths -path_delay $d -sort_by_slack -group_path_count 1] 0]
    set slack [get_property $path slack]
    puts [format "%s: slack %.2f ns, period %.2f ns, %s -> %s" $title $slack [expr {10 - $slack}] \
        [get_property [get_property $path startpoint] full_name] [get_property [get_property $path endpoint] full_name]]
}
puts "registers: [llength [all_registers -cells]]"
# leave out every net that drives a flip-flop's asynchronous reset or set pin (unbuffered before placement)
set rn {}
foreach p [all_registers -async_pins] { foreach n [get_nets -of_objects $p] { dict set rn [get_full_name $n] 1 } }
puts "reset nets left out: [dict size $rn]"
foreach n [dict keys $rn] { set_false_path -through [get_nets $n] }
foreach c [all_registers -cells] { if {[regexp {u_reset_synchronizer} [get_full_name $c]]} { puts "reset register [get_full_name $c]"; set_false_path -from $c } }
set_false_path -to [all_registers -async_pins]
report_worst "all paths in one cycle, resets left out"
report_checks -path_delay max -fields {fanout cap slew} -digits 2 > $::env(OUT)_worst.rpt
set feeds_fpu {(^|[./])(o_cop2_cmd|ex_cp1_ctrl_adr|ex_cp_gpr_adr|ex_fp_op|u_coprocessor_1[./]fpr)\[}
set cells {}
foreach cell [all_registers -cells] { if {[regexp $feeds_fpu [q_net $cell]]} { lappend cells $cell } }
puts "registers feeding the FPU: [llength $cells]"
if {[llength $cells]} { set_false_path -from $cells }
report_worst "without the FPU's paths"
report_checks -path_delay max -fields {fanout cap slew} -digits 2 > $::env(OUT)_nofpu.rpt
foreach p [find_timing_paths -path_delay max -sort_by_slack -group_path_count 4000 -endpoint_path_count 1] {
    set s [q_net [get_cells -of_objects [get_property $p startpoint]]]; set e [q_net [get_cells -of_objects [get_property $p endpoint]]]
    puts $::fh "[get_property $p slack] $s $e"
}
report_worst "hold" min
report_check_types -max_slew -max_capacitance -violators > $::env(OUT)_drv.rpt
