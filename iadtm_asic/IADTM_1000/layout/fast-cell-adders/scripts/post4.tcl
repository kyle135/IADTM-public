# post.tcl: cache reads, path families and a routing estimate on the placed chip
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 2
define_corners tt ss ff
read_liberty -corner tt $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty -corner ss $H/lib/sky130_fd_sc_hd__ss_100C_1v60.lib
read_liberty -corner ff $H/lib/sky130_fd_sc_hd__ff_n40C_1v95.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty -corner tt $l; read_liberty -corner ss $l; read_liberty -corner ff $l }
read_db $::env(OUT)/placed.odb
read_sdc $::env(SDC)
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
proc q_net {c} { set p [get_pins -quiet [get_full_name $c]/Q]; if {![llength $p]} {return [get_full_name $c]}; return [get_full_name [get_nets -of_objects $p]] }
proc fam {n} { regsub -all {\\} $n {} n; regsub {^u_cpu\.u_mips32_1x4\.} $n {} n; regsub -all {CPU_CORES\[\d+\]} $n {C} n; regsub -all {\[\d+\]} $n {} n; return $n }
proc groups {tag} {
    foreach c {tt ss} {
        set seen {}; set cnt {}
        foreach path [find_timing_paths -path_delay max -corner $c -sort_by_slack -group_path_count 20000 -endpoint_path_count 1 -slack_max 0] {
            set sc [get_cells -of_objects [get_property $path startpoint]]; set ep [get_property $path endpoint]; set s [get_property $path slack]
            set h [string match "*sky130_sram*" [get_property $sc ref_name]]
            set per [expr {10 - ($h ? 2 : 1) * $s}]
            set e [q_net [get_cells -of_objects $ep]]
            if {[string match "*sram*" $e]} { append e "/[lindex [split [get_full_name $ep] /] end]" }
            set k "[expr {$h?{READ }:{}}][fam [q_net $sc]] -> [fam $e]"; dict incr cnt $k
            if {![dict exists $seen $k] || [dict get $seen $k] < $per} { dict set seen $k $per }
        }
        set l {}; dict for {k v} $seen { lappend l [list $v [dict get $cnt $k] $k] }
        set o [open $::env(OUT)/${tag}_${c}_groups.txt w]
        foreach x [lsort -real -decreasing -index 0 $l] { puts $o [format "%6.2f %6d %s" {*}$x] }
        close $o
    }
}
estimate_parasitics -placement
puts "GROUPS [clock format [clock seconds] -format %T]"; flush stdout
set_routing_layers -signal met1-met5 -clock met3-met5
foreach {l a} {met1 0.2 met2 0.2 met3 0.2 met4 0.3 met5 0.3} { set_global_routing_layer_adjustment $l $a }
global_route -resistance_aware -allow_congestion -congestion_iterations 15 -verbose
estimate_parasitics -global_routing
write_global_route_segments $::env(OUT)/route.seg
foreach c {tt ss} { report_checks -path_delay max -corner $c -fields {fanout cap slew} -digits 2 > $::env(OUT)/routed_${c}_all.rpt }
foreach c {tt ss ff} { report_checks -path_delay min -corner $c -fields {fanout cap slew} -digits 2 > $::env(OUT)/hold_${c}.rpt; set n 0; set w 9; foreach x [find_timing_paths -path_delay min -corner $c -group_path_count 50000 -endpoint_path_count 1 -slack_max 0] { incr n; set z [get_property $x slack]; if {$z<$w} {set w $z} }; puts "HOLD $c failing $n worst $w" }
report_clock_skew -setup; report_clock_latency
set outs {}
foreach r [get_cells -hierarchical *u_sram] { foreach p [get_pins -of_objects $r] { if {[regexp {/dout1\[} [get_full_name $p]]} { lappend outs $p } } }
foreach c {tt ss} { set p [lindex [find_timing_paths -path_delay max -corner $c -through $outs] 0]; puts "READ $c period [expr 10-2*[get_property $p slack]]" }
groups routed
puts DONE
