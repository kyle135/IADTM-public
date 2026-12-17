# Author: Kyle D. Gilsdorf
# Gate 11: OpenSTA on the OSU018-mapped netlist (see the Makefile's gate11_sta).
read_liberty $::env(GATE11_LIBERTY)
read_verilog $::env(GATE11_NETLIST)
link_design mot_68000
read_sdc syn/mot_68000_sta.sdc

report_worst_slack -digits 3
report_tns -digits 3
report_checks -path_delay max -group_count 3 -sort_by_slack \
    -format full_clock_expanded -fields {slew capacitance input_pin fanout} -digits 3
report_checks -path_delay min -group_count 3 -sort_by_slack \
    -format full_clock_expanded -fields {slew capacitance input_pin} -digits 3
