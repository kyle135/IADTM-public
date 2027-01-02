# Author: Kyle D. Gilsdorf
# Greek alone (out of context) in the ZedBoard's part at 100 MHz: does it fit, and how fast is it?
#   make fit
# There are no pins, so paths to and from the ports are not timed. It makes no bitstream.
set files [split [string trim $env(GREEK_FILES)]]
set hex   $env(GREEK_HEX)
create_project -in_memory -part xc7z020clg484-1
foreach f $files { if {$f ne ""} { read_verilog -sv $f } }
synth_design -top greek -mode out_of_context -include_dirs [split [string trim $env(GREEK_INCLUDE)]] -generic HEX_FILE=$hex
create_clock -name clk -period 10.000 [get_ports i_clk]

# The SH-2's registers move only with r_ce, every second clock. The registers around it (greek_bus's
# below and greek's r_irl and r_sh2_rst_n) change only then too, but for the reset, which begins on any
# clock and lasts for many. So paths inside the SH-2, from it to to_bus and from from_bus to it have two
# clocks. Every other path has one.
set sh2      [get_cells -hier -filter { IS_SEQUENTIAL && NAME =~ u_sh2/* }]
set to_bus   [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_bus/r_on_reg* || NAME =~ u_bus/r_free_reg* || NAME =~ u_bus/r_post_reg* || NAME =~ u_bus/r_line_reg* || NAME =~ u_bus/r_left_reg* || NAME =~ u_bus/o_adr_reg* || NAME =~ u_bus/o_ram_adr_reg* || NAME =~ u_bus/o_ram_wdat_reg* || NAME =~ u_bus/*r_region_reg* || NAME =~ u_bus/o_we_reg* || NAME =~ u_bus/o_be_reg* || NAME =~ u_bus/o_wdat_reg*) }]
set from_bus [get_cells -hier -filter { IS_SEQUENTIAL && (NAME =~ u_bus/r_ready_reg* || NAME =~ u_bus/r_free_reg* || NAME =~ u_bus/o_rdat_reg* || NAME =~ u_bus/o_rdat_mate_reg* || NAME =~ r_irl_reg* || NAME =~ r_sh2_rst_n_reg*) }]
set_multicycle_path 2 -setup -from $sh2 -to $sh2
set_multicycle_path 1 -hold  -from $sh2 -to $sh2
set_multicycle_path 2 -setup -from $sh2 -to $to_bus
set_multicycle_path 1 -hold  -from $sh2 -to $to_bus
set_multicycle_path 2 -setup -from $from_bus -to $sh2
set_multicycle_path 1 -hold  -from $from_bus -to $sh2

opt_design
place_design
phys_opt_design
route_design
report_route_status
report_utilization -hierarchical -hierarchical_depth 2
report_utilization
report_timing_summary -no_detailed_paths
report_timing -max_paths 5 -nworst 1 -path_type summary
report_timing -max_paths 1
puts "RESULT WNS [get_property SLACK [get_timing_paths -setup]] WHS [get_property SLACK [get_timing_paths -hold]]"
