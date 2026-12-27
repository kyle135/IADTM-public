# flow2.tcl: timing repair at the typical corner only, before and after a global route
# IN: database with electrical repair done (rd.odb); OUT: directory
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 2
read_liberty $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty $l }
read_db $::env(IN)
read_sdc $::env(OUT)/fp1.sdc
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
foreach f [split [read [open $P/libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells]] "\n"] { if {[string trim $f] ne ""} { catch {set_dont_use [string trim $f]} } }
foreach f {*lpflow* *probe* *__dly* *clkdly*} { catch {set_dont_use $f} }
foreach n [[ord::get_db_block] getNets] { if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 2000} { $n setDoNotTouch 1 } }
proc q_net {c} { set p [get_pins -quiet [get_full_name $c]/Q]; if {![llength $p]} {return [get_full_name $c]}; return [get_full_name [get_nets -of_objects $p]] }
proc say {t} { set p [lindex [find_timing_paths -path_delay max] 0]; set s [get_property $p slack]; puts [format "STEP %s %.2f %s -> %s tns %.0f | %s" $t [expr 10-$s] [q_net [get_cells -of_objects [get_property $p startpoint]]] [q_net [get_cells -of_objects [get_property $p endpoint]]] [total_negative_slack -max] [clock format [clock seconds] -format %T]]; flush stdout }
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }
estimate_parasitics -placement; say start
if {[info exists ::env(PLACE)]} {
    repair_timing -setup -setup_margin 0.3 -repair_tns 0 -verbose; say placerepair
    detailed_placement; estimate_parasitics -placement; say placed
    write_db $::env(OUT)/pr.odb
}
global_route -allow_congestion -congestion_iterations 15 -congestion_report_file $::env(OUT)/cong1.rpt -verbose
estimate_parasitics -global_routing; say routed
repair_design -verbose
global_route -start_incremental -allow_congestion
detailed_placement
global_route -end_incremental -allow_congestion
estimate_parasitics -global_routing; say designrepaired
write_db $::env(OUT)/prd.odb
repair_timing -setup -setup_margin 0.1 -repair_tns 0 -verbose
say timingrepaired
write_db $::env(OUT)/prt.odb
global_route -start_incremental -allow_congestion
detailed_placement
global_route -end_incremental -allow_congestion -congestion_report_file $::env(OUT)/cong2.rpt
estimate_parasitics -global_routing; say final
check_placement -verbose
write_db $::env(OUT)/placed.odb
puts FLOWDONE
