# Author: Kyle D. Gilsdorf
set period $::env(CLOCK_PERIOD)
set io_delay [expr $period * $::env(IO_DELAY_CONSTRAINT) / 100]

create_clock -name src_clk -period $period [get_ports src_clk]
create_clock -name dst_clk -period $period [get_ports dst_clk]
set_clock_groups -asynchronous \
    -group [get_clocks src_clk] \
    -group [get_clocks dst_clk]

set_input_delay $io_delay -clock src_clk [get_ports {src_rst_n src_req src_dat}]
set_input_delay $io_delay -clock dst_clk [get_ports dst_rst_n]
set_output_delay $io_delay -clock dst_clk [get_ports {dst_ack dst_dat}]

set_max_fanout $::env(MAX_FANOUT_CONSTRAINT) [current_design]
if { [info exists ::env(MAX_TRANSITION_CONSTRAINT)] } {
    set_max_transition $::env(MAX_TRANSITION_CONSTRAINT) [current_design]
}
if { [info exists ::env(MAX_CAPACITANCE_CONSTRAINT)] } {
    set_max_capacitance $::env(MAX_CAPACITANCE_CONSTRAINT) [current_design]
}

set data_inputs [get_ports {src_rst_n src_req src_dat dst_rst_n}]
set driving_cell [lindex [split $::env(SYNTH_DRIVING_CELL) "/"] 0]
set driving_pin [lindex [split $::env(SYNTH_DRIVING_CELL) "/"] 1]
set_driving_cell -lib_cell $driving_cell -pin $driving_pin $data_inputs

if { ![info exists ::env(SYNTH_CLK_DRIVING_CELL)] } {
    set ::env(SYNTH_CLK_DRIVING_CELL) $::env(SYNTH_DRIVING_CELL)
}
set clock_cell [lindex [split $::env(SYNTH_CLK_DRIVING_CELL) "/"] 0]
set clock_pin [lindex [split $::env(SYNTH_CLK_DRIVING_CELL) "/"] 1]
set_driving_cell -lib_cell $clock_cell -pin $clock_pin [get_ports {src_clk dst_clk}]

set_load [expr $::env(OUTPUT_CAP_LOAD) / 1000.0] [all_outputs]
set_clock_uncertainty $::env(CLOCK_UNCERTAINTY_CONSTRAINT) [all_clocks]
set_clock_transition $::env(CLOCK_TRANSITION_CONSTRAINT) [all_clocks]
set_timing_derate -early [expr 1.0 - $::env(TIME_DERATING_CONSTRAINT) / 100.0]
set_timing_derate -late [expr 1.0 + $::env(TIME_DERATING_CONSTRAINT) / 100.0]
set_propagated_clock [all_clocks]