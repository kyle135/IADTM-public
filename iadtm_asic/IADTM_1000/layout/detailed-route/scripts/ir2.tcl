# ir.tcl: static voltage drop of a placed layout (IN, SDC), typical, default switching activity (0.1)
set P /root/asic/pdk/share/pdk/sky130A; set H $P/libs.ref/sky130_fd_sc_hd
read_liberty $H/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
foreach l [glob /root/asic/pl/lib/*.lib] { read_liberty $l }
read_db $::env(IN)
source /root/asic/pl/power.tcl

read_sdc $::env(SDC)
set_wire_rc -signal -layers {met1 met2 met3 met4}; set_wire_rc -clock -layers {met3 met4 met5}
estimate_parasitics -placement
report_power
foreach {n v} {VPWR 1.8 VGND 0} { set_pdnsim_net_voltage -net $n -voltage $v; puts "IR $n"; analyze_power_grid -net $n -vsrc /root/asic/pl/r33/vsrc_$n.csv -voltage_file $::env(OUT)/v2_ir_$n.csv }
puts IRDONE
