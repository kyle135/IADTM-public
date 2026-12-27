# pl8.tcl: pl7.tcl with relay buffers for the write-side inputs of the memories. pl7.tcl: from the global placement of pl6.tcl (IN): a buffer beside every memory output, then electrical repair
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
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }
source /root/asic/pl/rc.tcl
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
foreach n [[ord::get_db_block] getNets] {
    if {[$n getSigType] eq "SIGNAL" && [llength [$n getITerms]] > 2000} { puts "left alone: [$n getName] [llength [$n getITerms]]"; $n setDoNotTouch 1 }
}
proc say {t} { foreach c {tt ss} { set p [lindex [find_timing_paths -path_delay max -corner $c] 0]; puts "STEP $t $c setup slack [get_property $p slack] | [clock format [clock seconds] -format %T]" }; flush stdout }
# A strong buffer right beside every memory output. The library lets these pins drive only 0.028 pF, and
# repair_design holds each buffer along the wire to the limit of the pin that starts it: chains of 20 buffers
set b [ord::get_db_block]; set db [ord::get_db]; set bm [$db findMaster sky130_fd_sc_hd__buf_8]; set tm [$db findMaster sky130_fd_sc_hd__tapvpwrvgnd_1]
# Some memories look into gaps that have no rows (cut_rows keeps the other cells out of them). Five short rows in the
# middle of each gap, for these buffers and their tap cells only: made after the global placement, so nothing else is there
set mem {}; foreach i [$b getInsts] { if {[[$i getMaster] isBlock]} { set x [$i getBBox]; lappend mem [list [$x xMin] [$x yMin] [$x xMax] [$x yMax]] } }
proc clear {x0 y0 x1 y1 h} { global mem; foreach m $mem { lassign $m a c d e; if {$x0<$d && $x1>$a && $y0<$e+$h && $y1>$c-$h} {return 0} }; return 1 }
set site [[lindex [$b getRows] 0] getSite]; set sw [$site getWidth]; set rh [$site getHeight]
set ys {}; foreach r [$b getRows] { set x [$r getBBox]; if {[$x xMax]-[$x xMin] > 1500000} { lappend ys [list [$x yMin] [$r getOrient] [$x xMin] [$x xMax]] } }
set ys [lsort -unique -integer -index 0 $ys]
# gaps: between the bottom and top edges of memories one above the other at the left and right die edges
set gaps {}; foreach m $mem { lassign $m a c d e; set nx 1e18; foreach q $mem { lassign $q f g h i; if {$f<$d && $h>$a && $g>=$e && $g<$nx} {set nx $g} }; if {$nx-$e < 150000} { lappend gaps [list $a $d $e $nx] } }
set nrow 0; set free {}
set lx [lindex [lindex [lsort -integer -index 2 $ys] 0] 2]
foreach gp [lsort -unique $gaps] {
    lassign $gp x0 x1 y0 y1; set mid [expr {($y0+$y1)/2}]
    set cand [lrange [lsort -integer -index 1 [lmap y $ys { list $y [expr {abs(int([lindex $y 0]+$rh/2-$mid))}] }]] 0 4]
    foreach q $cand { lassign [lindex $q 0] y o; set sx [expr {$lx + (int($x0)-$lx+$sw)/$sw*$sw}]; set n [expr {(int($x1)-$sx)/$sw}]
        if {[info exists done($sx,$y)]} continue; set done($sx,$y) 1
        if {![clear $sx $y [expr {$sx+$n*$sw}] [expr {$y+$rh}] 10000]} continue
        odb::dbRow_create $b gaprow_$nrow $site $sx $y $o HORIZONTAL $n $sw; lappend free [list $nrow $sx $y $o $n]; incr nrow
        # tap cells every 26 um, as in the other rows
        for {set t 0} {$t<$n} {incr t 56} { set c [odb::dbInst_create $b $tm gaptap_${nrow}_$t]; $c setOrient $o; $c setLocation [expr {$sx+$t*$sw}] $y; $c setPlacementStatus FIRM; set used($sx,$y,$t) 1 }
    }
}
puts "gap rows $nrow in [llength [lsort -unique $gaps]] gaps"
set rows {}; foreach r [$b getRows] { if {[string match gaprow_* [$r getName]]} continue; set x [$r getBBox]; lappend rows [list [$x xMin] [$x yMin] [$x xMax] [$x yMax]] }
set bw [expr {[$bm getWidth]/$sw}]; set k 0; set far 0; set ing 0
foreach i [$b getInsts] {
    if {![[$i getMaster] isBlock]} continue
    foreach it [$i getITerms] {
        if {![$it isOutputSignal]} continue
        set n [$it getNet]; if {$n eq "NULL" || [llength [$n getITerms]] < 2} continue
        set x [$it getBBox]; set px [expr {([$x xMin]+[$x xMax])/2}]; set py [expr {([$x yMin]+[$x yMax])/2}]
        set best 1e18; set gr {}
        foreach r $rows { lassign $r x0 y0 x1 y1; set cx [expr {min(max($px,$x0),$x1-6000)}]; set d [expr {abs($cx-$px)+abs($y0-$py)}]; if {$d<$best} { set best $d; set bx $cx; set by $y0 } }
        if {$best > 100000} {
            foreach f $free { lassign $f id sx y o ns; set w [expr {$sx+$ns*$sw}]; if {$px<$sx-5000 || $px>$w+80000 || abs($y-$py)>150000} continue
                set t0 [expr {min((int($px)-$sx)/$sw,$ns-$bw)}]
                for {set dt 0} {$dt<300} {incr dt} { foreach t [list [expr {$t0+$dt}] [expr {$t0-$dt}]] {
                    if {$t<0 || $t+$bw>$ns} continue; set ok 1; for {set u $t} {$u<$t+$bw} {incr u} { if {[info exists used($sx,$y,$u)]} {set ok 0; break} }; if {!$ok} continue
                    set d [expr {abs($sx+$t*$sw-$px)+abs($y-$py)}]; if {$d<$best} { set best $d; set gr [list $sx $y $o $t] } } }
            }
        }
        if {$best>$far} {set far $best}
        set m [odb::dbNet_create $b srambuf_net_$k]; set c [odb::dbInst_create $b $bm srambuf_$k]; incr k
        $it disconnect; $it connect $m; [$c findITerm A] connect $m; [$c findITerm X] connect $n
        if {$gr ne ""} { lassign $gr sx y o t; $c setOrient $o; $c setLocation [expr {$sx+$t*$sw}] $y; $c setPlacementStatus FIRM; incr ing; for {set u $t} {$u<$t+$bw} {incr u} { set used($sx,$y,$u) 1 }
        } else { $c setLocation [expr {int($bx)}] [expr {int($by)}]; $c setPlacementStatus PLACED }
    }
}
puts "memory output buffers $k, in the gaps $ing, farthest [expr {$far/1000.}] um"
# A relay buffer for every write-side input whose pin faces away from the logic. The global router starts from straight
# lines, over the memories if need be, and its few passes do not lead every wire around: a relay at the way round does.
set die [$b getDieArea]; set W [$die xMax]; set T [$die yMax]; set rk 0; set rfirm 0; set nedge 0
proc edgerows {cx top} { global b site sw rh lx W T edge nedge ys tm; set out {}
    # seven rows of 150 um between the memories and the die edge, around the gap beside the memory
    set y0 [lindex [lindex $ys 0] 0]; set o0 [lindex [lindex $ys 0] 1]; set o1 [expr {$o0 eq "R0" ? "MX" : "R0"}]
    set yb [expr {$top ? $T-49000 : 21000}]; set r0 [expr {int(ceil(double($yb-$y0)/$rh))}]
    set sx [expr {$lx + (int($cx)-75000-$lx)/$sw*$sw}]; set n 326
    for {set r 0} {$r<7} {incr r} { set y [expr {$y0+($r0+$r)*$rh}]; set o [expr {($r0+$r)%2 ? $o1 : $o0}]
        if {![clear $sx $y [expr {$sx+$n*$sw}] [expr {$y+$rh}] 3000]} { puts "edge row at $sx $y too near a memory"; continue }
        odb::dbRow_create $b edgerow_$nedge $site $sx $y $o HORIZONTAL $n $sw; incr nedge; lappend out [list $sx $y $o $n]
        for {set t 0} {$t<$n} {incr t 56} { set c [odb::dbInst_create $b $tm edgetap_${nedge}_$t]; $c setOrient $o; $c setLocation [expr {$sx+$t*$sw}] $y; $c setPlacementStatus FIRM; for {set u $t} {$u<$t+[$tm getWidth]/$sw} {incr u} { set ::used($sx,$y,$u) 1 } }
    }
    return $out }
