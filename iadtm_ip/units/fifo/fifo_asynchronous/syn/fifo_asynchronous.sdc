# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# fifo_asynchronous: Quartus constraints for `make altera_impl` (default D = 32, N = 1024)
#----------------------------------------------------------------------------------------
# Write and read clocks, unrelated
create_clock -name wclk -period 6.667 [get_ports {i_wclk}]
create_clock -name rclk -period 8.000 [get_ports {i_rclk}]
derive_clock_uncertainty

# Clock-domain crossings: only the registered Gray pointers (r_gwptr, r_grptr) cross,
# each into a two-flop synchronizer. Bound each crossing to one period of the faster
# clock and drop the hold relationship between the unrelated clocks.
set_max_delay -from [get_clocks {wclk}] -to [get_clocks {rclk}] 6.667
set_max_delay -from [get_clocks {rclk}] -to [get_clocks {wclk}] 6.667
set_min_delay -from [get_clocks {wclk}] -to [get_clocks {rclk}] -10.000
set_min_delay -from [get_clocks {rclk}] -to [get_clocks {wclk}] -10.000

# The pointer bits may arrive at most one faster-clock period apart, so the destination
# never sees a mix of two pointer values that differ in more than one bit.
set_max_skew -from [get_keepers {r_gwptr[*]}] -to [get_keepers {u_sync_gwptr_to_rclk|din_r1[*]}] 6.667
set_max_skew -from [get_keepers {r_grptr[*]}] -to [get_keepers {u_sync_grptr_to_wclk|din_r1[*]}] 6.667
