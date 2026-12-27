read_db d14/drt_30.odb; set b [ord::get_db_block]
set d 0; foreach i [$b getInsts] { if {[string match ANTENNA* [$i getName]]} {incr d} }; puts "diodes $d insts [llength [$b getInsts]] nets [llength [$b getNets]]"
check_placement -verbose; puts PLACEOK
foreach n {VPWR VGND} { if {[catch {check_power_grid -net $n} m]} { puts "GRID $n BAD $m" } else { puts "GRID $n connected" } }
