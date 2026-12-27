# look.tcl: worst paths of a placed layout with fitted wire values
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
proc fam {n} { regsub -all {\\} $n {} n; regsub {^u_cpu\.u_mips32_1x4\.} $n {} n; regsub -all {CPU_CORES\[\d+\]} $n {C} n; regsub -all {\[\d+\]} $n {} n; return $n }
proc say {t} { set o ""; foreach d {max min} { set p [lindex [find_timing_paths -path_delay $d] 0]; append o [format " %s slack %.3f" [expr {$d eq "max" ? "setup" : "hold"}] [get_property $p slack]]; append o [format " tns %.1f" [total_negative_slack -$d]] }; puts "STEP $t$o | [clock format [clock seconds] -format %T]"; flush stdout }
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }

estimate_parasitics -placement; say look
report_checks -path_delay max -digits 2 -fields {fanout cap slew} -group_path_count 1
foreach x [find_timing_paths -path_delay max -group_path_count 3000 -slack_max 0] { set k "[fam [q_net [get_cells -of_objects [get_property $x startpoint]]]] -> [fam [q_net [get_cells -of_objects [get_property $x endpoint]]]]"; if {![info exists w($k)]} {set w($k) [get_property $x slack]; set c($k) 0}; incr c($k) }
set l {}; foreach k [array names w] { lappend l [list $w($k) $c($k) $k] }; foreach x [lrange [lsort -real -index 0 $l] 0 25] { puts "G $x" }
puts LOOKDONE
