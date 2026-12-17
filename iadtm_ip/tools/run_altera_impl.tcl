# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Synthesize and fit one iadtm_ip top with Quartus Prime (quartus_sh); timing is then
# analysed by run_altera_sta.tcl.
#
# quartus_sh -t run_altera_impl.tcl <top> <family> <device> <sources.f> <includes.f> \
#     <constraints.sdc> [define ...]
#
# The project is created in the current directory. The constraints file defines the
# clocks and any clock-domain-crossing constraints; the I/O are placed by the fitter
# and their timing is not constrained.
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

if {[llength $argv] < 6} {
    error "usage: run_altera_impl.tcl <top> <family> <device> <sources.f> <includes.f> <constraints.sdc> \[define ...\]"
}
lassign $argv top family device source_list include_list sdc
set defines [lrange $argv 6 end]

set sources [read_path_list $source_list]
if {![llength $sources]} {
    error "HDL source list is empty: $source_list"
}
if {![file isfile $sdc]} {
    error "missing constraints file: $sdc"
}

project_new -overwrite -revision $top $top
set_global_assignment -name FAMILY $family
set_global_assignment -name DEVICE $device
set_global_assignment -name TOP_LEVEL_ENTITY $top
set_global_assignment -name PROJECT_OUTPUT_DIRECTORY output_files
set_global_assignment -name SDC_FILE $sdc
# Report the synchronizer chains' MTBF (the RTL marks them FORCED_IF_ASYNCHRONOUS).
set_global_assignment -name SYNCHRONIZER_IDENTIFICATION AUTO
set_global_assignment -name ENABLE_ADVANCED_IO_TIMING ON

foreach source $sources {
    if {![file isfile $source]} {
        error "missing HDL source: $source"
    }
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
# ALTERA_IMPL_VIRTUAL_PINS: port name patterns made virtual pins (kept in the netlist,
# not placed on package pins), for a top with more ports than the device has pins
# (sha256_hmac's 256-bit digest). Empty by default.
if {[info exists ::env(ALTERA_IMPL_VIRTUAL_PINS)]} {
    foreach pattern $::env(ALTERA_IMPL_VIRTUAL_PINS) {
        set_instance_assignment -name VIRTUAL_PIN ON -to $pattern
    }
}

foreach module {map fit} {
    if {[catch {execute_module -tool $module} result]} {
        project_close
        error "quartus_$module failed for $top: $result"
    }
}
project_close
