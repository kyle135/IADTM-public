# Author: Kyle D. Gilsdorf
read_liberty $::env(GATE10_LIBERTY)
read_verilog huc6280_sta_netlist.v
link_design huc6280
read_sdc inc/huc_6280_sta.sdc

report_worst_slack -digits 4
report_tns
report_checks -path_delay max -group_count 3 -sort_by_slack \
    -format full_clock_expanded -fields {slew capacitance input_pin} -digits 4
report_checks -path_delay min -group_count 3 -sort_by_slack \
    -format full_clock_expanded -fields {slew capacitance input_pin} -digits 4