# pl5.tcl: from the floorplan database of pl3h.tcl (IN, SDC): power grid, then placement as in pl3h.tcl.  ONLY=pdn stops after the grid
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 4
proc stage {s} { puts "=== $s [clock format [clock seconds] -format %H:%M:%S]"; flush stdout }
define_corners tt ss
read_liberty -corner tt $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty -corner ss $H/lib/sky130_fd_sc_hd__ss_100C_1v60.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty -corner tt $l; read_liberty -corner ss $l }
read_db $::env(IN)
read_sdc $::env(SDC)
foreach f [split [read [open $P/libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells]] "\n"] { if {[string trim $f] ne ""} { catch {set_dont_use [string trim $f]} } }
foreach f {*lpflow* *probe* *__dly* *clkdly*} { catch {set_dont_use $f} }
stage pdn
# Rows of a few um between a memory and the die edge have no strap over them: out, with their tap cells
set gone 0; set taps 0; set b [ord::get_db_block]; set bad {}
foreach r [$b getRows] { set x [$r getBBox]; if {[$x xMax]-[$x xMin] < 20000} { lappend bad [list [$x xMin] [$x yMin] [$x xMax] [$x yMax]]; odb::dbRow_destroy $r; incr gone } }
foreach q $bad { lappend key([lindex $q 1]) $q }
foreach i [$b getInsts] {
    if {![$i isPlaced] || [[$i getMaster] isBlock]} continue
    set x [$i getBBox]; set y [$x yMin]; if {![info exists key($y)]} continue
    foreach q $key($y) { if {[$x xMin]>=[lindex $q 0] && [$x xMax]<=[lindex $q 2]} { odb::dbInst_destroy $i; incr taps; break } }
}
puts "short rows removed $gone, tap cells $taps, rows left [llength [$b getRows]]"
foreach {n t} {VPWR POWER VGND GROUND} { set b [ord::get_db_block]; set x [$b findNet $n]; if {$x eq "NULL"} { set x [odb::dbNet_create $b $n] }; $x setSpecial; $x setSigType $t }
add_global_connection -net VPWR -inst_pattern .* -pin_pattern {^(VPWR|VPB|vccd1)$} -power
add_global_connection -net VGND -inst_pattern .* -pin_pattern {^(VGND|VNB|vssd1)$} -ground
global_connect
set_voltage_domain -name CORE -power VPWR -ground VGND
define_pdn_grid -name stdcell_grid -starts_with POWER -voltage_domain CORE -pins {met4 met5}
add_pdn_stripe -grid stdcell_grid -layer met4 -width $::env(VW) -pitch 76.8 -offset 16.32 -spacing 1.7 -starts_with POWER
add_pdn_stripe -grid stdcell_grid -layer met5 -width $::env(HW) -pitch 76.59 -offset 16.65 -spacing 1.7 -starts_with POWER
add_pdn_connect -grid stdcell_grid -layers {met4 met5}
add_pdn_stripe -grid stdcell_grid -layer met1 -width 0.48 -followpins
add_pdn_connect -grid stdcell_grid -layers {met1 met4}
define_pdn_grid -macro -default -name macro -starts_with POWER -halo {10 10}
add_pdn_connect -grid macro -layers {met4 met5}
pdngen
write_db $::env(OUT)/pdn.odb
foreach n {VPWR VGND} { if {[catch {check_power_grid -net $n} m]} { puts "GRID $n BAD $m" } else { puts "GRID $n connected" } }
# every row must have both rails under a strap's reach
set rails 0; foreach n {VPWR VGND} { foreach w [[$b findNet $n] getSWires] { foreach x [$w getWires] { if {![$x isVia] && [[$x getTechLayer] getName] eq "met1"} { incr rails } } } }
puts "met1 rails $rails"
stage pdndone
if {[info exists ::env(ONLY)]} exit
# The cells' own power pins come off the nets until the detailed router: with them on, every new
# buffer makes the timer walk 400,000 pins. The grid itself stays. power.tcl puts them back.
clear_global_connect
foreach n {VPWR VGND} { set k 0; foreach it [[$b findNet $n] getITerms] { if {![[[$it getInst] getMaster] isBlock]} { $it disconnect; incr k } }; puts "$n: $k cell pins off, [llength [[$b findNet $n] getITerms]] left" }
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }
source /root/asic/pl/rc.tcl
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
foreach n [[ord::get_db_block] getNets] {
    if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 2000} { puts "left alone: [$n getName] [llength [$n getITerms]]"; $n setDoNotTouch 1 }
}
proc say {t} { foreach c {tt ss} { set p [lindex [find_timing_paths -path_delay max -corner $c] 0]; puts "STEP $t $c setup slack [get_property $p slack] | [clock format [clock seconds] -format %T]" }; flush stdout }
stage global_placement
global_placement -density $::env(DENSITY) -timing_driven -pad_left 1 -pad_right 1
write_db $::env(OUT)/gpl.odb
estimate_parasitics -placement
stage repair_design
repair_design -verbose
estimate_parasitics -placement; say designrepaired
write_db $::env(OUT)/rd.odb
stage DONE
