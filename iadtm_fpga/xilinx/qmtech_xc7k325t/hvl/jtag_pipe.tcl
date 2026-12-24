# Author: Kyle D. Gilsdorf
# A simulation in place of the board: starts one of the benches with jtag_pipe.svh in it as a
# child process and stands in for Vivado's JTAG commands, so that the scripts in tcl/ run
# against the RTL as they are. Sourced by the *_test.tcl here, with $sim set.
set here [file dirname [file normalize [info script]]]
set pipe [open "|$sim 2>@1" r+]
fconfigure $pipe -buffering line

proc ask {args} {
    global pipe
    puts $pipe [join $args]
    while {[gets $pipe line] >= 0} {
        if {[string match "= *" $line]} { return [string range $line 2 end] }
        puts $line
    }
    error "the simulation has gone"
}
proc scan_ir_hw_jtag {bits -tdi hex} { ask I $hex }
proc scan_dr_hw_jtag {bits -tdi hex} { return [ask D $bits $hex] }
proc run_state_hw_jtag {args} {}
rename after real_after
proc after {ms} { ask W 2000 }

set bad 0
proc check {what ok} {
    global bad
    puts "check: $what: [expr {$ok ? "ok" : "FAIL"}]"
    if {!$ok} { incr bad }
}

# The bench's own verdict, then this test's
proc finish {name} {
    global pipe bad
    set ok 0
    puts $pipe Q
    while {[gets $pipe line] >= 0} {
        puts $line
        if {[string match "PASS*" $line]} { set ok 1 }
        if {[string match "*FAIL*" $line]} { incr bad }
    }
    if {$bad == 0 && $ok} { puts "PASS: $name"; exit 0 }
    puts "FAIL: $name: $bad checks"
    exit 1
}
