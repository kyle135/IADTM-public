# Author: Kyle D. Gilsdorf
# Files into and out of the DDR3 of a running image over the JTAG cable, and the 64 GPIO bits
# each way: the other end of hdl/qk7_jtag_mem.sv (in every image with the memory port,
# hdl/qk7_ddr3_hp.sv), in place of the ZedBoard's xsdb (dow, mrd, mwr). Run by "make load",
# "make dump" and "make gpio", or source it for the procedures (set IADTM_LIB first):
#   vivado -mode batch -source jtag_mem.tcl -tclargs <hw_server url> load  <file>@<address> ...
#   vivado -mode batch -source jtag_mem.tcl -tclargs <hw_server url> dump  <address> <bytes> <file>
#   vivado -mode batch -source jtag_mem.tcl -tclargs <hw_server url> gpio  [<value to write>]
# load reads everything back and compares. Addresses are bytes, 0 to 0x0FFFFFFF, of any
# alignment; hold the console in reset while its memory changes.

namespace eval jm {
    variable KEY     0x4D37
    variable MAGIC   0x4B37
    variable VERSION 1
    variable IR      23        ;# USER4, hexadecimal, 6 bits
    variable WORDS   256       ;# 16-byte words a scan (4 KB): longer scans are faster if the
                                # cable and hw_server take them
}

# One DR scan; <hex> is the header's 64 bits, with the data above them
proc jm::scan {bits hex} { return [scan_dr_hw_jtag $bits -tdi $hex] }

proc jm::header {cmd adr} {
    variable KEY
    return [format %08x000%x%04x $adr $cmd $KEY]
}

# BYPASS, then USER4 again: lets the flags refresh
proc jm::select {} {
    variable IR
    scan_ir_hw_jtag 6 -tdi 3f
    run_state_hw_jtag IDLE
    after 1
    scan_ir_hw_jtag 6 -tdi $IR
}

# {words written since configuration, flags}; an error if this is no such image
proc jm::status {} {
    variable MAGIC
    variable VERSION
    select
    set hex [scan 64 0000000000000000]
    scan_fields $hex words flags version magic
    if {$magic != $MAGIC} {
        error "IADTM: no memory port on USER4 (read $hex): is an image with qk7_ddr3_hp loaded?"
    }
    if {$version != $VERSION} { error "IADTM: memory port layout $version, this script knows $VERSION" }
    return [list $words $flags]
}
proc jm::scan_fields {hex w f v m} {
    upvar $w words $f flags $v version $m magic
    set hex [string range "0000000000000000$hex" end-15 end]
    foreach {n a b} {words 0 7 flags 8 9 version 10 11 magic 12 15} {
        set $n [expr "0x[string range $hex $a $b]"]
    }
}

# The status, and an error if the DDR3 is not ready or a flag is up
proc jm::check {} {
    lassign [status] words flags
    if {!($flags & 0x01)} { error "IADTM: the DDR3 has not calibrated" }
    if {$flags & 0x04}    { error "IADTM: a word was lost on its way in (TCK too fast?)" }
    if {$flags & 0x08}    { error "IADTM: a word was not there in time on the way out (TCK too fast?)" }
    if {$flags & 0x10}    { puts "IADTM: note: the console asked the memory port for something it can't do" }
    return $words
}

# <bytes> from <adr>, as a binary string
proc jm::read {adr bytes} {
    variable WORDS
    if {$bytes <= 0} { return "" }
    set at    [expr {$adr & ~15}]
    set end   [expr {$adr + $bytes}]
    set skip  [expr {$adr - $at}]
    set data  ""
    while {$at < $end} {
        set n [expr {min($WORDS, ($end - $at + 15) / 16)}]
        # 128 bits of nothing come before the data; the first bit out is the lowest
        set hex [scan [expr {192 + 128 * $n}] \
            "[string repeat 0 [expr {32 * ($n + 1)}]][header 2 $at]"]
        set hex [string range "[string repeat 0 [expr {32 * $n + 48}]]$hex" end-[expr {32 * $n + 47}] end]
        append data [string reverse [binary decode hex [string range $hex 0 [expr {32 * $n - 1}]]]]
        incr at [expr {16 * $n}]
    }
    return [string range $data $skip [expr {$skip + $bytes - 1}]]
}

# A binary string to <adr>; the bytes around it in its first and last words are kept
proc jm::write {adr data} {
    variable WORDS
    if {$data eq ""} { return }
    if {$adr < 0 || $adr + [string length $data] > 0x10000000} {
        error [format "IADTM: %d bytes at 0x%08X are not inside the 256 MB" [string length $data] $adr]
    }
    set head [expr {$adr & 15}]
    if {$head} { set data "[read [expr {$adr - $head}] $head]$data"; incr adr -$head }
    set tail [expr {-[string length $data] & 15}]
    if {$tail} { append data [read [expr {$adr + [string length $data]}] $tail] }
    set before [check]
    set len [string length $data]
    for {set i 0} {$i < $len} {incr i [expr {16 * $WORDS}]} {
        set part [string range $data $i [expr {$i + 16 * $WORDS - 1}]]
        scan [expr {64 + 8 * [string length $part]}] \
            "[binary encode hex [string reverse $part]][header 1 [expr {$adr + $i}]]"
    }
    set words [expr {([check] - $before) & 0xFFFFFFFF}]
    if {$words != $len / 16} { error "IADTM: $words words arrived of [expr {$len / 16}]" }
}

proc jm::gpio_out {value} {
    scan 128 "[format %016llx [expr {$value & 0xFFFFFFFFFFFFFFFF}]][header 3 0]"
}
proc jm::gpio_in {} {
    set hex [scan 256 "[string repeat 0 48][header 4 0]"]
    return [expr "0x[string range [string repeat 0 64]$hex end-63 end-48]"]
}

proc jm::load {args} {
    foreach item $args {
        if {![regexp {^(.+)@(0[xX][0-9a-fA-F]+|[0-9]+)$} $item -> name adr]} {
            error "IADTM: $item: give <file>@<address>"
        }
        set adr [expr {$adr}]
        set f [open $name rb]
        set data [::read $f]
        close $f
        set t [clock milliseconds]
        write $adr $data
        if {[read $adr [string length $data]] ne $data} { error "IADTM: $name reads back wrong" }
        check
        puts [format "IADTM: %s: %d bytes at 0x%08X, read back the same, %.1f s" $name \
            [string length $data] $adr [expr {([clock milliseconds] - $t) / 1000.0}]]
    }
}

proc jm::dump {adr bytes name} {
    check
    set f [open $name wb]
    puts -nonewline $f [read [expr {$adr}] [expr {$bytes}]]
    close $f
    check
    puts [format "IADTM: %d bytes from 0x%08X in %s" $bytes $adr $name]
}

proc jm::open_cable {url} {
    open_hw_manager
    connect_hw_server -url $url
    open_hw_target -jtag_mode on
    run_state_hw_jtag RESET
    run_state_hw_jtag IDLE
    check
}
proc jm::close_cable {} {
    close_hw_target
    disconnect_hw_server
    close_hw_manager
}

if {![info exists IADTM_LIB]} {
    set rest [lassign $argv url what]
    jm::open_cable $url
    switch -- $what {
        load    { jm::load {*}$rest }
        dump    { jm::dump {*}$rest }
        gpio    {
            if {[llength $rest]} { jm::gpio_out [lindex $rest 0] }
            puts [format "gpio in: %016llx" [jm::gpio_in]]
        }
        default { error "IADTM: $what: load, dump or gpio" }
    }
    jm::close_cable
}
