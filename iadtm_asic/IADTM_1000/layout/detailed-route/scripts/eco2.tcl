# eco2.tcl: puts the larger gates of SWAPS into the nearest free place of the routed layout IN, takes the wires of their
# nets away, and writes OUT/eco.odb and OUT/boxes.txt (net and area its guides must also cover, for ecoguide.py)
read_db $::env(IN); set b [ord::get_db_block]; set db [ord::get_db]
set G 6900; array set cells {}; set names {}
foreach l [split [string trim [read [open $::env(SWAPS)]]] "\n"] { lassign $l n m; set cells($n) $m; if {[lsearch -exact $names $n]<0} {lappend names $n} }
set all {}; foreach i [$b getInsts] { set x [$i getBBox]; lappend all [list [$x yMin] [$x xMin] [$x xMax] [$x yMax] [$i getName]] }
set rows [$b getRows]; set f [open $::env(OUT)/boxes.txt w]
foreach n $names {
    set i [$b findInst $n]; set x [$i getBBox]; set ox [$x xMin]; set oy [$x yMin]; set m [$db findMaster $cells($n)]; set w [$m getWidth]; set h [$m getHeight]
    set near {}; foreach a $all { lassign $a y0 x0 x1 y1 an; if {$an ne $n && $x1>$ox-90000 && $x0<$ox+90000 && $y1>$oy-20000 && $y0<$oy+20000} { lappend near $a } }
    set best 1e9
    foreach r $rows { set rb [$r getBBox]; set ry [$rb yMin]; if {abs($ry-$oy)>19000 || [$rb xMin]>$ox+80000 || [$rb xMax]<$ox-80000} continue
        set k0 [expr {int(ceil((max($ox-60000,[$rb xMin])-[$rb xMin])/460.0))}]
        for {set px [expr {[$rb xMin]+$k0*460}]} {$px<=min($ox+60000,[$rb xMax]-$w)} {incr px 460} { set d [expr {abs($px-$ox)+abs($ry-$oy)}]; if {$d>=$best} continue
            set ok 1; foreach a $near { lassign $a y0 x0 x1 y1; if {$x1>$px && $x0<$px+$w && $y1>$ry && $y0<$ry+$h} { set ok 0; break } }
            if {$ok} { set best $d; set bp [list $px $ry [$r getOrient]] } } }
    if {$best>1e8} { puts "NOROOM $n"; exit 1 }
    set nets {}; foreach t [$i getITerms] { set q [$t getNet]; if {$q ne "NULL" && ![string match POWER [$q getSigType]] && ![string match GROUND [$q getSigType]]} { lappend nets $q } }
    set k [lsearch -exact [lmap a $all {lindex $a 4}] $n]
    if {![$i swapMaster $m]} { puts "NOSWAP $n"; exit 1 }
    lassign $bp px ry o; set st [$i getPlacementStatus]; $i setPlacementStatus PLACED; $i setOrient $o; $i setLocation $px $ry
    lset all $k [list $ry $px [expr {$px+$w}] [expr {$ry+$h}] $n]
    foreach q $nets { set wr [$q getWire]; if {$wr ne "NULL"} { odb::dbWire_destroy $wr }
        puts $f "[$q getName] [expr {(min($ox,$px)/$G)*$G}] [expr {(min($oy,$ry)/$G)*$G}] [expr {((max($ox,$px)+$w)/$G+1)*$G}] [expr {((max($oy,$ry)+$h)/$G+1)*$G}]" }
    puts "ECO $n $cells($n) moved [expr {$best/1000.0}] um, nets [llength $nets]"
}
close $f; check_placement -verbose; write_db $::env(OUT)/eco.odb
set g 0; foreach q [$b getNets] { incr g [llength [$q getGuides]] }; puts "guides in db $g"; puts ECO2DONE