# Rows across the near end of a gap that opens into the space between two memories (elsewhere the ordinary rows do)
proc mouthrows {cx yc} { global b site sw rh lx tm ys nmouth; set out {}; set y0 [lindex [lindex $ys 0] 0]; set o0 [lindex [lindex $ys 0] 1]; set o1 [expr {$o0 eq "R0" ? "MX" : "R0"}]
    set sx [expr {$lx + (int($cx)-29000-$lx+$sw)/$sw*$sw}]; set n [expr {57000/$sw}]; set r0 [expr {int(($yc-$y0)/$rh)+4}]
    for {set r 0} {$r<7} {incr r} { set y [expr {$y0+($r0+$r)*$rh}]; set o [expr {($r0+$r)%2 ? $o1 : $o0}]
        if {![clear $sx $y [expr {$sx+$n*$sw}] [expr {$y+$rh}] 10000]} { puts "mouth row at $sx $y too near a memory"; continue }
        odb::dbRow_create $b mouthrow_$nmouth $site $sx $y $o HORIZONTAL $n $sw; incr nmouth; lappend out [list $sx $y $o $n]
        set c [odb::dbInst_create $b $tm mouthtap_$nmouth]; $c setOrient $o; $c setLocation $sx $y; $c setPlacementStatus FIRM; for {set u 0} {$u<[$tm getWidth]/$sw} {incr u} { set ::used($sx,$y,$u) 1 }
    }
    return $out }
