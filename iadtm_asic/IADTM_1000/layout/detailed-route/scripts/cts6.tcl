# cts.tcl: clock tree in the placed, repaired layout (IN), typical corner; OUT: directory
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 3
read_liberty $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty $l }
read_db $::env(IN)
read_sdc $::env(SDC)
source /root/asic/pl/rc.tcl
set_wire_rc -signal -layers {met1 met2 met3 met4}
set_wire_rc -clock -layers {met3 met4 met5}
proc mark {t} { puts "MARK $t"; flush stdout }
proc say {t} { set o ""; foreach d {max min} { set p [lindex [find_timing_paths -path_delay $d] 0]; append o [format " %s slack %.3f" [expr {$d eq "max" ? "setup" : "hold"}] [get_property $p slack]]; append o [format " tns %.1f" [total_negative_slack -$d]] }; puts "STEP $t$o | [clock format [clock seconds] -format %T]"; flush stdout }
set b [ord::get_db_block]
set cn [$b findNet i_clk]
puts "clock net type [$cn getSigType] pins [llength [$cn getITerms]] donttouch [$cn isDoNotTouch]"
foreach it [$cn getITerms] { incr k([[[$it getInst] getMaster] getName]) }
foreach m [array names k] { puts "  $m $k($m)" }
mark a; unset_dont_touch [get_nets i_clk]; mark b
estimate_parasitics -placement; mark c; say ideal
clock_tree_synthesis -root_buf sky130_fd_sc_hd__clkbuf_16 -buf_list {sky130_fd_sc_hd__clkbuf_4 sky130_fd_sc_hd__clkbuf_8 sky130_fd_sc_hd__clkbuf_16} {*}$::env(CTSARGS)
set_propagated_clock [all_clocks]
estimate_parasitics -placement; say built
detailed_placement; check_placement
estimate_parasitics -placement; say placed
report_cts
report_clock_skew -setup; report_clock_skew -hold; report_clock_latency
write_db $::env(OUT)/cts.odb
write_sdc -no_timestamp $::env(OUT)/cts.sdc
report_design_area
set n 0; foreach x [find_timing_paths -path_delay max -group_path_count 5] { puts "P [get_property $x slack] [get_full_name [get_property $x startpoint]] [get_full_name [get_property $x endpoint]]" }
puts CTSDONE
