# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Synthesize, place and route one iadtm_ip top with Vivado (non-project) and report its
# timing.
#
# vivado -mode batch -source run_xilinx_impl.tcl -tclargs \
#     <top> <part> <sources.f> <includes.f> <constraints.xdc> [define ...]
#
# The constraints file defines the clocks and any clock-domain-crossing constraints.
# I/O buffers are inserted and the I/O are placed by the tool; I/O timing is not
# constrained, so the reports cover the register-to-register paths. Reports are
# written to the current directory:
#   <top>_timing_summary.rpt   report_timing_summary (setup, hold, pulse width)
#   <top>_clock_interaction.rpt, <top>_cdc.rpt (report_cdc -details), <top>_bus_skew.rpt
#   <top>_utilization.rpt, <top>_methodology.rpt
#   <top>_impl_summary.txt     worst setup and hold slack per clock pair, and Fmax
#                              per clock from its worst intra-clock setup path
#----------------------------------------------------------------------------------------
proc read_path_list {path} {
    set handle [open $path r]
    set paths {}
    foreach line [split [read $handle] "\n"] {
        set line [string trim $line]
        if {$line ne ""} {
            lappend paths $line
        }
    }
    close $handle
    return $paths
}

if {[llength $argv] < 5} {
    error "usage: run_xilinx_impl.tcl <top> <part> <sources.f> <includes.f> <constraints.xdc> \[define ...\]"
}
lassign $argv top part source_list include_list xdc
set defines [lrange $argv 5 end]

set sources [read_path_list $source_list]
if {![llength $sources]} {
    error "HDL source list is empty: $source_list"
}
foreach source $sources {
    if {![file isfile $source]} {
        error "missing HDL source: $source"
    }
    if {[string tolower [file extension $source]] in {.vh .svh}} {
        continue
    }
    read_verilog -sv $source
}
if {![file isfile $xdc]} {
    error "missing constraints file: $xdc"
}
read_xdc $xdc

set includes {}
foreach include [read_path_list $include_list] {
    if {[file isdirectory $include]} {
        lappend includes $include
    }
}

set_msg_config -id {Synth 8-4445} -new_severity ERROR

set command [list synth_design -top $top -part $part]
# XILINX_IMPL_OOC=1: out-of-context, no I/O buffers or pin placement, for a top with more
# ports than the package has pins (sha256_hmac's 256-bit digest). Off by default.
if {[info exists ::env(XILINX_IMPL_OOC)] && $::env(XILINX_IMPL_OOC) ni {"" 0}} {
    lappend command -mode out_of_context
}
if {[llength $includes]} {
    lappend command -include_dirs $includes
}
foreach define $defines {
    lappend command -verilog_define $define
}
{*}$command

# XILINX_IMPL_DEBUG_TCL: a script sourced after synthesis, before opt_design, that adds
# debug cores (create_debug_core, connect_debug_port) to the synthesized netlist. With
# xilinx_bit the probe file <top>.ltx is written beside <top>.bit.
if {[info exists ::env(XILINX_IMPL_DEBUG_TCL)] && $::env(XILINX_IMPL_DEBUG_TCL) ne ""} {
    source $::env(XILINX_IMPL_DEBUG_TCL)
}

# XILINX_IMPL_EXPLORE=1: harder placement, physical optimisation and routing, then a
# post-route phys_opt_design, for a design a little short of timing. It takes longer.
# Off by default (the default directives).
# It leaves <top>_placed.dcp and <top>_routed.dcp, so a miss or a tool crash in these
# long runs can be examined without running them again.
# XILINX_IMPL_PLACE=<directive>: another place_design directive than ExtraTimingOpt for it,
# for a design whose slack depends on where things happen to be placed.
if {[info exists ::env(XILINX_IMPL_EXPLORE)] && $::env(XILINX_IMPL_EXPLORE) ni {"" 0}} {
    opt_design -directive Explore
    set place_directive ExtraTimingOpt
    if {[info exists ::env(XILINX_IMPL_PLACE)] && $::env(XILINX_IMPL_PLACE) ne ""} {
        set place_directive $::env(XILINX_IMPL_PLACE)
    }
    place_design -directive $place_directive
    write_checkpoint -force ${top}_placed.dcp
    phys_opt_design -directive AggressiveExplore
    route_design -directive AggressiveExplore
    write_checkpoint -force ${top}_routed.dcp
    phys_opt_design -directive AggressiveExplore
} else {
    opt_design
    place_design
    phys_opt_design
    route_design
    # XILINX_IMPL_POSTROUTE=1: the default flow, then a post-route phys_opt_design when
    # setup timing is missed. For a nearly full device that Explore's placement no longer
    # packs (the PS1 rev 1.30: 13,300 of 13,300 slices) but that misses by picoseconds.
    if {[info exists ::env(XILINX_IMPL_POSTROUTE)] && $::env(XILINX_IMPL_POSTROUTE) ni {"" 0}} {
        if {[get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]] < 0} {
            phys_opt_design -directive AggressiveExplore
        }
    }
}

