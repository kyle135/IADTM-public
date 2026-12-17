# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Arm an ILA in a programmed FPGA over JTAG, wait for its trigger and save the capture.
#
# vivado -mode batch -source run_xilinx_ila.tcl -tclargs \
#     <probes.ltx> <part> <out.csv> <timeout_minutes> <position> <qualifier> \
#     <probe>=<compare> [<probe>=<compare> ...]
#
# <compare> is a hardware-manager compare value, e.g. eq1'b1 or eq12'h83A; the trigger
# is the AND of all of them. <qualifier> is a 1-bit probe that must be 1 for a sample
# to be stored (storage qualification), or "-" to store every sample. <position> is the
# trigger's sample index in the window. The device must already hold the design.
#----------------------------------------------------------------------------------------
if {[llength $argv] < 7} {
    error "usage: run_xilinx_ila.tcl <probes.ltx> <part> <out.csv> <timeout_min> <position> <qualifier> <probe>=<compare> ..."
}
lassign $argv ltx part csv timeout position qualifier
set triggers [lrange $argv 6 end]

open_hw_manager
connect_hw_server -url localhost:3121
open_hw_target
set device ""
foreach candidate [get_hw_devices] {
    set device_part [get_property PART $candidate]
    if {$device_part ne "" && [string match "${device_part}*" $part]} {
        set device $candidate
        break
    }
}
if {$device eq ""} {
    error "\[xilinx_ila\] no device for $part on the JTAG chain"
}
current_hw_device $device
set_property PROBES.FILE $ltx $device
set_property FULL_PROBES.FILE $ltx $device
refresh_hw_device $device

set ila [lindex [get_hw_ilas -of_objects $device] 0]
if {$ila eq ""} {
    error "\[xilinx_ila\] no ILA in the device (wrong bitstream?)"
}
set_property CONTROL.TRIGGER_CONDITION AND $ila
set_property CONTROL.TRIGGER_POSITION $position $ila
foreach probe [get_hw_probes -of_objects $ila] {
    set width [get_property WIDTH $probe]
    set_property TRIGGER_COMPARE_VALUE eq${width}'b[string repeat X $width] $probe
}
foreach t $triggers {
    lassign [split $t =] name value
    set_property TRIGGER_COMPARE_VALUE $value [get_hw_probes $name -of_objects $ila]
}
if {$qualifier ne "-"} {
    set_property CONTROL.CAPTURE_MODE BASIC $ila
    set_property CONTROL.CAPTURE_CONDITION AND $ila
    set_property CAPTURE_COMPARE_VALUE eq1'b1 [get_hw_probes $qualifier -of_objects $ila]
} else {
    # Read-only (and already ALWAYS) in an ILA built without storage qualification
    catch {set_property CONTROL.CAPTURE_MODE ALWAYS $ila}
}

run_hw_ila $ila
puts "\[xilinx_ila\] armed: $triggers"
flush stdout
wait_on_hw_ila -timeout $timeout $ila
upload_hw_ila_data $ila
write_hw_ila_data -force -csv_file $csv [current_hw_ila_data]
puts "\[xilinx_ila\] wrote $csv"

close_hw_target
disconnect_hw_server
close_hw_manager
