# anteco.tcl: after antfix.tcl. Takes the wires of every net with a moved cell away (REF: layout before), and writes the areas
# the guides must also cover to OUT/boxes.txt; saves OUT/eco.odb
set G 6900
if {[info exists ::env(REF)]} { read_db $::env(REF); set f [open $::env(OUT)/pos.txt w]; foreach i [[ord::get_db_block] getInsts] { set x [$i getBBox]; puts $f "[$i getName] [$x xMin] [$x yMin]" }; close $f; puts POSDONE; exit }
read_db $::env(IN); set b [ord::get_db_block]
set f [open $::env(OUT)/pos.txt]; while {[gets $f l]>=0} { set k [string first " " $l]; set pos([string range $l 0 $k-1]) [lrange [string range $l $k+1 end] 0 1] }; close $f
set o [open $::env(OUT)/boxes.txt w]; set mv 0; set di 0; set cut 0
proc box {o q x0 y0 x1 y1} { global G; puts $o "[$q getName] [expr {($x0/$G)*$G}] [expr {($y0/$G)*$G}] [expr {($x1/$G+1)*$G}] [expr {($y1/$G+1)*$G}]" }
foreach i [$b getInsts] { set n [$i getName]; set x [$i getBBox]; set a [list [$x xMin] [$x yMin] [$x xMax] [$x yMax]]
    if {![info exists pos($n)]} { incr di
        foreach t [$i getITerms] { set q [$t getNet]; if {$q eq "NULL" || [$q getSigType] in {POWER GROUND}} continue
            set bd 1e18; foreach u [$q getITerms] { if {[$u getInst] eq $i || [string match *diode* [[[$u getInst] getMaster] getName]]} continue; set y [$u getBBox]; set d [expr {abs([$y xMin]-[lindex $a 0])+abs([$y yMin]-[lindex $a 1])}]; if {$d<$bd} {set bd $d; set by $y} }
            box $o $q [expr {min([lindex $a 0],[$by xMin])}] [expr {min([lindex $a 1],[$by yMin])}] [expr {max([lindex $a 2],[$by xMax])}] [expr {max([lindex $a 3],[$by yMax])}] }
    } elseif {[lindex $a 0]!=[lindex $pos($n) 0] || [lindex $a 1]!=[lindex $pos($n) 1]} { incr mv; lassign $pos($n) ox oy
        foreach t [$i getITerms] { set q [$t getNet]; if {$q eq "NULL" || [$q getSigType] in {POWER GROUND}} continue
            set w [$q getWire]; if {$w ne "NULL"} { odb::dbWire_destroy $w; incr cut }
            box $o $q [expr {min($ox,[lindex $a 0])}] [expr {min($oy,[lindex $a 1])}] [expr {max($ox+[lindex $a 2]-[lindex $a 0],[lindex $a 2])}] [expr {max($oy+2720,[lindex $a 3])}] } } }
close $o; puts "new cells $di moved $mv more nets reopened $cut"; write_db $::env(OUT)/eco.odb; puts ANTECODONE
