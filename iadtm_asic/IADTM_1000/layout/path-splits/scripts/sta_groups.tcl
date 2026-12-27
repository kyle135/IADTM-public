# After sta_sram.tcl's constraints: the worst path to every endpoint, by register family
set part [split [read [open /mnt/project-files/asic-synthesis/sram-macros/sta_sram.tcl]] "\n"]
set keep {}
foreach l $part { if {[string match "set outs*" $l]} break; lappend keep $l }
eval [join $keep "\n"]
proc fam {n} { regsub {^u_cpu\.u_mips32_1x4\.} $n {} n; regsub -all {CPU_CORES\[\d+\]} $n {C} n; regsub -all {\[\d+\]} $n {} n; return $n }
set seen {}
foreach path [find_timing_paths -path_delay max -sort_by_slack -group_path_count 60000 -endpoint_path_count 1 -slack_max 0] {
    set sp [get_property $path startpoint]; set ep [get_property $path endpoint]
    set sc [get_cells -of_objects $sp]; set s [get_property $path slack]
    set h [string match "*sky130_sram*" [get_property $sc ref_name]]
    set per [expr {10 - ($h ? 2 : 1) * $s}]
    set e [q_net [get_cells -of_objects $ep]]
    if {[string match "*sram*" $e]} { append e "/[lindex [split [get_full_name $ep] /] end]" }
    set k "[fam [q_net $sc]] -> [fam $e]"
    dict incr cnt $k
    if {![dict exists $seen $k] || [dict get $seen $k] < $per} { dict set seen $k $per }
}
set o [open $::env(OUT)_groups.txt w]
set l {}; dict for {k v} $seen { lappend l [list $v [dict get $cnt $k] $k] }
foreach x [lsort -real -decreasing -index 0 $l] { puts $o [format "%6.2f %6d %s" {*}$x] }
close $o
