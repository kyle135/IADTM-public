# Author: Kyle D. Gilsdorf
# Read the DDR3 test's results (hdl/ddr3_test_top.sv, w_status) over JTAG, twice, a second
# apart, so that a running test shows its passes counting. Run by "make read IMAGE=ddr3".
#   vivado -mode batch -source ddr3_read.tcl -tclargs [<hw_server url>]
set STATUS_BITS 288
set STEPS {"write" "check" "masked write" "check after the masked write"}

# Bits hi:lo of a value written in hex
proc field {hex hi lo} {
    return [expr {("0x$hex" >> $lo) & ((1 << ($hi - $lo + 1)) - 1)}]
}

proc show {hex} {
    global STEPS
    if {[field $hex 15 0] != 0x325D} {
        error "IADTM: no DDR3 test on USER1 (read $hex): is its bitstream loaded, and has the controller's clock started?"
    }
    if {[field $hex 23 16] != 1} {
        error "IADTM: status layout [field $hex 23 16], this script reads layout 1"
    }
    set calib   [field $hex 24 24]
    set stalled [field $hex 27 27]
    set passes  [field $hex 63 32]
    set errors  [field $hex 95 64]
    puts [format "calibrated %d, stalled %d, step now: %s" $calib $stalled [lindex $STEPS [field $hex 29 28]]]
    puts [format "whole passes %u (%.1f GB moved), bursts read wrong %u" \
        $passes [expr {$passes * 4 * 0.268435456}] $errors]
    puts [format "die temperature %.1f C" [expr {[field $hex 155 144] * 503.975 / 4096.0 - 273.15}]]
    if {$errors > 0} {
        set adr [field $hex 119 96]
        puts [format "data lines ever wrong (bit 15 to 0): %016b" [field $hex 143 128]]
        puts [format "first error: byte address 0x%07X (bank %d, row 0x%04X, column 0x%03X), pass %d (low 4 bits), step: %s" \
            [expr {$adr * 16}] [expr {$adr >> 21}] [expr {($adr >> 7) & 0x3FFF}] [expr {($adr & 0x7F) << 3}] \
            [field $hex 125 122] [lindex $STEPS [field $hex 121 120]]]
        puts "read XOR expected, beat 7 to beat 0: [format %032llX [field $hex 287 160]]"
    }
}

# One scan of USER1 (IR 0x02 of 6 bits); BYPASS first, which lets the register refresh
proc read_status {} {
    global STATUS_BITS
    scan_ir_hw_jtag 6 -tdi 3f
    run_state_hw_jtag IDLE
    after 1
    scan_ir_hw_jtag 6 -tdi 02
    return [scan_dr_hw_jtag $STATUS_BITS -tdi 0]
}

if {![info exists IADTM_TEST]} {
    set hw_url [expr {[llength $argv] > 0 ? [lindex $argv 0] : "localhost:3121"}]
    open_hw_manager
    connect_hw_server -url $hw_url
    open_hw_target -jtag_mode on
    run_state_hw_jtag RESET
    run_state_hw_jtag IDLE
    show [read_status]
    after 1000
    puts "--- one second later"
    show [read_status]
    close_hw_target
    disconnect_hw_server
    close_hw_manager
}
