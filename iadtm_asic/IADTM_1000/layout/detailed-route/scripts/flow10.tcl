# flow10.tcl: flow9.tcl with more rounds of setup repair
# flow6.tcl: as flow5.tcl, with antenna diodes and routing guides for the detailed router; was flow3.tcl: as flow2c.tcl, on a layout with a clock tree, with hold repair: timing repair at the typical corner only, before and after a global route
# IN: database with electrical repair done (rd.odb); OUT: directory
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 2
# ff only matters for hold: it is never the slowest for setup
define_corners tt ff
read_liberty -corner tt $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty -corner ff $H/lib/sky130_fd_sc_hd__ff_n40C_1v95.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty -corner tt $l; read_liberty -corner ff $l }
read_db $::env(IN)
read_sdc $::env(SDC)
source /root/asic/pl/rc.tcl
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
foreach f [split [read [open $P/libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells]] "\n"] { if {[string trim $f] ne ""} { catch {set_dont_use [string trim $f]} } }
foreach f {*lpflow* *probe* *__dly* *clkdly*} { catch {set_dont_use $f} }
foreach n [[ord::get_db_block] getNets] { if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 2000} { $n setDoNotTouch 1 } }
proc q_net {c} { set p [get_pins -quiet [get_full_name $c]/Q]; if {![llength $p]} {return [get_full_name $c]}; return [get_full_name [get_nets -of_objects $p]] }
proc say {t} { set o ""; foreach d {max min} { set p [lindex [find_timing_paths -path_delay $d] 0]; append o [format " %s slack %.3f" [expr {$d eq "max" ? "setup" : "hold"}] [get_property $p slack]]; append o [format " tns %.1f" [total_negative_slack -$d]] }; puts "STEP $t$o | [clock format [clock seconds] -format %T]"; flush stdout }
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }
# The clock tree's wide-wire rules go: when the global router drops one in a crowded spot it
# miscounts and stops (GRT-0228)
set nd 0; foreach n [[ord::get_db_block] getNets] { set r [$n getNonDefaultRule]; if {$r ne "NULL"} { incr nd; set rn [$r getName]; $n setNonDefaultRule NULL } }; puts "non-default rules cleared: $nd"
estimate_parasitics -placement; say start
if {[info exists ::env(PLACE)]} {
    repair_timing -setup -setup_margin 0.3 -repair_tns 100 -verbose; say placerepair
    repair_timing -setup -setup_margin 0.5 -repair_tns 100; say placerepair2
    detailed_placement; estimate_parasitics -placement; say placed
    write_db $::env(OUT)/pr.odb
}
global_route -congestion_iterations 2 -resistance_aware -allow_congestion  -congestion_report_file $::env(OUT)/cong1.rpt -verbose
source /root/asic/pl/rcg.tcl
estimate_parasitics -global_routing; say routed
repair_design -verbose
global_route -congestion_iterations 2 -resistance_aware -start_incremental -allow_congestion
detailed_placement
global_route -congestion_iterations 2 -resistance_aware -end_incremental -allow_congestion
estimate_parasitics -global_routing; say designrepaired
write_db $::env(OUT)/prd.odb
repair_timing -setup -setup_margin 0.3 -repair_tns 100 -verbose
say setuprepaired
repair_timing -setup -setup_margin 0.5 -repair_tns 100; say setuprepaired2
repair_timing -setup -setup_margin 0.5 -repair_tns 100; say setuprepaired3
repair_timing -hold -hold_margin 0.03 -setup_margin 0.05 -verbose
say timingrepaired
write_db $::env(OUT)/prt.odb
global_route -congestion_iterations 2 -resistance_aware -start_incremental -allow_congestion
detailed_placement
global_route -congestion_iterations 2 -resistance_aware -end_incremental -allow_congestion -congestion_report_file $::env(OUT)/cong2.rpt
estimate_parasitics -global_routing; say beforeantenna
puts "ANTENNA nets [check_antennas]"
repair_antennas sky130_fd_sc_hd__diode_2 -iterations 5 -allow_congestion
puts "ANTENNA nets after [check_antennas]"
write_guides $::env(OUT)/route.guide
estimate_parasitics -global_routing; say final
check_placement -verbose
write_db $::env(OUT)/placed.odb
puts FLOWDONE
