# Author: Kyle D. Gilsdorf
# Set up the Zynq PS (clocks, DDR, MIO) with ps7_init, then load a bitstream into the PL,
# then ps7_post_config (PL level shifters on, FPGA resets released), over the ZedBoard's
# USB-JTAG (J17). For any ZedBoard top that uses the PS DDR (hdl/zedboard_ps7_hp0.sv).
#   xsdb ps7_program.tcl <bitstream> <ps7_init.tcl> [<hw_server url> [<file>@<hexaddr> ...]]
# Each <file>@<hexaddr> (raw binary) is written into the DDR at that address (dow -data, with
# the A9 stopped) after ps7_init and before the bitstream, so the PL never starts on empty DDR.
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
# and caches are off after rst -system. Add nothing before this that turns them on.
foreach i $images {
    lassign $i img addr
    dow -data $img $addr
    puts "IADTM: wrote $img ([file size $img] bytes) to $addr"
}
fpga -file $bit_file
puts "IADTM: programmed the PL with $bit_file"
ps7_post_config
puts "IADTM: ps7_post_config done (level shifters on)"
disconnect
