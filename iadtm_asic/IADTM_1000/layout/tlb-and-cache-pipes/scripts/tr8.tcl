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

estimate_parasitics -placement
proc q_net {c} { set p [get_pins -quiet [get_full_name $c]/Q]; if {![llength $p]} {return [get_full_name $c]}; return [get_full_name [get_nets -of_objects $p]] }
set p [lindex [find_timing_paths -path_delay max -corner tt] 0]
puts "START [q_net [get_cells -of_objects [get_property $p startpoint]]] slack [get_property $p slack]"
report_checks -path_delay max -corner tt > /root/asic/pl/tr/p8
foreach n [regexp -all -inline {_\d+_/[XY]} [read [open /root/asic/pl/tr/p8]]] {
  set pin [get_pins $n]
  array unset FF; array set FF {}; if {[catch {set fc [get_fanin -to $pin -flat -only_cells -startpoints_only]} e]} { puts "ERR $e"; break }; foreach c $fc { set q [q_net $c]; regsub {^.*CPU_CORES\\?\[\d\\?\]\.} $q {} q; if {[regexp {r_cp0\\?\[(\d+)} $q - b]} { set q "cp0:[expr {$b<111?{perf}:$b<335?{other}:$b<367?{entryhi}:$b<463?{other2}:$b<495?{pagemask}:$b<527?{context}:$b<559?{entrylo1}:$b<591?{entrylo0}:$b<623?{random}:{index}}]" } else {regsub -all {\\?\[\d+\\?\]} $q {} q}; incr FF($q) }
  puts "PT $n n=[array size FF] : [string range [lsort [array names FF]] 0 330]"
}

puts "ENDPOINT [q_net [get_cells -of_objects [get_property $p endpoint]]]"
