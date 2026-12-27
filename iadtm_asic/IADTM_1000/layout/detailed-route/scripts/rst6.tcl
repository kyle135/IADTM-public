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
proc q_net {c} { set p [get_pins -quiet [get_full_name $c]/Q]; if {![llength $p]} {return [get_full_name $c]}; return [get_full_name [get_nets -of_objects $p]] }
proc say {t} { set o ""; foreach d {max min} { set p [lindex [find_timing_paths -path_delay $d] 0]; append o [format " %s slack %.3f" [expr {$d eq "max" ? "setup" : "hold"}] [get_property $p slack]]; append o [format " tns %.1f" [total_negative_slack -$d]] }; puts "STEP $t$o | [clock format [clock seconds] -format %T]"; flush stdout }
# rsttree.tcl: buffers for the reset nets of a placed layout (IN), which flow1..8 left as single nets of up to 11,838 pins
estimate_parasitics -placement; say start
set rn {}
foreach n [[ord::get_db_block] getNets] { if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 2000} { $n setDoNotTouch 0; lappend rn [$n getName]; puts "reset [$n getName] [llength [$n getITerms]] pins" } }
# (the constraints read here leave out the constant on the reset nets, or repair_design passes them by)
puts "T [clock format [clock seconds] -format %T]"; flush stdout
repair_design -verbose
puts "T [clock format [clock seconds] -format %T]"
detailed_placement; check_placement; estimate_parasitics -placement; say resettree
set big 0; foreach n [[ord::get_db_block] getNets] { if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 100} { incr big } }; puts "signal nets over 100 pins: $big"
write_db $::env(OUT)/pr.odb
