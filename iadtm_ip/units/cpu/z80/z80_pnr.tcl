#!/usr/bin/env tclsh
# Z80 Place & Route Flow - OpenROAD/ORFS sky130hd

set design z80
set pdk_root /NAS/tools/openroad/flow/platforms/sky130hd
set lib_file  ${pdk_root}/lib/sky130_fd_sc_hd__tt_025C_1v80.lib
set tlef_file ${pdk_root}/lef/sky130_fd_sc_hd.tlef
set lef_file  ${pdk_root}/lef/sky130_fd_sc_hd_merged.lef
set gds_file  ${pdk_root}/gds/sky130_fd_sc_hd.gds

# Read technology LEF first, then cell LEF
read_lef $tlef_file
read_lef $lef_file
read_liberty $lib_file

# Read the synthesised netlist
read_verilog ${design}_orfs_netlist.v
link_design $design

# Clock definition
create_clock -name core_clk -period 10 [get_ports i_clk]

# Floorplan
# 6195 cells at ~5 um2 avg => ~31000 um2; use 200x200 die, 190x190 core (~55% util)
set die_lx 0.0
set die_ly 0.0
set die_ux 200.0
set die_uy 200.0
set core_lx 5.0
set core_ly 5.0
set core_ux 195.0
set core_uy 195.0

init_floorplan -site unithd \
  -die_lx $die_lx -die_ly $die_ly \
  -die_ux $die_ux -die_uy $die_uy \
  -core_lx $core_lx -core_ly $core_ly \
  -core_ux $core_ux -core_uy $core_uy

make_tracks

# I/O pin placement
place_pins -hor_layers met3 -ver_layers met2

# Tap cells
tapcell -distance 14 \
  -tapcell_master "sky130_fd_sc_hd__tapvpwrvgnd_1" \
  -endcap_master  "sky130_fd_sc_hd__decap_3"

# Global placement
puts "Running global placement..."
global_placement -density 0.60

# Detailed placement
puts "Running detailed placement..."
detailed_placement

# Clock-tree synthesis
puts "Running CTS..."
clock_tree_synthesis \
  -root_buf  sky130_fd_sc_hd__clkbuf_16 \
  -buf_list  sky130_fd_sc_hd__clkbuf_4 \
  -wire_unit 20

detailed_placement

# Global routing
puts "Running global routing..."
set_routing_layers -signal {met1 met2 met3 met4} -clock {met3 met4}
global_route -guide_file ${design}_route.guide -congestion_iterations 30

# Detailed routing
puts "Running detailed routing..."
detailed_route -guide ${design}_route.guide \
               -output_drc ${design}_drc.rpt \
               -verbose 0

# Write outputs
write_def ${design}_pnr.def

# GDS export
puts "Writing GDS..."
write_gds -merge $gds_file ${design}_pnr.gds

puts ""
puts "P&R completed successfully!"
puts "  ${design}_pnr.def  - Placed & routed layout"
puts "  ${design}_pnr.gds  - Mask geometry"
puts "  ${design}_drc.rpt  - DRC report"

exit 0
