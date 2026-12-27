# cmp.tcl: the estimate with fitted wire values (rc.tcl) on the layout whose detailed wires were extracted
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
foreach r {place} { estimate_parasitics -placement; say est_$r; report_checks -path_delay max -digits 2 }
puts ESTDONE
global_route -congestion_iterations 2 -resistance_aware -allow_congestion
estimate_parasitics -global_routing; say est_route; report_checks -path_delay max -digits 2
report_clock_latency
foreach p {_725289_/CLK _726066_/CLK} { report_checks -to $p -format end }
puts CMPDONE
