# reopen.tcl: takes away the wires of every net that got a diode from adddiode.tcl. The router leaves a net with wires as it
# is, new pins and all, and does not report the open pin
read_db $::env(IN); set b [ord::get_db_block]; array set done {}
foreach i [$b getInsts] { if {![string match ANTENNA_X* [$i getName]]} continue; set q [[$i findITerm DIODE] getNet]; if {[info exists done([$q getName])]} continue; set done([$q getName]) 1; odb::dbWire_destroy [$q getWire] }
puts "nets reopened [array size done]"; write_db $::env(OUT)
