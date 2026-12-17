# Author: Kyle D. Gilsdorf
# Read the HP0 latency probe (hdl/ss_hp0_zedboard.sv, Saturn Gate 3 step 4) over the
# ZedBoard's USB-JTAG, through the PS GPIO's EMIO pins. Run after make probe_program
# (which sets up the PS).
#   xsdb ss_hp0_probe.tcl [<hw_server url>] [<runs>]
# Starts <runs> runs (default 10), one after another, and prints each latency's min, max
# and mean over all of them, in fabric clocks (57.23 MHz, 17.47 ns) and in ns:
#   rd1  a single 8-byte read: AR handshake to the R beat
#   rd2  a 16-byte burst read: AR handshake to the first beat
#   gap  that burst's first beat to its second
#   wr   a single write: the later of AW and W to B
#   arw  ARVALID to the AR handshake; aww AWVALID to the AW handshake
# The first three, and wr, go into the simulation as SS_DDR_RLAT, SS_DDR_RGAP and
# SS_DDR_WLAT (ss Makefile, hvl/ss_axi_ddr_model.sv).
set args $argv
set url "localhost:3121"
if {[string match "*:*" [lindex $args 0]]} { set url [lindex $args 0]; set args [lrange $args 1 end] }
set runs [expr {[llength $args] > 0 ? [lindex $args 0] : 10}]
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
set NS   [expr {1000.0 / 57.233}]
proc rd {off} { global GPIO; return [expr {"0x[lindex [mrd -force [format 0x%X [expr {$GPIO + $off}]]] 1]"}] }
proc wr {off v} { global GPIO; mwr -force [format 0x%X [expr {$GPIO + $off}]] [format 0x%X $v] }
# EMIO 3:0 are outputs (bank 2: DIRM 0x284, OEN 0x288, DATA 0x48)
wr 0x284 0xF
wr 0x288 0xF
wr 0x48 0

# result <sel>: {hi lo} of the 64-bit result the probe shows for sel
proc result {sel} {
    wr 0x48 $sel
    after 1
    return [list [rd 0x6C] [rd 0x68]]
}

set names {rd1 rd2 gap wr arw aww}
foreach n $names { set mn($n) 65535; set mx($n) 0; set sum($n) 0; set cnt($n) 0 }
set errors 0
for {set r 1} {$r <= $runs} {incr r} {
    wr 0x48 0x8; after 1; wr 0x48 0
    set t0 [clock milliseconds]
    while {1} {
        lassign [result 6] hi lo
        if {$hi & 1} break
        if {[clock milliseconds] - $t0 > 5000} { puts "run $r: no answer (is the PS set up?)"; exit 1 }
        after 10
    }
    set n_per [expr {($hi >> 16) & 0xFFFF}]
    set err   [expr {($hi >> 1) & 1}]
    lassign [result 7] mism bad
    if {$err || $mism || $bad} {
        puts [format "run %d: error: %d mismatches, %d bad responses" $r $mism $bad]
        incr errors
    }
    set i 0
    foreach n $names {
        lassign [result $i] hi lo
        set a [expr {($hi >> 16) & 0xFFFF}]; set b [expr {$hi & 0xFFFF}]
        if {$a < $mn($n)} { set mn($n) $a }
        if {$b > $mx($n)} { set mx($n) $b }
        set sum($n) [expr {$sum($n) + $lo}]
        incr cnt($n) [expr {$n eq "arw" ? 2 * $n_per : $n_per}]
        incr i
    }
}
wr 0x48 0
puts [format "%d runs of %d transactions each, %d with errors" $runs $n_per $errors]
puts [format "%-4s %6s %6s %8s   %8s %8s %8s" "" min max mean "min ns" "max ns" "mean ns"]
foreach n $names {
    set mean [expr {double($sum($n)) / $cnt($n)}]
    puts [format "%-4s %6d %6d %8.2f   %8.1f %8.1f %8.1f" $n $mn($n) $mx($n) $mean \
        [expr {$mn($n) * $NS}] [expr {$mx($n) * $NS}] [expr {$mean * $NS}]]
}
disconnect
