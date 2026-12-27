# As sram-macros/sta_sram.tcl, plus FCSR.RM (it feeds only the 25-clock FP operations) and the FP condition
# asic_top with SRAM macros: same constraints as sta_asic_top.tcl, plus paths by macro direction
foreach l $::env(LIBS) { read_liberty $l }
read_verilog $::env(NETLIST)
link_design $::env(TOP)
create_clock -name core_clk -period 10 [get_ports $::env(CLK)]
set_clock_uncertainty 0.25 [get_clocks core_clk]
set_input_transition 0.15 [all_inputs]
set_false_path -from [get_ports $::env(RST)]
set rams [get_cells -hierarchical -filter "ref_name=~sky130_sram_*"]
puts "macros: [llength $rams]"
proc q_net {cell} {
    set p [get_pins -quiet [get_full_name $cell]/Q]
    if {![llength $p]} { return [get_full_name $cell] }
    set net [get_nets -of_objects $p]; if {![llength $net]} { return "" }
    return [get_full_name $net]
}
proc nm {pin} { return "[get_full_name $pin] ([q_net [get_cells -of_objects $pin]])" }
# half = 1 when launched on the falling edge: the shortest period then moves by twice the slack
proc worst {title half args} {
    set path [lindex [find_timing_paths -path_delay max -sort_by_slack -group_path_count 1 {*}$args] 0]
    if {$path eq ""} { puts "$title: no path"; return }
    set s [get_property $path slack]
    if {[string match "*sky130_sram*" [get_property [get_cells -of_objects [get_property $path startpoint]] ref_name]]} { set half 1 }
    puts [format "%s: slack %.2f, shortest period %.2f, %s -> %s" $title $s [expr {10 - ($half ? 2 : 1) * $s}] \
      [nm [get_property $path startpoint]] [nm [get_property $path endpoint]]]
}
set rn {}
foreach p [all_registers -async_pins] { foreach n [get_nets -of_objects $p] { dict set rn [get_full_name $n] 1 } }
foreach n [dict keys $rn] { set_false_path -through [get_nets $n] }
set_false_path -to [all_registers -async_pins]
set feeds {(^|\.)(o_cop2_cmd|ex_cp1_ctrl_adr|ex_cp_gpr_adr|ex_fp_op|u_coprocessor_1\.fpr|u_coprocessor_1\.r_rnd_rm)\[|u_coprocessor_1\.fcsr\[[01]\]$}
set cells {}
foreach c [all_registers -cells] { if {[regexp $feeds [q_net $c]]} { lappend cells $c } }
puts "registers feeding the FPU: [llength $cells]"
if {[llength $cells]} { set_false_path -from $cells }
# FP compares have two clocks (FP_COMPARE_PIPE) and the condition holds still in both; conditional
# moves, which write only the FPRs, have one
set conds {}; set fprs {}
foreach c [all_registers -cells] { set q [q_net $c]; if {[regexp {\.ex_fp_cond\[} $q]} { lappend conds $c } elseif {[regexp {u_coprocessor_1\.fpr\[} $q]} { lappend fprs $c } }
puts "FP condition registers: [llength $conds], FPR bits [llength $fprs]"
if {[llength $conds] && [llength $fprs]} { set_multicycle_path -setup 2 -from $conds; set_multicycle_path -setup 1 -from $conds -to $fprs }
set outs {}; set ins {}
foreach r $rams {
    foreach p [get_pins -of_objects $r] {
        set n [get_full_name $p]
        if {[regexp {/dout1\[} $n]} { lappend outs $p } elseif {[regexp {/(addr|csb|web|wmask|din)[01]} $n]} { lappend ins $p }
    }
}
puts "macro read data pins [llength $outs], input pins [llength $ins]"
worst "from a macro (read data, half cycle)" 1 -through $outs
report_checks -path_delay max -through $outs -fields {fanout cap slew} -digits 2 > $::env(OUT)_from_macro.rpt
worst "into a macro" 0 -to $ins
report_checks -path_delay max -to $ins -fields {fanout cap slew} -digits 2 > $::env(OUT)_to_macro.rpt
foreach k {addr1 csb1 addr0 csb0 din0 wmask0} {
    set s {}; foreach p $ins { if {[string match "*/${k}*" [get_full_name $p]]} { lappend s $p } }
    worst "  into $k" 0 -to $s
}
worst "all, without FPU and resets" 0
report_checks -path_delay max -fields {fanout cap slew} -digits 2 > $::env(OUT)_all.rpt
set_false_path -through $outs
worst "all but macro reads" 0
report_checks -path_delay max -fields {fanout cap slew} -digits 2 > $::env(OUT)_nomacro.rpt
