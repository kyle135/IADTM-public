# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Synthesize one iadtm_ip top with Vivado (non-project).
#
# vivado -mode batch -source run_xilinx_synth.tcl -tclargs \
#     <top> <part> <sources.f> <includes.f> [define ...]
#
# Each define is NAME or NAME=VALUE. Reports are written to the current directory.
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

if {[llength $argv] < 4} {
    error "usage: run_xilinx_synth.tcl <top> <part> <sources.f> <includes.f> \[define ...\]"
}
lassign $argv top part source_list include_list
set defines [lrange $argv 4 end]

set sources [read_path_list $source_list]
if {![llength $sources]} {
    error "HDL source list is empty: $source_list"
}
foreach source $sources {
    if {![file isfile $source]} {
        error "missing HDL source: $source"
    }
    # Headers arrive through `include. Everything else is read as SystemVerilog,
    # as in the simulation and LibreLane flows.
    if {[string tolower [file extension $source]] in {.vh .svh}} {
        continue
    }
    read_verilog -sv $source
}

set includes {}
foreach include [read_path_list $include_list] {
    if {[file isdirectory $include]} {
        lappend includes $include
    }
}

# A $readmem data file that cannot be opened is otherwise ignored, leaving the
# memory empty. Quartus treats it as an error; do the same here.
set_msg_config -id {Synth 8-4445} -new_severity ERROR

# I/O buffers are inserted, as in the board flows, so bidirectional ports keep
# their tristate drivers. Synthesis does not check the port count against the
# part's package.
set command [list synth_design -top $top -part $part]
if {[llength $includes]} {
    lappend command -include_dirs $includes
}
foreach define $defines {
    lappend command -verilog_define $define
}
{*}$command

report_utilization -file ${top}_utilization.rpt
