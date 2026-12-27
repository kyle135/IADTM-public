# pinbox.tcl: opens the wires of the nets in PINS and writes a guide box around every pin of the nets broken on met1 to PB
read_db $::env(IN); set b [ord::get_db_block]; set G 6900; array set done {}; set f [open $::env(PB) w]
foreach l [split [string trim [read [open $::env(PINS)]]] "\n"] { lassign $l i p lay; set q [[[$b findInst $i] findITerm $p] getNet]; set n [$q getName]; if {[info exists done($n)]} continue; set done($n) 1
  odb::dbWire_destroy [$q getWire]; if {$lay ne "met1"} continue
  foreach t [$q getITerms] { set x [$t getBBox]; puts $f "$n [expr {([$x xMin]/$G)*$G}] [expr {([$x yMin]/$G)*$G}] [expr {([$x xMax]/$G+1)*$G}] [expr {([$x yMax]/$G+1)*$G}]" } }
close $f; puts "reopened [array size done]"; write_db $::env(OUTDB); puts PBDONE
