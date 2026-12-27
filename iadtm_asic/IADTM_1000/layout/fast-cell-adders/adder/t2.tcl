read_liberty /root/asic/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
read_lef /root/asic/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/techlef/sky130_fd_sc_hd__nom.tlef
read_lef /root/asic/pdk/share/pdk/sky130A/libs.ref/sky130_fd_sc_hd/lef/sky130_fd_sc_hd.lef
set n $::env(N)
read_verilog $n.v
link_design add
create_clock -name c -period $::env(PER)
set_input_delay 0 -clock c [all_inputs]; set_output_delay 0 -clock c [all_outputs]
set_driving_cell -lib_cell sky130_fd_sc_hd__dfxtp_2 -pin Q [all_inputs]
set_load 0.02 [all_outputs]
proc d {} { format %.2f [expr {$::env(PER)-[get_property [lindex [find_timing_paths] 0] slack]}] }
set r "no wires [d]"
initialize_floorplan -utilization 45 -aspect_ratio 1 -core_space 2 -site unithd
foreach {l o p} {li1 0.23 0.46 met1 0.17 0.34 met2 0.23 0.46 met3 0.34 0.68 met4 0.46 0.92 met5 1.7 3.4} { make_tracks $l -x_offset $o -x_pitch $p -y_offset $o -y_pitch $p }
foreach f {*lpflow* *probe* *__dly* *clkdly*} { catch {set_dont_use $f} }
place_pins -hor_layers met3 -ver_layers met2
set_wire_rc -signal -layers {met1 met2 met3}
global_placement -density 0.7
estimate_parasitics -placement; append r ", placed [d]"
repair_design; repair_timing -setup
detailed_placement; estimate_parasitics -placement
append r ", repaired [d]"
puts "== $n $r area [sta::format_area [rsz::design_area] 0]"
