# Author: Kyle D. Gilsdorf
# Read the running 32X on the ZedBoard (hdl/s32x_zedboard_top.sv) over the USB-JTAG, through
# the PS GPIO's EMIO pins: EMIO 0 from the PS picks what EMIO 63:0 show. Run it after make
# program; the console is not stopped.
#   xsdb s32x_read.tcl [<hw_server url>]
# Prints each SH-2's program counter eight times (00xx_xxxx the boot ROM, 06xx_xxxx the SDRAM,
# 02xx_xxxx the cartridge, C0xx_xxxx the cache; bit 29 set: uncached), the VGA frame rate and
# the status bits.
set url [expr {[llength $argv] > 0 ? [lindex $argv 0] : "localhost:3121"}]
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
proc rd {a} { return [expr {"0x[lindex [mrd -force [format 0x%X $a]] 1]"}] }
proc wr {a v} { mwr -force [format 0x%X $a] [format 0x%X $v] }
# EMIO 0 is an output (bank 2: DIRM 0x284, OEN 0x288, DATA 0x48)
wr [expr {$GPIO + 0x284}] 0x1
wr [expr {$GPIO + 0x288}] 0x1
proc result {sel} {
    global GPIO
    wr [expr {$GPIO + 0x48}] $sel
    after 1
    return [list [rd [expr {$GPIO + 0x6C}]] [rd [expr {$GPIO + 0x68}]]]
}

for {set i 0} {$i < 8} {incr i} {
    lassign [result 0] s m
    puts [format "PC: master %08X slave %08X" $m $s]
    after 37
}
lassign [result 1] - a
set t0 [clock milliseconds]
after 5000
lassign [result 1] - b
set t1 [clock milliseconds]
puts [format "VGA: %.1f frames a second (59.9 expected)" \
    [expr {1000.0 * ((($b >> 16) - ($a >> 16)) & 0xFFFF) / ($t1 - $t0)}]]
foreach {bit name good} {
    0 "the console runs" 1          1 "the codec is set up" 1
    2 "no cartridge descriptor" 0   3 "SDRAM port error" 0
    4 "cartridge port error" 0      5 "SD card error" 0
    6 "SD card to DDR error" 0      7 "68000 halted" 0
    8 "32X on (ADEN)" 1             9 "cartridge from the SD card" -} {
    set v [expr {($b >> $bit) & 1}]
    puts [format "%-28s %d%s" $name $v [expr {$good ne "-" && $v != $good ? "   <-- not as expected" : ""}]]
}
disconnect
