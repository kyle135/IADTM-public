# Author: Kyle D. Gilsdorf
# Read the running 32X on the ZedBoard (hdl/s32x_zedboard_top.sv) over the USB-JTAG, through
# the PS GPIO's EMIO pins: EMIO 0 from the PS picks what EMIO 63:0 show. Run it after make
# program; the console is not stopped.
#   xsdb s32x_read.tcl [<hw_server url>]
# Prints each SH-2's program counter eight times (00xx_xxxx the boot ROM, 06xx_xxxx the SDRAM,
# 02xx_xxxx the cartridge, C0xx_xxxx the cache; bit 29 set: uncached), the VGA frame rate,
# the status bits, the SD loader's error step, the save on the card and the DREQ FIFO's
# counts (twice, 0.5 s apart).
set url [expr {[llength $argv] > 0 ? [lindex $argv 0] : "localhost:3121"}]
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
proc rd {a} { return [expr {"0x[lindex [mrd -force [format 0x%X $a]] 1]"}] }
proc wr {a v} { mwr -force [format 0x%X $a] [format 0x%X $v] }
# EMIO 1:0 are outputs, the page (bank 2: DIRM 0x284, OEN 0x288, DATA 0x48)
wr [expr {$GPIO + 0x284}] 0x3
wr [expr {$GPIO + 0x288}] 0x3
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
# The SD loader (zedboard_sd_loader): which step failed, and whether the card had an image
lassign [result 1] sd -
set code [expr {$sd & 7}]
set steps {"none" "CMD0: no answer (no card)" "CMD8" "ACMD41" "CMD58/CMD16" "CMD17/CMD18" "data token"}
puts [format "SD card: error %d (%s), loader error %d, no 32X image %d, another console's image %d, busy %d" \
    $code [lindex [concat $steps {"?"}] $code] [expr {($sd >> 4) & 1}] [expr {($sd >> 5) & 1}] \
    [expr {($sd >> 6) & 1}] [expr {($sd >> 7) & 1}]]
# The save on the card (zedboard_sd_save): its blocks, the saves written, and the last one's error
set wsteps {"none" "CMD24 refused" "data not accepted" "no data response" "busy too long"}
set wcode [expr {($sd >> 26) & 7}]
puts [format "Save: %d blocks on the card, %d saves written, pending %d, writing %d, error %d (%s)" \
    [expr {($sd >> 16) & 0xFF}] [expr {($sd >> 8) & 0xFF}] [expr {($sd >> 29) & 1}] \
    [expr {($sd >> 24) & 1}] [expr {($sd >> 25) & 1}] [lindex [concat $wsteps {"?" "?" "?"}] $wcode]]
# Pages 2 and 3: the DREQ FIFO since reset (s32x_dreq's debug counters, 16 bits, wrapping)
foreach t {0 1} {
    lassign [result 2] c1 c0
    lassign [result 3] d1 d0
    puts [format "FIFO: %u pushed, %u refused, %u popped, %u empty reads; OR pushed %04X, OR read %04X, last %04X %04X" \
        [expr {($c1 >> 16) & 0xFFFF}] [expr {$c1 & 0xFFFF}] [expr {($c0 >> 16) & 0xFFFF}] [expr {$c0 & 0xFFFF}] \
        [expr {($d1 >> 16) & 0xFFFF}] [expr {$d1 & 0xFFFF}] [expr {($d0 >> 16) & 0xFFFF}] [expr {$d0 & 0xFFFF}]]
    after 500
}
disconnect
