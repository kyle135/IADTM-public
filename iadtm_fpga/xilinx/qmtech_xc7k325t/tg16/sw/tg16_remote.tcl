# Author: Kyle D. Gilsdorf
# Drive and watch the TurboDuo (../hdl/tg16_qk7_top.sv) over the JTAG cable, with no hands on
# the board: the memory port's GPIO (../../tcl/jtag_mem.tcl) presses the pad, holds the reset
# and reads the disc status. Run by make remote:
#   vivado -mode batch -source tg16_remote.tcl -tclargs [<hw_server url>] status
#   vivado -mode batch -source tg16_remote.tcl -tclargs [<hw_server url>] load <trials> [<seconds>] [slow]
# load: that many times, reset, wait for the System Card, press Run, and follow the sectors
# asked for <seconds> (default 25); slow holds the SD clock at 2.68 MHz.
set args $argv
set url "localhost:3121"
if {[string match "*:*" [lindex $args 0]]} { set url [lindex $args 0]; set args [lrange $args 1 end] }
set IADTM_LIB 1
source [file join [file dirname [file normalize [info script]]] .. .. tcl jtag_mem.tcl]
jm::open_cable $url

proc wr {v} { jm::gpio_out $v }
# Pad bits: Run Select II I Left Down Right Up
array set KEY {up 1 right 2 down 4 left 8 i 0x10 ii 0x20 select 0x40 run 0x80 reset 0x100}
wr 0

proc status {} {
    set v [jm::gpio_in]; set a [expr {$v & 0xFFFFFFFF}]; set b [expr {($v >> 32) & 0xFFFFFFFF}]
    return [dict create lba [expr {$a & 0xFFFFF}] cd [expr {($a >> 20) & 3}] \
        code [expr {($a >> 22) & 7}] ddr_err [expr {($a >> 25) & 1}] sd_err [expr {($a >> 26) & 1}] \
        busy [expr {($a >> 27) & 1}] hdr_asked [expr {($a >> 28) & 1}] hdr_done [expr {($a >> 29) & 1}] \
        hdr_ok [expr {($a >> 30) & 1}] disc [expr {($a >> 31) & 1}] usb_btn [expr {$b & 0xFFF}] \
        locked [expr {($b >> 12) & 1}] usb [expr {($b >> 14) & 3}] sectors [expr {($b >> 16) & 0xFFFF}]]
}

switch [lindex $args 0] {
    status { dict for {k v} [status] { puts [format "%-10s %d" $k $v] } }
    load {
        set trials  [lindex $args 1]
        set seconds [expr {[llength $args] > 2 ? [lindex $args 2] : 25}]
        set slow    [expr {"slow" in $args ? 0x200 : 0}]
        for {set n 1} {$n <= $trials} {incr n} {
            wr [expr {$slow | $KEY(reset)}]; after 200
            wr $slow; after 8000
            wr [expr {$slow | $KEY(run)}]; after 300
            wr $slow
            set t0 [clock milliseconds]; set last -1; set when 0; set path {}
            while {[clock milliseconds] - $t0 < $seconds * 1000} {
                set s [status]; set k "[dict get $s sectors]@[dict get $s lba]"
                if {$k ne $last} {
                    set last $k; set when [expr {[clock milliseconds] - $t0}]; lappend path $k
                }
                after 100
            }
            puts [format "trial %2d: sectors %5d, last LBA %6d, last change %5.1f s, sd_err %d code %d ddr_err %d hdr_ok %d cd %d" \
                $n [dict get $s sectors] [dict get $s lba] [expr {$when / 1000.0}] [dict get $s sd_err] \
                [dict get $s code] [dict get $s ddr_err] [dict get $s hdr_ok] [dict get $s cd]]
            flush stdout
        }
    }
    default { puts "usage: tg16_remote.tcl \[url\] status | load <trials> \[seconds\] \[slow\]" }
}
jm::close_cable
