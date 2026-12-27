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
