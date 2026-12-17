# Author: Kyle D. Gilsdorf
# Drive and watch the TurboDuo (tg16_duo_zedboard_top) over the ZedBoard's USB-JTAG, with no
# hands on the board: the PS GPIO's EMIO pins press the pad, hold the reset and read the disc
# status. Run after make program DUO=1 (which sets up the PS).
#   xsdb sw/tg16_remote.tcl [<hw_server url>] status
#   xsdb sw/tg16_remote.tcl [<hw_server url>] load <trials> [<seconds>] [slow]
# load: that many times, reset, wait for the System Card, press Run, and follow the sectors
# asked for <seconds> (default 25); slow holds the SD clock at 2.68 MHz.
set args $argv
set url "localhost:3121"
if {[string match "*:*" [lindex $args 0]]} { set url [lindex $args 0]; set args [lrange $args 1 end] }
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
proc rd {off} { global GPIO; return [expr {"0x[lindex [mrd -force [format 0x%X [expr {$GPIO + $off}]]] 1]"}] }
proc wr {off v} { global GPIO; mwr -force [format 0x%X [expr {$GPIO + $off}]] [format 0x%X $v] }
# Pad bits: Run Select II I Left Down Right Up
array set KEY {up 1 right 2 down 4 left 8 i 0x10 ii 0x20 select 0x40 run 0x80 reset 0x100}
wr 0x48 0
wr 0x284 0x3FF
wr 0x288 0x3FF

proc status {} {
    set a [rd 0x68]; set b [rd 0x6C]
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
            wr 0x48 [expr {$slow | $KEY(reset)}]; after 200
            wr 0x48 $slow; after 8000
            wr 0x48 [expr {$slow | $KEY(run)}]; after 300
            wr 0x48 $slow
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
disconnect
