# Author: Kyle D. Gilsdorf
# ML505 EJTAG tunnel (FEAT-086): scan server for ejtag_bridge.py --server, through OpenOCD's
# FTDI driver and a Digilent FT232H cable (JTAG-HS2, JTAG-SMT2). Needs an OpenOCD built with
# the ftdi adapter, and no hw_server.
#
# usage, from the board directory: openocd -f ml505_openocd.cfg -f host/ejtag_openocd.tcl
#
# Prints "READY <cable> | <device>", then reads commands from stdin, one per line:
#   S <hex>   load USER3 (IR 0x3E2) and shift 4 bits per hex digit (MSB first; bit 0 is
#             shifted first) through its DR; prints "R <hex>", the bits captured
#   Q         exit
# Errors print "ERR <message>".
gdb_port disabled
tcl_port disabled
telnet_port disabled
init
puts "READY Digilent FT232H | xc5vlx50t"
flush stdout
while {[gets stdin line] >= 0} {
    set op [lindex $line 0]
    if {$op eq "S"} {
        set h [lindex $line 1]
        if {[catch {
            irscan xc5v.tap 0x3e2
            set r [drscan xc5v.tap [expr {4 * [string length $h]}] 0x$h]
        } msg]} { puts "ERR $msg" } else { puts "R $r" }
        flush stdout
    } elseif {$op eq "Q"} { break }
}
shutdown