set nmouth 0; set r1 0
proc put {c slots lim} { global used sw bw
    foreach f $slots { lassign $f sx y o ns; set mid [expr {($ns-$bw)/2}]
        for {set d 0} {$d<=$mid && $d<=$lim} {incr d} { foreach t [list [expr {$mid+$d}] [expr {$mid-$d}]] { set fr 1; for {set u $t} {$u<$t+$bw} {incr u} { if {[info exists used($sx,$y,$u)]} {set fr 0; break} }
            if {$fr} { $c setOrient $o; $c setLocation [expr {$sx+$t*$sw}] $y; $c setPlacementStatus FIRM; for {set u $t} {$u<$t+$bw} {incr u} { set used($sx,$y,$u) 1 }; return 1 } } } }
    return 0 }
foreach i [$b getInsts] {
    if {![[$i getMaster] isBlock]} continue
    set x [$i getBBox]; set nm [$i getName]; set left [expr {([$x xMin]+[$x xMax])/2 < $W/2}]
    set atbot [expr {[$x yMin]<70000}]; set attop [expr {[$x yMax]>$T-70000}]
    if {[string match *u_dcache*data_sram* $nm]} { set kind D; set cx [expr {$left ? [$x xMax]+30000 : [$x xMin]-30000}]; set key "$cx,$attop"; if {![info exists edge($key)]} { set edge($key) [edgerows $cx $attop] }
    } elseif {[string match *u_dcache*tag_sram* $nm]} { set kind T
    } elseif {[string match *u_icache*data_sram* $nm]} { set kind I } else continue
    foreach it [$i getITerms] {
        if {[$it isOutputSignal]} continue; set pn [[$it getMTerm] getName]; if {![regexp {^(din0|wmask0|addr0|addr1)} $pn]} continue
        set n [$it getNet]; if {$n eq "NULL"} continue
        set q [$it getBBox]; set lo [expr {[$q yMin]-[$x yMin]<1000}]; set hi [expr {[$x yMax]-[$q yMax]<1000}]
        if {!$lo && !$hi} continue
        if {$kind ne "I" && !(($atbot && $lo) || ($attop && $hi))} continue
        if {$kind eq "I" && ![string match din0* $pn]} continue
        set m [odb::dbNet_create $b srelay_net_$rk]; set c [odb::dbInst_create $b $bm srelay_$rk]; incr rk
        $it disconnect; $it connect $m; [$c findITerm X] connect $m; [$c findITerm A] connect $n
        if {$kind eq "D"} {
            if {![put $c $edge($key) 52]} { error "no room for relay $nm $pn" }; incr rfirm
            # and one at the near end, straight across the gap from it: between the two there is no corner to take over a memory
            set m1 [odb::dbNet_create $b srelay_net1_$r1]; set c1 [odb::dbInst_create $b $bm srelay1_$r1]
            [$c findITerm A] disconnect; [$c findITerm A] connect $m1; [$c1 findITerm X] connect $m1; [$c1 findITerm A] connect $n
            set yc [expr {$attop ? [$x yMin]-50000 : [$x yMax]+50000}]
            if {![info exists mouth($key)]} { set mouth($key) {}; set q0 0; foreach r $rows { lassign $r a0 b0 a1 b1; if {$cx>$a0 && $cx<$a1 && abs($b0-$yc)<30000} {set q0 1} }; if {!$q0} { set mouth($key) [mouthrows $cx $yc] }; set cnt($key) 0; puts "gap at $cx top $attop: mouth rows [llength $mouth($key)]" }
            if {[llength $mouth($key)]} { if {![put $c1 $mouth($key) 70]} { error "no room at the mouth $nm $pn" }
            } else { set q0 $cnt($key); incr cnt($key); set yy [expr {$attop ? $yc-15000-($q0/8)*$rh : $yc+15000+($q0/8)*$rh}]; $c1 setLocation [expr {int($cx)-25000+($q0%8)*6000}] [expr {int($yy)}]; $c1 setPlacementStatus PLACED }
            incr r1
        } elseif {$kind eq "T"} { $c setLocation [expr {int($left ? [$x xMax]+45000 : [$x xMin]-50000)}] [expr {int($attop ? $T-40000 : 30000)}]; $c setPlacementStatus PLACED
        } else { $c setLocation [expr {$left ? 1145000 : $W-1150000}] [expr {int($lo ? [$q yMin]-45000 : [$q yMax]+42000)}]; $c setPlacementStatus PLACED }
    }
}
# Buffers that the global placement left behind the data caches, at the die edge, drove those pins and now feed the
# relays from the wrong side: over to the logic
set mv 0; foreach i [$b getInsts] { if {[[$i getMaster] isBlock] || [$i getPlacementStatus] eq "FIRM" || [string match srelay* [$i getName]] || [string match srambuf* [$i getName]]} continue
    set x [$i getBBox]; set yy [$x yMin]; set xx [$x xMin]; if {($yy<480000 || $yy>$T-480000) && ($xx<1546000 || $xx>$W-1546000)} {
        set dx [expr {1500000+($mv%16)*9000}]; set dy [expr {540000+(($mv/16)%12)*5440}]
        $i setLocation [expr {$xx<$W/2 ? $dx : $W-$dx}] [expr {$yy<$T/2 ? $dy : $T-$dy}]; incr mv } }
