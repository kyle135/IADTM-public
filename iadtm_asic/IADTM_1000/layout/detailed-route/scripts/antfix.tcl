# antfix.tcl: antenna diodes on the detail-routed layout IN; writes OUT/ant.odb
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
set_thread_count 2
read_liberty $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty $l }
read_db $::env(IN)
set b [ord::get_db_block]; proc nw {} { set n 0; foreach q [$::b getNets] { if {[$q getSigType] ne "POWER" && [$q getSigType] ne "GROUND" && [$q getWire] eq "NULL" && [llength [$q getITerms]]>1} {incr n} }; return $n }
puts "without wires [nw] insts [llength [$b getInsts]]"
set_routing_layers -signal met1-met5 -clock met3-met5
puts "BEFORE [check_antennas]"
repair_antennas sky130_fd_sc_hd__diode_2 -iterations 1
puts "without wires after [nw] insts [llength [$b getInsts]]"
check_placement -verbose
write_db $::env(OUT)/ant.odb
puts ANTFIXDONE
