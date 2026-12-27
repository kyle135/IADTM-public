# opens.tcl: nets with two or more pins and no wires, in the detail-routed layout IN
read_db $::env(IN); set n 0; set b [ord::get_db_block]
foreach q [$b getNets] { if {[$q getSigType] in {POWER GROUND}} continue; if {[$q getWire] eq "NULL" && [llength [$q getITerms]]+[llength [$q getBTerms]]>1} { incr n; if {$n<6} {puts "[$q getName] [llength [$q getITerms]]"} } }
puts "NOWIRE $n of [llength [$b getNets]] nets"
