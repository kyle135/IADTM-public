# Author: Kyle D. Gilsdorf
# The memory port's latency on the board (hdl/hp_probe_top.sv), over JTAG, as the Saturn's
# ss_hp0_probe.tcl reads the ZedBoard's. Run by "make read IMAGE=probe".
#   vivado -mode batch -source hp_probe.tcl -tclargs [<hw_server url> [<runs>]]
# HP0's probe alone, HP1's alone, both at once: <runs> runs each (default 10) of 256 single
# writes, 256 single reads and 256 reads of two beats, and each latency's least, most and mean
# in the port's clocks and in ns:
#   rd1  a single 8-byte read: AR handshake to the R beat
#   rd2  a 16-byte burst read: AR handshake to the first beat
#   gap  that burst's first beat to its second
#   wr   a single write: the later of AW and W to B
#   arw  ARVALID to the AR handshake; aww AWVALID to the AW handshake
# They count the clocks between the two handshakes: 0 is the very next edge, as on the ZedBoard.
# The last line gives rd1's and wr's for the simulations: qk7_ui_model's UI_LAT, and the
# Saturn's SS_DDR_RLAT and SS_DDR_WLAT. To source it for its procedures, set IADTM_LIB and
# source jtag_mem.tcl first.

namespace eval hp {
    variable NS    17.5                         ;# 1000 MHz / 17.5
    variable names {rd1 rd2 gap wr arw aww}
    # What the bridge and the two crossings add to the controller's latency, in ns, as the
    # simulation has it at this clock (hvl/hp_probe_test.tcl checks it)
    variable REST  60.0
}
# The 64-bit result <sel> of port <p>'s probe
proc hp::result {p sel} {
    jm::gpio_out [expr {($p << 5) | $sel}]
    after 1
    return [jm::gpio_in]
}
# Runs the probes of <ports>, returns a dict: port -> name -> {min max sum count}
proc hp::measure {ports runs} {
    variable names
    set start 0
    foreach p $ports { incr start [expr {8 << $p}] }
    set res [dict create]
    foreach p $ports { foreach n $names { dict set res $p $n {65535 0 0 0} } ; dict set res $p bad 0 }
    for {set r 0} {$r < $runs} {incr r} {
        jm::gpio_out 0;      after 1
        jm::gpio_out $start; after 1
        foreach p $ports {
            for {set t 0} {1} {incr t} {
                set st [result $p 6]
                if {($st >> 32) & 1} break
                if {$t > 1000} { error "IADTM: HP$p's probe does not finish" }
            }
            set per [expr {($st >> 48) & 0xFFFF}]
            if {(($st >> 33) & 1) || [result $p 7] != 0} { dict set res $p bad [expr {[dict get $res $p bad] + 1}] }
            foreach n $names {
                set v [result $p [lsearch $names $n]]
                lassign [dict get $res $p $n] mn mx sum cnt
                set a [expr {($v >> 48) & 0xFFFF}]; set b [expr {($v >> 32) & 0xFFFF}]
                dict set res $p $n [list [expr {min($mn, $a)}] [expr {max($mx, $b)}] \
                    [expr {$sum + ($v & 0xFFFFFFFF)}] [expr {$cnt + ($n eq "arw" ? 2 * $per : $per)}]]
            }
        }
    }
    jm::gpio_out 0
    return $res
}
proc hp::ui_lat {res} { variable NS; variable REST; return [expr {([mean $res 0 rd1] * $NS - $REST) / 10.0}] }
proc hp::mean {res p n} { lassign [dict get $res $p $n] mn mx sum cnt; return [expr {double($sum) / $cnt}] }
proc hp::show {title res} {
    variable NS
    variable names
    puts $title
    puts [format "  %-8s %6s %6s %8s   %8s %8s %8s" "" min max mean "min ns" "max ns" "mean ns"]
    dict for {p r} $res {
        foreach n $names {
            lassign [dict get $r $n] mn mx
            set m [mean $res $p $n]
            puts [format "  HP%d %-4s %6d %6d %8.2f   %8.1f %8.1f %8.1f" $p $n $mn $mx $m \
                [expr {$mn * $NS}] [expr {$mx * $NS}] [expr {$m * $NS}]]
        }
        if {[dict get $r bad]} { puts "  HP$p: [dict get $r bad] runs WITH ERRORS" }
    }
}
proc hp::main {runs} {
    variable NS
    jm::check
    set a [measure 0 $runs]
    set b [measure 1 $runs]
    set c [measure {0 1} $runs]
    show "HP0 alone, $runs runs" $a
    show "HP1 alone" $b
    show "both at once" $c
    set ns [expr {[mean $a 0 rd1] * $NS}]
    puts [format "a read's first beat: %.0f ns alone (the ZedBoard's HP0: 247 ns)" $ns]
    puts [format "for the simulations: UI_LAT %.0f, SS_DDR_RLAT %.0f, SS_DDR_WLAT %.0f" \
        [ui_lat $a] [mean $a 0 rd1] [mean $a 0 wr]]
    return [list $a $b $c]
}

if {![info exists IADTM_LIB]} {
    set IADTM_LIB 1
    source [file join [file dirname [info script]] jtag_mem.tcl]
    jm::open_cable [expr {[llength $argv] > 0 ? [lindex $argv 0] : "localhost:3121"}]
    hp::main [expr {[llength $argv] > 1 ? [lindex $argv 1] : 10}]
    jm::close_cable
}
