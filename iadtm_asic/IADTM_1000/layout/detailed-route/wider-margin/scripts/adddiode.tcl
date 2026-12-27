# adddiode.tcl: a diode_2 in the free place nearest to each gate pin of PINS (vpins.py), more than one where the ratio is far
# over the limit. Existing wires stay; the router only has to join the diodes. Writes OUTDB, and guide areas to BOX
read_db $::env(IN); set b [ord::get_db_block]; set db [ord::get_db]; set G 6900
set m [$db findMaster sky130_fd_sc_hd__diode_2]; set w [$m getWidth]; set h [$m getHeight]
set want {}; foreach l [split [string trim [read [open $::env(PINS)]]] "\n"] { lassign $l i p lay a lim; if {[string match ANTENNA* $i]} continue; lappend want [list $i $p [expr {$a/$lim>8 ? 2 : 1}]] }
set pts {}; foreach q $want { lassign $q i p; set t [[$b findInst $i] findITerm $p]; set x [$t getBBox]; lappend pts [list [expr {([$x xMin]+[$x xMax])/2}] [expr {([$x yMin]+[$x yMax])/2}]] }
# cells near any wanted pin
array set bin {}; set B 60000
foreach i [$b getInsts] { set x [$i getBBox]; if {[$x xMax]-[$x xMin]>150000} continue; lappend bin([expr {[$x xMin]/$B}],[expr {[$x yMin]/$B}]) [list [$x xMin] [$x yMin] [$x xMax] [$x yMax]] }
set rows {}; foreach r [$b getRows] { set x [$r getBBox]; lappend rows [list [$x yMin] [$x xMin] [$x xMax] [$r getOrient]] }
set k 0; set f [open $::env(BOX) w]; set far 0; set none 0
foreach q $want pt $pts { lassign $q in pn cnt; lassign $pt cx cy; set net [[[$b findInst $in] findITerm $pn] getNet]
  for {set j 0} {$j<$cnt} {incr j} { set best 25000; set bp ""; set bx [expr {$cx/$B}]; set by [expr {$cy/$B}]; set near {}
    foreach dx {-1 0 1} { foreach dy {-1 0 1} { set key [expr {$bx+$dx}],[expr {$by+$dy}]; if {[info exists bin($key)]} { lappend near {*}$bin($key) } } }
    foreach r $rows { lassign $r ry x0 x1 o; if {abs($ry-$cy)>25000 || $x0>$cx+25000 || $x1<$cx-25000} continue
      set px [expr {$x0+int(ceil((max($cx-25000,$x0)-$x0)/460.0))*460}]
      for {} {$px+$w<=min($x1,$cx+25000)} {incr px 460} { set d [expr {abs($px+$w/2-$cx)+abs($ry+$h/2-$cy)}]; if {$d>=$best} continue
        set ok 1; foreach a $near { lassign $a a0 a1 a2 a3; if {$a2>$px && $a0<$px+$w && $a3>$ry && $a1<$ry+$h} { set ok 0; break } }
        if {$ok} { set best $d; set bp [list $px $ry $o] } } }
    if {$bp eq ""} { puts "NOROOM $in/$pn"; incr none; continue }
    lassign $bp px ry o; while {[$b findInst ANTENNA_X$::env(TAG)_$k] ne "NULL"} {incr k}
    set n [odb::dbInst_create $b $m ANTENNA_X$::env(TAG)_$k]; $n setOrient $o; $n setLocation $px $ry; $n setPlacementStatus PLACED; [$n findITerm DIODE] connect $net
    foreach t [$n getITerms] { set mt [[$t getMTerm] getName]; if {$mt eq "DIODE"} continue; set pw [expr {$mt in {VPWR VPB} ? "VPWR":"VGND"}]; set nn [$b findNet $pw]; if {$nn ne "NULL"} { $t connect $nn } }
    lappend bin([expr {$px/$B}],[expr {$ry/$B}]) [list $px $ry [expr {$px+$w}] [expr {$ry+$h}]]
    puts $f "[$net getName] [expr {(min($cx,$px)/$G)*$G}] [expr {(min($cy,$ry)/$G)*$G}] [expr {(max($cx,$px+$w)/$G+1)*$G}] [expr {(max($cy,$ry+$h)/$G+1)*$G}]"
    if {$best>8000} {incr far}; incr k } }
close $f; puts "added, over 8 um away $far, no room $none"; check_placement -verbose; write_db $::env(OUTDB); puts ADDDONE
