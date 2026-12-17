# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Synthesize one iadtm_ip top with Quartus Analysis & Synthesis (quartus_map).
#
# quartus_sh -t run_altera_synth.tcl \
#     <top> <family> <device> <sources.f> <includes.f> [define ...]
#
# Each define is NAME or NAME=VALUE. The project and its reports are written to
# the current directory.
#----------------------------------------------------------------------------------------
package require ::quartus::project
package require ::quartus::flow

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
    error "usage: run_altera_synth.tcl <top> <family> <device> <sources.f> <includes.f> \[define ...\]"
}
lassign $argv top family device source_list include_list
set defines [lrange $argv 5 end]

set sources [read_path_list $source_list]
if {![llength $sources]} {
    error "HDL source list is empty: $source_list"
}

project_new -overwrite -revision $top $top
set_global_assignment -name FAMILY $family
set_global_assignment -name DEVICE $device
set_global_assignment -name TOP_LEVEL_ENTITY $top
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files

foreach source $sources {
    if {![file isfile $source]} {
        error "missing HDL source: $source"
    }
    # Headers arrive through `include. Everything else is read as SystemVerilog,
    # as in the simulation and LibreLane flows.
    if {[string tolower [file extension $source]] in {.vh .svh}} {
        continue
    }
    set_global_assignment -name SYSTEMVERILOG_FILE $source
}
foreach include [read_path_list $include_list] {
    if {[file isdirectory $include]} {
        set_global_assignment -name SEARCH_PATH $include
    }
}
foreach define $defines {
    set_global_assignment -name VERILOG_MACRO $define
}

# Analysis & Synthesis only: the fitter is what enforces the device's pin and
# logic-element budget, so every unit maps regardless of its size.
if {[catch {execute_module -tool map} result]} {
    project_close
    error "Analysis & Synthesis failed for $top: $result"
}
project_close
