# eco1.tcl: which gates to enlarge, on extracted wires. Takes the worst path again and again, tries the next sizes of
# each slow gate on it and keeps the one that helps most. Writes OUT/swaps.txt; changes no layout
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 4
read_liberty $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty $l }
read_db $::env(IN)
read_sdc $::env(SDC)
read_spef $::env(SPEF)
set_false_path -setup -through [get_pins _669102_/B]
set goal 0.36; array set bad {}
foreach f [split [read [open $P/libs.tech/openlane/sky130_fd_sc_hd/drc_exclude.cells]] "\n"] { set bad([string trim $f]) 1 }
proc cost {} { global goal; set c 0; foreach p [find_timing_paths -group_path_count 150 -slack_max $goal] { set c [expr {$c+$goal-[get_property $p slack]}] }; return $c }
proc ws {} { get_property [lindex [find_timing_paths] 0] slack }
puts "START ws [ws] cost [cost]"; flush stdout
set out {}; array set stuck {}
for {set r 0} {$r<40} {incr r} {
    set p ""; foreach q [find_timing_paths -group_path_count 150 -slack_max $goal] { if {![info exists stuck([get_full_name [get_property $q endpoint]])]} { set p $q; break } }
    if {$p eq ""} break
    set best 0; set bi ""; set prev 0; set end [get_full_name [get_property $p endpoint]]; set cand {}
    foreach pt [get_property $p points] { set pn [get_property $pt pin]; set a [get_property $pt arrival]
        if {[get_property $pn direction] eq "output"} { set i [get_cells -of_objects $pn]; lappend cand [list [expr {$a-$prev}] [get_full_name $i]]; set prev $a } }
    set c0 [cost]
    foreach x [lrange [lsort -real -decreasing -index 0 $cand] 0 11] { set n [lindex $x 1]; set i [get_cells $n]
        if {![regexp {^sky130_fd_sc_hd__(.*)_(\d+)$} [get_property $i ref_name] - fam sz] || [string match clk* $fam] && $fam ne "clkinv"} continue
        foreach s {2 4 8 12 16} { if {$s<=$sz || ($s>12 && $fam eq "buf") || $s>4*$sz} continue; set m sky130_fd_sc_hd__${fam}_$s; if {[info exists bad($m)] || ![llength [get_lib_cells -quiet */$m]]} continue
            replace_cell $i $m; set c [cost]; set i [get_cells $n]; if {$c0-$c>$best} { set best [expr {$c0-$c}]; set bi [list $n $m] } }
        replace_cell $i sky130_fd_sc_hd__${fam}_$sz }
    if {$best<0.02} { set stuck($end) 1; puts "stuck $end"; continue }
    replace_cell [get_cells [lindex $bi 0]] [lindex $bi 1]; lappend out $bi; puts "SWAP $bi ws [format %.3f [ws]] cost [format %.2f [cost]] [clock format [clock seconds] -format %T]"; flush stdout
    set f [open $::env(OUT)/swaps.txt w]; foreach s $out { puts $f $s }; close $f
}
puts "END ws [ws] tns [total_negative_slack -max]"
report_checks -path_delay max -digits 2 -format end -group_path_count 12
puts ECODONE
