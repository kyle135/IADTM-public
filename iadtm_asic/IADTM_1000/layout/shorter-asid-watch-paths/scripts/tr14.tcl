# post.tcl: cache reads, path families and a routing estimate on the placed chip
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 4
define_corners tt ss
read_liberty -corner tt $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_liberty -corner ss $H/lib/sky130_fd_sc_hd__ss_100C_1v60.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty -corner tt $l; read_liberty -corner ss $l }
read_db $::env(OUT)/placed.odb
read_sdc $::env(OUT)/fp.sdc
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
proc q_net {c} { set p [get_pins -quiet [get_full_name $c]/Q]; if {![llength $p]} {return [get_full_name $c]}; return [get_full_name [get_nets -of_objects $p]] }
proc fam {n} { regsub -all {\\} $n {} n; regsub {^u_cpu\.u_mips32_1x4\.} $n {} n; regsub -all {CPU_CORES\[\d+\]} $n {C} n; regsub -all {\[\d+\]} $n {} n; return $n }

proc groups {tag} {
    foreach c {tt ss} {
        set seen {}; set cnt {}
        foreach path [find_timing_paths -path_delay max -corner $c -sort_by_slack -group_path_count 40000 -endpoint_path_count 1 -slack_max 0] {
            set sc [get_cells -of_objects [get_property $path startpoint]]; set ep [get_property $path endpoint]; set s [get_property $path slack]
            set h [string match "*sky130_sram*" [get_property $sc ref_name]]
            set per [expr {10 - ($h ? 2 : 1) * $s}]
            set e [q_net [get_cells -of_objects $ep]]
            if {[string match "*sram*" $e]} { append e "/[lindex [split [get_full_name $ep] /] end]" }
            set k "[expr {$h?{READ }:{}}][fam [q_net $sc]] -> [fam $e]"; dict incr cnt $k
            if {![dict exists $seen $k] || [dict get $seen $k] < $per} { dict set seen $k $per }
        }
        set l {}; dict for {k v} $seen { lappend l [list $v [dict get $cnt $k] $k] }
        set o [open /root/asic/pl/tr/${tag}_${c}_groups.txt w]
        foreach x [lsort -real -decreasing -index 0 $l] { puts $o [format "%6.2f %6d %s" {*}$x] }
        close $o
    }
}
estimate_parasitics -placement
proc regs {re} { set l {}; foreach c [all_registers -cells] { if {[regexp $re [q_net $c]]} { lappend l $c } }; return $l }
set r [regs {u_immu\.vaddr}]; puts "n [llength $r]"; foreach c {tt ss} { set p [lindex [find_timing_paths -path_delay max -corner $c -from $r] 0]; puts "VADDR $c [expr 10-[get_property $p slack]]" }; foreach {n re} {asid {r_asid_ok|_0078_} cp0 {u_coprocessor_0\.r_cp0} ma {u_cpu\.ex_mem_address} fp {ex_cp1_adr}} { set r [regs $re]; if {[llength $r]} { set p [lindex [find_timing_paths -path_delay max -corner tt -from $r] 0]; puts "$n [llength $r] [expr 10-[get_property $p slack]]" } }
