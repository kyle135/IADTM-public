# Author: Kyle D. Gilsdorf
# Read the PS1's performance counters (ps1_perf, FEAT-087 step 1) over the ZedBoard's
# USB-JTAG, through the PS GPIO's EMIO pins, while the PS1 runs. Run after make program
# or make bios_program (which set up the PS); the PS1 keeps running.
#   xsdb ps1_perf.tcl [<hw_server url>] [<seconds>] [<windows>]
# Takes <windows> windows (default 1) of <seconds> each (default 1; up to 126, where the
# clock counter would wrap), one after another, and prints each with its start time
# from the script's start:
#   EMIO 8 high clears and starts the counters, low stops them; EMIO 7-0 pick one, whose
#   value is read back with the pick it answers (DATA_3_RO 63-56) once that matches.
# For each access class (CPU fetches, CPU data reads and writes, DMA reads and writes,
# BIOS reads) it prints the count, the clocks they took, the mean clocks an access, and
# the share of the window's clocks; then the DMA by channel, the CPU's waits for the
# DMA, the sound RAM's transactions and the main port's waits behind them, the MDEC's
# busy share and the AXI transactions, and (step 3 on) the read cache's hit rate; with VRAM
# in DDR (FEAT-091), its hits and fills, the GPU's waiting share, late scan-out lines and
# HP1's transactions.
# 33.854 MHz PS1 clock.
set args $argv
set url "localhost:3121"
if {[string match "*:*" [lindex $args 0]]} { set url [lindex $args 0]; set args [lrange $args 1 end] }
set secs [expr {[llength $args] > 0 ? [lindex $args 0] : 1}]
set wins [expr {[llength $args] > 1 ? [lindex $args 1] : 1}]
if {[catch {connect -url tcp:$url}]} { connect }
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}

set GPIO 0xE000A000
set MHZ  33.854
proc rd {off} { global GPIO; return [expr {"0x[lindex [mrd -force [format 0x%X [expr {$GPIO + $off}]]] 1]"}] }
proc wr {off v} { global GPIO; mwr -force [format 0x%X [expr {$GPIO + $off}]] [format 0x%X $v] }
# EMIO 8:0 are outputs (bank 2: DIRM 0x284, OEN 0x288, DATA 0x48)
wr 0x284 0x1FF
wr 0x288 0x1FF
wr 0x48 0

# counter <i>: its value once the counters answer pick i (the run bit low)
proc counter {i} {
    wr 0x48 $i
    set t0 [clock milliseconds]
    while {1} {
        set hi [rd 0x6C]
        if {(($hi >> 24) & 0xFF) == $i} break
        if {[clock milliseconds] - $t0 > 2000} {
            puts [format "pick %d: no answer (DATA_3_RO %08X): is this the PS1 bitstream with counters?" $i $hi]
            exit 1
        }
    }
    return [rd 0x68]
}

proc pct {n d} { return [expr {$d > 0 ? 100.0 * $n / $d : 0.0}] }

set t_start [clock milliseconds]
for {set w 1} {$w <= $wins} {incr w} {
    set t_w [expr {([clock milliseconds] - $t_start) / 1000.0}]
    wr 0x48 0x100
    after [expr {int($secs * 1000)}]
    wr 0x48 0
    after 1
    set n [expr {([rd 0x6C] >> 8) & 0xFF}]
    for {set i 0} {$i < $n} {incr i} { set c($i) [counter $i] }
    set clk $c(0)
    puts [format "window %d at %.1f s: %d clocks (%.3f s)" $w $t_w $clk [expr {$clk / ($MHZ * 1e6)}]]
    puts [format "  %-12s %10s %11s %7s %7s" class accesses clocks mean share]
    foreach {k name} {1 "CPU fetch" 3 "CPU read" 5 "CPU write" 7 "DMA read" 9 "DMA write" 11 "BIOS read"} {
        set a $c($k); set b $c([expr {$k + 1}])
        puts [format "  %-12s %10d %11d %7.2f %6.1f%%" $name $a $b \
            [expr {$a > 0 ? double($b) / $a : 0.0}] [pct $b $clk]]
    }
    puts [format "  DMA owned the bus %.1f%%: ch0 MDEC in %.1f%%, ch1 MDEC out %.1f%%, ch2 GPU %.1f%%, ch3 CD %.1f%%, ch4 SPU %.1f%%, ch5 PIO %.1f%%, ch6 OT %.1f%%" \
        [pct $c(15) $clk] [pct $c(16) $clk] [pct $c(17) $clk] [pct $c(18) $clk] \
        [pct $c(19) $clk] [pct $c(20) $clk] [pct $c(21) $clk] [pct $c(22) $clk]]
    puts [format "  CPU on the bus %.1f%%, waiting for the DMA %.1f%%" [pct $c(24) $clk] [pct $c(23) $clk]]
    puts [format "  sound RAM in flight %.1f%%; the main port waited behind it %.1f%%" [pct $c(14) $clk] [pct $c(13) $clk]]
    puts [format "  MDEC busy %.1f%%" [pct $c(25) $clk]]
    puts [format "  AXI: %d reads, %d writes" $c(26) $c(27)]
    if {$n > 29} {
        set rds [expr {$c(1) + $c(3) + $c(7)}]
        puts [format "  read cache: %d hits, %d fills: %.1f%% of %d reads hit" \
            $c(28) $c(29) [pct $c(28) [expr {$c(28) + $c(29)}]] $rds]
    }
    if {$n > 35} {
        puts [format "  VRAM (HP1): %d GPU reads, %d line fills (%.1f%% hit), the GPU waited %.1f%%, %d scan-out lines late; AXI %d reads, %d writes" \
            $c(30) $c(31) [pct $c(30) [expr {$c(30) + $c(31)}]] [pct $c(32) $clk] $c(33) $c(34) $c(35)]
    }
}
