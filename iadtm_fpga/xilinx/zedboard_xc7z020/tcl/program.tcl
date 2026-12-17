# Author: Kyle D. Gilsdorf
# Load a bitstream into the PL over the ZedBoard's on-board Digilent USB-JTAG
# (micro-USB J17, "PROG"). Run from build/ by "make program".
#   vivado -mode batch -source program.tcl -tclargs <bitstream> [<hw_server url>]
# The JTAG chain holds the Cortex-A9 DAP (arm_dap_0) and the PL (xc7z020_1); only
# the PL is programmed. The image is volatile: a power cycle or PS reset clears it.
set bit_file [lindex $argv 0]
set hw_url   [expr {[llength $argv] > 1 ? [lindex $argv 1] : "localhost:3121"}]

open_hw_manager
connect_hw_server -url $hw_url
open_hw_target

set devices [get_hw_devices xc7z020*]
if {[llength $devices] == 0} {
    error "IADTM: no xc7z020 on the JTAG chain (found: [get_hw_devices])"
}
set device [lindex $devices 0]
current_hw_device $device
refresh_hw_device -update_hw_probes false $device
set_property PROGRAM.FILE $bit_file $device
program_hw_devices $device
refresh_hw_device -update_hw_probes false $device
puts "IADTM: programmed $device with $bit_file"

close_hw_target
disconnect_hw_server
close_hw_manager
