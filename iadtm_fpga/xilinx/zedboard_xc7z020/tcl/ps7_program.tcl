# Author: Kyle D. Gilsdorf
# Set up the Zynq PS (clocks, DDR, MIO) with ps7_init, then load a bitstream into the PL,
# then ps7_post_config (PL level shifters on, FPGA resets released), over the ZedBoard's
# USB-JTAG (J17). For any ZedBoard top that uses the PS DDR (hdl/zedboard_ps7_hp0.sv).
#   xsdb ps7_program.tcl <bitstream> <ps7_init.tcl> [<hw_server url> [<file>@<hexaddr> ...]]
# Each <file>@<hexaddr> (raw binary) is written into the DDR at that address (dow -data, with
# the A9 stopped) after ps7_init and before the bitstream, so the PL never starts on empty DDR.
# A file packed by unpack/ps7_pack.py is known by its first four bytes, "IADZ": its address is then the one it has
# within (give 0x0), and unpack/build/ps7_unpack.elf unpacks it on the A9. What it holds is checked there by its CRCs;
# if anything is wrong the bitstream isn't loaded.
# ps7_init.tcl: the ZedBoard one Vivado ships, data/embeddedsw/sample_sdt/zed/sdt/ps7_init.tcl
# (the Makefiles pass it). Volatile: a power cycle or PS reset clears the PS setup and the PL.
# The ZedBoard's boot-mode jumpers should select JTAG (or no bootable card in its SD slot),
# so that nothing else is running on the PS.
set bit_file  [lindex $argv 0]
set init_file [lindex $argv 1]
set hw_url    [expr {[llength $argv] > 2 ? [lindex $argv 2] : "localhost:3121"}]
set images    {}
foreach arg [lrange $argv 3 end] {
    if {![regexp {^(.+)@(0[xX][0-9a-fA-F]+)$} $arg -> img addr]} {
        error "IADTM: expected <file>@<hexaddr>, got $arg"
    }
    lappend images [list $img $addr]
}
foreach f [concat [list $bit_file $init_file] [lmap i $images {lindex $i 0}]] {
    if {![file isfile $f]} { error "IADTM: missing $f" }
}

# The unpacker's words in the OCM: what it says at 32, and the packed data's address for it
set unpacker  [file join [file dirname [file normalize [info script]]] .. unpack build ps7_unpack.elf]
proc packed_at {f} {
    set h [open $f rb]; set head [read $h 12]; close $h
    if {[string range $head 0 3] ne "IADZ"} { return "" }
    binary scan $head @8iu own
    return [format 0x%08X $own]
}
foreach i $images {
    if {[packed_at [lindex $i 0]] ne "" && ![file isfile $unpacker]} { error "IADTM: missing $unpacker (make -C unpack)" }
}
proc unpack_ddr {elf own} {
    dow $elf
    mwr 0x2FFF0 $own
    set begin [clock milliseconds]
    con
    while 1 {
        after 250
        stop
        lassign [mrd -value 0x20 3] state block blocks
        if {$state != 0 && $state != 0x57524B53} break
        if {[clock milliseconds] - $begin > 120000} { error "IADTM: the unpacker doesn't end: block $block of $blocks" }
        con
    }
    # It says so before it has written the caches back and turned them off: a moment more
    con
    after 100
    stop
    if {$state != 0x444F4E45} {
        error [format "IADTM: unpacking failed, %s (0x%08X, block %d of %d): the bitstream isn't loaded" \
            [dict get {3134193665 "no packed data" 3134193666 "the data came over the cable damaged" 3134193667 "a block is damaged" 3134193668 "the A9 stopped with a fault"} $state] $state $block $blocks]
    }
    puts [format "IADTM: unpacked %d blocks in %.1f s, all CRCs right" $blocks [expr {([clock milliseconds] - $begin) / 1000.0}]]
}

# A local hw_server is started if none is running (plain connect does that; -url does not)
if {[catch {connect -url tcp:$hw_url} msg]} {
    if {![string match "localhost:*" $hw_url]} { error "IADTM: no hw_server at $hw_url: $msg" }
    puts "IADTM: no hw_server at $hw_url, starting a local one"
    connect
}
targets -set -nocase -filter {name =~ "APU*"}
rst -system
after 1000
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}
catch {stop}
source $init_file
ps7_init
puts "IADTM: ps7_init done"
# dow -data writes through the A9's view of memory; it reaches the DDR only because the MMU
# and caches are off after rst -system. Add nothing before this that turns them on. The unpacker
# does, and leaves them off again.
foreach i $images {
    lassign $i img addr
    set own [packed_at $img]
    if {$own ne ""} { set addr $own }
    set begin [clock milliseconds]
    dow -data $img $addr
    puts [format "IADTM: wrote %s (%d bytes) to %s in %.0f s" $img [file size $img] $addr [expr {([clock milliseconds] - $begin) / 1000.0}]]
    if {$own ne ""} { unpack_ddr $unpacker $own }
}
fpga -file $bit_file
puts "IADTM: programmed the PL with $bit_file"
ps7_post_config
puts "IADTM: ps7_post_config done (level shifters on)"
disconnect
