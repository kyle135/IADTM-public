# Author: Kyle D. Gilsdorf
# Start the Ethernet loader (net/build/ps7_net.elf) on the ZedBoard's ARM over the USB-JTAG (J17). The board is reset, and the
# PL is empty after it unless a bitstream is given; the console in it then stays in reset until net/ps7_net.py lets it start.
#   xsdb ps7_net.tcl <ps7_net.elf> <ps7_init.tcl> [<hw_server url> [<bitstream>]]
lassign $argv elf init_file hw_url bit_file
if {$hw_url eq ""} { set hw_url "localhost:3121" }
foreach f [concat [list $elf $init_file] $bit_file] { if {![file isfile $f]} { error "IADTM: missing $f" } }
if {[catch {connect -url tcp:$hw_url} msg]} {
    if {![string match "localhost:*" $hw_url]} { error "IADTM: no hw_server at $hw_url: $msg" }
    connect
}
targets -set -nocase -filter {name =~ "APU*"}
rst -system
after 1000
targets -set -nocase -filter {name =~ "*Cortex-A9*#0"}
catch {stop}
# With the boot jumpers at the SD card (BOOT_MODE 5) and one with a BOOT.BIN in J12, that has started by now: its ps7_init has set the ARM's PLL
if {([mrd -value 0xF800025C] & 7) == 5 && (([mrd -value 0xF8000100] >> 12) & 0x7F) != 0x1A} {
    con
    disconnect
    error "IADTM: the SD card in J12 starts the board, and the loader with it: use make send_bit. For this way take the card out, or set JP9 and JP10 to GND and switch the board off and on"
}
source $init_file
ps7_init
if {$bit_file ne ""} {
    fpga -file $bit_file
    # As ps7_post_config, but for the last step: the PL's resets stay on (FPGA_RST_CTRL)
    mwr -force 0xF8000008 0xDF0D
    mwr -force 0xF8000240 0xF
    mwr -force 0xF8000900 0xF
    mwr -force 0xF8000004 0x767B
}
dow $elf
con
# It says at 32 that it works, and then the link's speed
for {set i 0} {$i < 40} {incr i} {
    after 250
    stop
    lassign [mrd -value 0x20 3] state link frames
    con
    if {$state == 0xBAD00004} { error "IADTM: the loader stopped with a fault" }
    if {$state == 0x57524B53 && $link} break
}
if {$state != 0x57524B53} { error [format "IADTM: the loader doesn't run (0x%08X)" $state] }
puts [expr {$link ? "IADTM: the loader runs, the link is up at $link Mbit/s" : "IADTM: the loader runs, but there is no link: the cable?"}]
disconnect
