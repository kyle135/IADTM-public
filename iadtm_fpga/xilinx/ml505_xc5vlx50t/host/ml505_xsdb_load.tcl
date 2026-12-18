# Author: Kyle D. Gilsdorf
# Load a bitstream into the ML505's XC5VLX50T over JTAG with Vivado's xsdb and hw_server
# (FEAT-086). Vivado's own `fpga` command stops before Virtex-5, and iMPACT has not run on
# this host, so this shifts the configuration by hand, as UG191 (Virtex-5 Configuration
# User Guide, "JTAG configuration") lays out:
#   JPROGRAM (0x3CB), wait for INIT, CFG_IN (0x3C5) with the bitstream (each byte MSB
#   first), JSTART (0x3CC) with 16 clocks in Run-Test/Idle, then read DONE from the IR
#   capture.
# Volatile: the Platform Flash and System ACE are not touched.
#
# usage: xsdb ml505_xsdb_load.tcl <file.bit> [hw_server url]
# The url defaults to TCP:localhost:3121 (an hw_server already running there is shared;
# this script never starts one). Only the XC5VLX50T target is selected.
set BIT [lindex $argv 0]
set URL [lindex $argv 1]
if {$URL eq ""} { set URL TCP:localhost:3121 }

set CHAIN {
    0x02a96093 xc5vlx50t  10
    0x0a001093 sysace      8
    0x09608093 xc95144xl   8
    0x05059093 xcf32p     16
}

# The configuration data of a .bit file: skip the header fields up to 'e' (data length)
proc bit_data {path} {
    set f [open $path rb]
    set raw [read $f]
    close $f
    binary scan $raw S hlen
    set pos [expr {2 + $hlen}]
    binary scan $raw @${pos}S one
    incr pos 2
    while {1} {
        binary scan $raw @${pos}a1 key
        incr pos
        if {$key eq "e"} {
            binary scan $raw @${pos}I len
            incr pos 4
            return [string range $raw $pos [expr {$pos + $len - 1}]]
        }
        binary scan $raw @${pos}S flen
        incr pos 2
        if {$key eq "b"} { puts "bitstream for [string trimright [string range $raw $pos [expr {$pos + $flen - 1}]] "\0"]" }
        incr pos $flen
    }
}

# Each byte goes MSB first; xsdb's -binary shifts each byte LSB first, so reverse the bits
proc reverse_bits {data} {
    set map {}
    for {set b 0} {$b < 256} {incr b} {
        set r 0
        for {set i 0} {$i < 8} {incr i} { if {$b & (1 << $i)} { set r [expr {$r | (0x80 >> $i)}] } }
        lappend map [binary format c $b] [binary format c $r]
    }
    return [string map $map $data]
}

if {[catch {connect -url $URL} msg]} { puts "ERR connect $URL: $msg"; exit 1 }
foreach {id name irlen} $CHAIN {
    catch { jtag device_properties [list idcode $id mask 0x0fffffff name $name irlen $irlen] }
}
set fpga ""
foreach t [jtag targets -target-properties] {
    if {[dict exists $t idcode] && (("0x[dict get $t idcode]" & 0x0fffffff) == 0x02a96093)} {
        set fpga [dict get $t node_id]
        break
    }
}
if {$fpga eq ""} { puts "ERR no XC5VLX50T among the JTAG targets:\n[jtag targets]"; exit 1 }
jtag targets $fpga

set data [reverse_bits [bit_data $BIT]]
set nbytes [string length $data]
puts "configuration data: $nbytes bytes"

proc ir {seq code} { $seq irshift -state IDLE -hex 10 [format %02x%02x [expr {$code & 0xff}] [expr {$code >> 8}]] }

jtag lock 10000
set s [jtag sequence]
$s state RESET
ir $s 0x3cb                                 ;# JPROGRAM
$s state IDLE 10
$s delay 20000                              ;# INIT_B comes back after the clear
ir $s 0x3c5                                 ;# CFG_IN
set CHUNK 65536
for {set off 0} {$off < $nbytes} {incr off $CHUNK} {
    set part [string range $data $off [expr {$off + $CHUNK - 1}]]
    set last [expr {$off + $CHUNK >= $nbytes}]
    $s drshift -state [expr {$last ? "IDLE" : "DRPAUSE"}] -binary [expr {8 * [string length $part]}] $part
}
ir $s 0x3cc                                 ;# JSTART
$s state IDLE 16
$s state RESET
$s irshift -state IDLE -capture -hex 10 ffff ;# BYPASS, capturing the IR status
set r [$s run -integer]
$s delete
jtag unlock

set st [lindex $r end]
set done [expr {($st >> 5) & 1}]
puts [format "IR capture 0x%03x: DONE = %d" $st $done]
disconnect
exit [expr {$done ? 0 : 1}]
