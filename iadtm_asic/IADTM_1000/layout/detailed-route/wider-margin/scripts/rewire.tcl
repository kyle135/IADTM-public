# rewire.tcl: IDLE_READY = 1 in the finished layout: _669105_ (nand2) takes _082040_ (ready, or no external data phase)
# on both inputs; the gate that added the address decode (_669102_) goes. Opens the nets it touches
read_db $::env(IN); set b [ord::get_db_block]
set g [$b findInst _669105_]; set old [$b findNet _082039_]; set new [$b findNet _082040_]
set c [$b findInst _669102_]; set nb [$b findNet net105967]; set na [$b findNet net125885]
foreach n [list $old $new $nb $na] { set w [$n getWire]; puts "[$n getName] pins [llength [$n getITerms]]"; if {$w ne "NULL"} { odb::dbWire_destroy $w } }
set t [$g findITerm A]; $t disconnect; $t connect $new
odb::dbInst_destroy $c; odb::dbNet_destroy $old
set x [$g getBBox]; puts "gate at [$x xMin] [$x yMin]"
foreach n [list $new $nb $na] { puts "[$n getName]: [lmap q [$n getITerms] {string cat [[$q getInst] getName] / [[$q getMTerm] getName]}]" }
write_db $::env(OUT); puts REWIREDONE
