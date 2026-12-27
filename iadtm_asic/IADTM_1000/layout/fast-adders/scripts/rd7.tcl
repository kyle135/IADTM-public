source /root/asic/pl/hdr.tcl
estimate_parasitics -placement
set outs {}
foreach r [get_cells -hierarchical *u_sram] { foreach p [get_pins -of_objects $r] { if {[regexp {/dout1\[} [get_full_name $p]]} { lappend outs $p } } }
puts "dout1 pins [llength $outs]"
foreach c {tt ss} { set p [lindex [find_timing_paths -path_delay max -corner $c -through $outs] 0]; set s [get_property $p slack]; puts "READ $c slack $s period [expr 10-2*$s] [get_full_name [get_property $p startpoint]] -> [q_net [get_cells -of_objects [get_property $p endpoint]]]"
report_checks -path_delay max -corner $c -through $outs -fields {fanout cap slew} -digits 2 > r7/placed_${c}_from_macro.rpt }
report_checks -path_delay max -corner tt -fields {fanout cap slew} -digits 2
