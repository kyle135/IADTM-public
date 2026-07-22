# Z80 placement flow for OpenROAD compatibility mode.
# Keep this script placement-focused so it reliably emits a placed DEF.

set design z80
set pdk_root /NAS/tools/openroad/flow/platforms/sky130hd
set lib_file  ${pdk_root}/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
set tlef_file ${pdk_root}/lef/sky130_fd_sc_hd.tlef
set lef_file  ${pdk_root}/lef/sky130_fd_sc_hd_merged.lef

read_lef $tlef_file
read_lef $lef_file
read_liberty $lib_file

read_verilog ${design}_orfs_netlist.v
link_design $design

set clk_port [get_ports -quiet i_clk]
if {[llength $clk_port] > 0} {
  create_clock -name core_clk -period 10 $clk_port
}

initialize_floorplan -site unithd -die_area "0 0 300 300" -core_area "10 10 290 290"
make_tracks
place_pins -hor_layers met3 -ver_layers met2

global_placement -density 0.55
detailed_placement

write_def ${design}_placed.def
write_def ${design}_pnr.def
exit
