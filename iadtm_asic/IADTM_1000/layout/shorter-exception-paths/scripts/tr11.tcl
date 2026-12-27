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
proc regs {re} { set l {}; foreach c [all_registers -cells] { if {[regexp $re [q_net $c]]} { lappend l $c } }; return $l }
proc short {q} { regsub {^.*CPU_CORES\\?\[\d\\?\]\.} $q {} q; if {[regexp {r_cp0\\?\[(\d+)} $q - b]} {return cp0:$b}; regsub -all {\\?\[\d+\\?\]} $q {} q; return $q }
proc trace {name from to} { if {![llength $from]||![llength $to]} {puts "==== $name EMPTY"; return}
  puts "==== $name from [llength $from] to [llength $to]"
  set p [lindex [find_timing_paths -path_delay max -corner tt -from $from -to $to] 0]
  puts "START [q_net [get_cells -of_objects [get_property $p startpoint]]] END [q_net [get_cells -of_objects [get_property $p endpoint]]] slack [get_property $p slack]"
  report_checks -path_delay max -corner tt -from $from -to $to -digits 2 > /root/asic/pl/tr/$name
  set prev {}
  foreach ln [split [read [open /root/asic/pl/tr/$name]] "\n"] { if {![regexp {^\s+\S+\s+(\S+) . (\S+/[XY]) \((\S+)\)} $ln - t n m]} continue
    array unset FF; array set FF {}; foreach c [get_fanin -to [get_pins $n] -flat -only_cells -startpoints_only] { incr FF([short [q_net $c]]) }
    set new {}; foreach k [lsort [array names FF]] { if {[lsearch $prev $k]<0} { lappend new $k } }; set prev [array names FF]
    puts "$t $n n=[llength $prev] +[string range $new 0 260]"; flush stdout }
}

set vic [concat [regs {g_immu|g_mmu\.u_immu\.vaddr}]]
trace cp0_fetch [regs {u_coprocessor_0\.r_cp0}] [regs {u_immu\.vaddr\[}]
trace watch_dmem [regs {cp0_watchlo}] [regs {u_data_memory\.load_data_r}]
puts TRDONE
