# Author: Kyle D. Gilsdorf
set run_dir "runs/z80_native"
set synthesis_dir "$run_dir/06-yosys-synthesis"

read_liberty $::env(Z80_STA_LIB)
read_verilog "$synthesis_dir/z80.nl.v"
link_design z80

set clock_period $::env(Z80_STA_CLOCK_PERIOD)
create_clock -name core_clk -period $clock_period [get_ports i_clk]

puts "Timing analysis: mapped synthesis netlist, ideal clock, $clock_period ns period."
puts "Liberty: $::env(Z80_STA_LIB)"
puts "Netlist: $synthesis_dir/z80.nl.v"
puts "No placement or routing parasitics are included."
report_clock_min_period [get_clocks core_clk]
report_worst_slack -max -digits 4
report_worst_slack -min -digits 4
report_tns -digits 4
report_checks -path_delay max -group_path_count 3 -sort_by_slack \
    -format full_clock_expanded -fields {slew capacitance input_pin fanout} -digits 4
