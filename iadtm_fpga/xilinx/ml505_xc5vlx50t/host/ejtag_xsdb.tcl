# Author: Kyle D. Gilsdorf
# ML505 EJTAG tunnel (FEAT-086): scan server for ejtag_bridge.py, through Vivado's xsdb
# and hw_server, with any cable hw_server drives (a Xilinx Platform Cable USB, a Digilent
# JTAG-HS2).
#
# usage: xsdb ejtag_xsdb.tcl <width> [hw_server url]
#
# Connects to hw_server (default TCP:localhost:3121; one already running there is shared,
# and this script never starts one), tells it the IR
# lengths of the ML505's chain (Vivado's device list stops before Virtex-5), selects the
# XC5VLX50T, prints "READY <cable> | <device>", then reads commands from stdin, one per line:
#   S <hex>   load USER3 (IR 0x3E2) and shift <width> bits (exactly <width>/4 hex digits,
#             MSB first; bit 0 is shifted first) through its DR; prints "R <hex>", the
#             bits captured, in the same order
#   Q         exit
# Errors print "ERR <message>".
set W   [lindex $argv 0]
set URL [lindex $argv 1]
fconfigure stdout -buffering line
fconfigure stdin -buffering line

# The board's chain: IDCODE (version masked), name, IR length
set CHAIN {
    0x02a96093 xc5vlx50t  10
    0x0a001093 sysace      8
    0x09608093 xc95144xl   8
    0x05059093 xcf32p     16
}
set USER3 0x3e2

if {$URL eq ""} { set URL TCP:localhost:3121 }
if {[catch { connect -url $URL } msg]} {
    puts "ERR connect: $msg"; exit 1
}
foreach {id name irlen} $CHAIN {
    catch { jtag device_properties [list idcode $id mask 0x0fffffff name $name irlen $irlen] }
}

# Pick the FPGA by IDCODE (hw_server reports it as hex digits, version included)
set fpga ""
set cable ""
if {[catch { jtag targets -target-properties } targets]} { puts "ERR jtag targets: $targets"; exit 1 }
foreach t $targets {
    if {[dict exists $t idcode] && (("0x[dict get $t idcode]" & 0x0fffffff) == 0x02a96093)} {
        set fpga [dict get $t node_id]
        set fpga_name [dict get $t name]
        set cable [dict get $t jtag_cable_name]
        break
    }
}
if {$fpga eq ""} { puts "ERR no XC5VLX50T among the JTAG targets: [string map {"\n" " / "} [jtag targets]]"; exit 1 }
jtag targets $fpga
catch { jtag lock 10000 }
puts "READY $cable | $fpga_name"

# MSB-first hex (the bridge's order) <-> xsdb's -hex (first byte first, LSB shifted first)
proc swap_bytes {hex} {
    if {[string length $hex] % 2} { set hex "0$hex" }
    set out ""
    for {set i [expr {[string length $hex] - 2}]} {$i >= 0} {incr i -2} {
        append out [string range $hex $i [expr {$i + 1}]]
    }
    return $out
}

while {[gets stdin line] >= 0} {
    set op [lindex $line 0]
    if {$op eq "S"} {
        if {[catch {
            set seq [jtag sequence]
            $seq irshift -state IDLE -hex 10 [swap_bytes [format %04x $USER3]]
            $seq drshift -state IDLE -capture -hex $W [swap_bytes [lindex $line 1]]
            set r [$seq run -hex -single]
            $seq delete
        } msg]} {
            puts "ERR $msg"
        } else {
            set r [swap_bytes $r]
            set n [expr {$W / 4}]
            puts "R [string range $r end-[expr {$n - 1}] end]"
        }
    } elseif {$op eq "Q"} {
        break
    }
}
catch { jtag unlock }
catch { disconnect }
exit 0
