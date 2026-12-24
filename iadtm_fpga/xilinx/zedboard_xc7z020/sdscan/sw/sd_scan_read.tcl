# Author: Kyle D. Gilsdorf
# Read zedboard_sd_scan_top's results over the USB-JTAG, through the PS GPIO's EMIO pins
# (see hdl/zedboard_sd_scan_top.sv), after make program.
#   xsdb sd_scan_read.tcl [<hw_server url> [<half>]]
# With <half> (2 to 16) it first starts a new scan with that fast half period (100 MHz /
# (2 x half)) and waits for it. Prints the card's setup result, then one line a pass: the
# sampling point (ns after SCLK's register falls; SCLK rises at half x 10 ns) and the
# blocks read with a good CRC out of the blocks read, then the counts of failures.
set url  [expr {[llength $argv] > 0 ? [lindex $argv 0] : "localhost:3121"}]
set half [expr {[llength $argv] > 1 ? [lindex $argv 1] : 0}]
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
proc rd {a} { return [expr {"0x[lindex [mrd -force [format 0x%X $a]] 1]"}] }
proc wr {a v} { mwr -force [format 0x%X $a] [format 0x%X $v] }
# EMIO 16, 12:8 and 4:0 are outputs (bank 2: DIRM 0x284, OEN 0x288, DATA 0x48)
set OUTS 0x11F1F
wr [expr {$GPIO + 0x284}] $OUTS
wr [expr {$GPIO + 0x288}] $OUTS
proc status {} { global GPIO; return [rd [expr {$GPIO + 0x68}]] }

if {$half >= 2 && $half <= 16} {
    wr [expr {$GPIO + 0x48}] [expr {$half << 8}]
    after 1
    wr [expr {$GPIO + 0x48}] [expr {(1 << 16) | ($half << 8)}]
    after 1
    wr [expr {$GPIO + 0x48}] [expr {$half << 8}]
    puts "IADTM: scanning with half $half ([format %.2f [expr {100.0 / (2 * $half)}]] MHz)"
    after 200
}
set t0 [clock seconds]
while {[expr {[status] & 1}]} {
    if {[clock seconds] - $t0 > 600} { puts "IADTM: still busy after 10 minutes"; break }
    after 500
}
set s [status]
set h [expr {($s >> 8) & 0x1F}]
set n [expr {($s >> 24) & 0xFF}]
set steps {"none" "CMD0 (no card)" "CMD8" "ACMD41" "CMD58/CMD16"}
puts [format "Card: done %d, error %d (%s), v2 %d, high capacity %d; half %d (%.2f MHz, SCLK rises at %d ns); %d blocks a pass" \
    [expr {($s >> 1) & 1}] [expr {($s >> 2) & 1}] [lindex [concat $steps {"?"}] [expr {($s >> 3) & 7}]] \
    [expr {($s >> 6) & 1}] [expr {($s >> 7) & 1}] $h [expr {100.0 / (2 * $h)}] [expr {10 * $h}] $n]
if {!(($s >> 1) & 1)} { exit }
for {set p 0} {$p < 2 * $h} {incr p} {
    wr [expr {$GPIO + 0x48}] [expr {($h << 8) | $p}]
    after 1
    set c [rd [expr {$GPIO + 0x6C}]]
    set good [expr {$c & 0xFF}]
    puts [format "pass %2d  %3d ns %s  good %3d/%d  CRC bad %3d  R1 bad %3d  token bad %3d  %s" \
        $p [expr {10 * $p}] [expr {$p < $h ? "(low) " : "(high)"}] $good $n \
        [expr {($c >> 8) & 0xFF}] [expr {($c >> 16) & 0xFF}] [expr {($c >> 24) & 0xFF}] \
        [string repeat "#" [expr {(40 * $good) / ($n > 0 ? $n : 1)}]]]
}
