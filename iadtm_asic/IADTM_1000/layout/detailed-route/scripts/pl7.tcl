# pl7.tcl: from the global placement of pl6.tcl (IN): a buffer beside every memory output, then electrical repair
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
