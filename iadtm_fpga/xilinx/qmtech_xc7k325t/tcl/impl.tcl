# Author: Kyle D. Gilsdorf
# Place, route and bitstream. Run from build/<image>/ by "make bit". As the ZedBoard's.
#   vivado -mode batch -source impl.tcl -tclargs <post_synth.dcp> <out.bit>
# Stops before write_bitstream if setup or hold slack is negative, so a .bit in
# build/ always met timing.
set in_dcp  [lindex $argv 0]
set out_bit [lindex $argv 1]

open_checkpoint $in_dcp
opt_design
place_design
phys_opt_design
report_utilization -file post_place_util.rpt
route_design
write_checkpoint -force post_route.dcp
report_timing_summary -max_paths 10 -file post_route_timing.rpt
report_utilization -file post_route_util.rpt
report_drc -file post_route_drc.rpt

set wns [get_property SLACK [get_timing_paths -delay_type max -max_paths 1 -nworst 1]]
set whs [get_property SLACK [get_timing_paths -delay_type min -max_paths 1 -nworst 1]]
puts "IADTM: worst setup slack $wns ns, worst hold slack $whs ns"
if {$wns eq "" || $whs eq ""} {
    error "IADTM: no timed paths; check the create_clock in the XDC"
}
if {$wns < 0 || $whs < 0} {
    error "IADTM: timing not met (see post_route_timing.rpt); no bitstream written"
}

write_bitstream -force $out_bit