report_timing_summary -max_paths 10 -report_unconstrained -file ${top}_timing_summary.rpt
report_clock_interaction -file ${top}_clock_interaction.rpt
report_cdc -details -file ${top}_cdc.rpt
report_bus_skew -file ${top}_bus_skew.rpt
report_utilization -file ${top}_utilization.rpt
report_methodology -file ${top}_methodology.rpt

#----------------------------------------------------------------------------------------
# Summary: worst setup and hold slack per clock pair, Fmax from intra-clock setup paths
#----------------------------------------------------------------------------------------
# Slack of a path, or n/a: a -datapath_only crossing has no hold check
proc path_slack {path} {
    if {![llength $path]} {
        return "     n/a"
    }
    set slack [get_property SLACK $path]
    if {$slack eq ""} {
        return "     n/a"
    }
    return [format "%8.3f" $slack]
}

set summary [open ${top}_impl_summary.txt w]
puts $summary "top $top  part $part  constraints [file tail $xdc]"
foreach from [get_clocks] {
    foreach to [get_clocks] {
        set setup [get_timing_paths -from $from -to $to -setup -max_paths 1 -nworst 1]
        set hold  [get_timing_paths -from $from -to $to -hold  -max_paths 1 -nworst 1]
        if {![llength $setup]} {
            continue
        }
        set line [format "%-8s -> %-8s  setup WNS %s ns  hold WHS %s ns" \
                      [get_property NAME $from] [get_property NAME $to] \
                      [path_slack $setup] [path_slack $hold]]
        if {$from eq $to} {
            set period [get_property PERIOD $from]
            set fmax   [expr {1000.0 / ($period - [get_property SLACK $setup])}]
            append line [format "  period %.3f ns  Fmax %.1f MHz" $period $fmax]
        }
        puts $summary $line
    }
}
puts $summary [format "design   setup WNS %s ns  hold WHS %s ns" \
                   [path_slack [get_timing_paths -setup -max_paths 1 -nworst 1]] \
                   [path_slack [get_timing_paths -hold  -max_paths 1 -nworst 1]]]
close $summary

set handle [open ${top}_impl_summary.txt]
foreach line [split [read $handle] "\n"] {
    if {$line ne ""} {
        puts "\[xilinx_impl\] $line"
    }
}
close $handle

# xilinx_bit sets XILINX_IMPL_BIT: write <top>.bit, but only when setup and hold are
# met, so a bitstream beside the reports always met timing. The XDC must then place
# every I/O (PACKAGE_PIN and IOSTANDARD); write_bitstream refuses unplaced ports.
if {[info exists ::env(XILINX_IMPL_BIT)] && $::env(XILINX_IMPL_BIT) ni {"" 0}} {
    set wns [get_property SLACK [get_timing_paths -setup -max_paths 1 -nworst 1]]
    set whs [get_property SLACK [get_timing_paths -hold  -max_paths 1 -nworst 1]]
    if {$wns eq "" || $whs eq ""} {
        error "\[xilinx_bit\] no timed paths; check the create_clock in the XDC"
    }
    if {$wns < 0 || $whs < 0} {
        error "\[xilinx_bit\] timing not met (setup $wns ns, hold $whs ns); no bitstream written"
    }
    report_drc -file ${top}_drc.rpt
    # XILINX_IMPL_DCP=1: also keep the final design, as <top>_final.dcp, so that memory
    # contents can be changed and a bitstream written again without a new place and route.
    if {[info exists ::env(XILINX_IMPL_DCP)] && $::env(XILINX_IMPL_DCP) ni {"" 0}} {
        write_checkpoint -force ${top}_final.dcp
    }
    write_bitstream -force ${top}.bit
    puts "\[xilinx_bit\] wrote [file normalize ${top}.bit]"
    file delete -force ${top}.ltx
    if {[llength [get_debug_cores -quiet]]} {
        write_debug_probes -force ${top}.ltx
        puts "\[xilinx_bit\] wrote [file normalize ${top}.ltx]"
    }
}