puts "moved from behind the data caches: $mv"
puts "relay buffers $rk, at the near end $r1, in edge rows $rfirm, edge rows $nedge"
stage pdn
pdngen -ripup
set_voltage_domain -name CORE -power VPWR -ground VGND
define_pdn_grid -name stdcell_grid -starts_with POWER -voltage_domain CORE -pins {met4 met5}
add_pdn_stripe -grid stdcell_grid -layer met4 -width 1.6 -pitch 76.8 -offset 16.32 -spacing 1.7 -starts_with POWER
add_pdn_stripe -grid stdcell_grid -layer met5 -width 8 -pitch 76.59 -offset 16.65 -spacing 1.7 -starts_with POWER
add_pdn_connect -grid stdcell_grid -layers {met4 met5}
add_pdn_stripe -grid stdcell_grid -layer met1 -width 0.48 -followpins
add_pdn_connect -grid stdcell_grid -layers {met1 met4}
define_pdn_grid -macro -default -name macro -starts_with POWER -halo {10 10}
add_pdn_connect -grid macro -layers {met4 met5}
pdngen
# (the grid is checked after the clock tree, when the cells sit in their rows: grid.tcl)
write_db $::env(OUT)/buf.odb
if {[info exists ::env(ONLY)]} exit
estimate_parasitics -placement
stage repair_design
repair_design -verbose
estimate_parasitics -placement; say designrepaired
write_db $::env(OUT)/rd.odb
stage DONE
