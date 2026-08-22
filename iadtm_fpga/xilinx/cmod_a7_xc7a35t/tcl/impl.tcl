set in_dcp  [lindex $argv 0]
set out_bit [lindex $argv 1]

open_checkpoint $in_dcp
opt_design
place_design
report_utilization -file build/post_place_util.rpt
route_design
report_timing_summary -file build/post_route_timing.rpt
report_utilization -file build/post_route_util.rpt
write_bitstream -force $out_bit
