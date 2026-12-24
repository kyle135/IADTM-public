# Author: Kyle D. Gilsdorf
# tcl/hp_probe.tcl against the latency image in simulation (hp_probe_tb.sv):
#   tclsh hp_probe_test.tcl <simulation> [<plusargs>]
# The script's means must be what the bench measured at the ports by itself: a clock less,
# because the probe counts the clocks between the two handshakes and not the edges.
set sim [join $argv]
source [file join [file dirname [file normalize [info script]]] jtag_pipe.tcl]
set IADTM_LIB 1
source [file join $here .. tcl jtag_mem.tcl]
source [file join $here .. tcl hp_probe.tcl]
ask T 33

ask W 120000
check "D2 and D3 on: calibrated, both probes done and right" [expr {("0x[ask E]" & 6) == 6}]
foreach p {0 1} {
    ask C $p
    set r [hp::measure $p 2]
    set own  [expr "0x[ask L $p] / 100.0 - $hp::NS"]
    set mean [expr {([hp::mean $r $p rd1] + [hp::mean $r $p rd2]) / 2 * $hp::NS}]
    check [format "HP%d: %.1f ns to a read's first beat, the bench says %.1f" $p $mean $own] \
        [expr {abs($mean - $own) < 0.6 && [dict get $r $p bad] == 0}]
}
set all [hp::main 2]
set lat [hp::ui_lat [lindex $all 0]]
set want 24
regexp {UI_LAT=(\d+)} $sim -> want
check [format "UI_LAT comes back as it was set, %d (%.1f)" $want $lat] [expr {abs($lat - $want) < 1.0}]
check "no error in any run" [expr {[dict get [lindex $all 2] 0 bad] + [dict get [lindex $all 2] 1 bad] == 0}]
check "a burst's beats come a clock apart" [expr {[hp::mean [lindex $all 0] 0 gap] == 0}]

# A bit that changes between the write and the reads must be found
jm::gpio_out 0
jm::gpio_out 16
ask W 25000
ask X
ask W 120000
check "a flipped bit is an error" [expr {[hp::result 1 7] != 0}]
ask S
ask W 120000
check "SW2 starts again and the error is gone" [expr {[hp::result 1 7] == 0 && ("0x[ask E]" & 6) == 6}]
finish hp_probe_test
