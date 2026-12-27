# conn.tcl: signal pins that no wire or via of their net touches, in the detail-routed layout IN. ALL=1 looks at every net,
# else only at nets with an antenna diode
proc shapes {w} { set r {}; set it [odb::new_dbWirePathItr]; set p [odb::new_dbWirePath]; set ps [odb::new_dbWirePathShape]
  odb::dbWirePathItr_begin $it $w
  while {[odb::dbWirePathItr_getNextPath $it $p]} { while {[odb::dbWirePathItr_getNextShape $it $ps]} { set s [odb::dbWirePathShape_shape_get $ps]
    lappend r [list [odb::dbShape_xMin $s] [odb::dbShape_yMin $s] [odb::dbShape_xMax $s] [odb::dbShape_yMax $s]] } }
  odb::delete_dbWirePathItr $it; odb::delete_dbWirePath $p; odb::delete_dbWirePathShape $ps; return $r }
read_db $::env(IN); set b [ord::get_db_block]; set bad 0; set tot 0; set nn 0
foreach q [$b getNets] { if {[$q getSigType] in {POWER GROUND}} continue; set ts [$q getITerms]; if {[llength $ts]+[llength [$q getBTerms]]<2} continue
  if {!$::env(ALL)} { set d 0; foreach t $ts { if {[string match ANTENNA* [[$t getInst] getName]]} {set d 1; break} }; if {!$d} continue }
  incr nn; set w [$q getWire]; set sh [expr {$w eq "NULL" ? {} : [shapes $w]}]
  foreach t $ts { incr tot; set x [$t getBBox]; set x0 [$x xMin]; set y0 [$x yMin]; set x1 [$x xMax]; set y1 [$x yMax]; set ok 0
    foreach a $sh { lassign $a a0 a1 a2 a3; if {$a2>=$x0 && $a0<=$x1 && $a3>=$y0 && $a1<=$y1} { set ok 1; break } }
    if {!$ok} { incr bad; if {$bad<8} {puts "OPEN [[$t getInst] getName]/[[$t getMTerm] getName] [$q getName]"} } } }
puts "CONN nets $nn pins $tot open $bad"
