# quick.tcl: typical setup and hold of a detail-routed chip (IN) with its extracted wires (SPEF)
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 2
read_liberty $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty $l }
read_db $::env(IN)
read_sdc $::env(SDC)
read_spef $::env(SPEF)
foreach d {max min} { set p [lindex [find_timing_paths -path_delay $d] 0]; puts "STEP $d slack [get_property $p slack] tns [total_negative_slack -$d]" }
report_checks -path_delay max -digits 2 -fields {fanout cap slew} -group_path_count 1
report_checks -path_delay max -digits 2 -format end -group_path_count 30 -unique_paths_to_endpoint
puts QUICKDONE
