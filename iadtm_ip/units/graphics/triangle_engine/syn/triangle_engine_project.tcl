# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Makes a Vivado project of the triangle engine for a timing build at 100 MHz, and opens it.
#
#   In Vivado: Tools > Run Tcl Script..., and pick this file.
#   In a shell: make vivado_project
#               vivado -source syn/triangle_engine_project.tcl [-tclargs <part>]
#
# The part is the ZedBoard's, xc7z020clg484-1, unless another is given; xc7k325tffg676-1 is the
# QMTECH Kintex-7 board's. Each part has a project of its own:
#   build/vivado/<part>/triangle_engine.xpr
#
# The engine's files come from inc/triangle_engine_filelist.mk. If the project is there already,
# it is opened and its files brought in line with that list, so run this again after the
# list has changed. Nothing is built here: press Run Implementation. The reports are then
#   build/vivado/<part>/triangle_engine.runs/impl_1/
#       triangle_engine_fit_timing_summary_routed.rpt
#       triangle_engine_fit_utilization_placed.rpt
#----------------------------------------------------------------------------------------
# In a procedure, since Vivado's console would keep the variables
proc triangle_engine_filelist {path unit_dir ip_dir} {
    # The .sv files of ALL_VERILOG_HDL_FILES, with full paths
    set handle [open $path r]
    set text [string map [list "\\\r\n" " " "\\\n" " " "\r" ""] [read $handle]]
    close $handle
    set files {}
    foreach line [split $text "\n"] {
        if {![regexp {^\s*ALL_VERILOG_HDL_FILES\s*\+?:?=(.*)$} $line -> words]} { continue }
        foreach word [regexp -all -inline {\S+} $words] {
            set file [string map [list \
                {$(TRIANGLE_ENGINE_HDL_DIRECTORY)} [file join $unit_dir hdl] \
                {$(TRIANGLE_ENGINE_DIRECTORY)}     $unit_dir \
                {$(IADTM_IP_DIRECTORY)}          $ip_dir] $word]
            if {[string first {$(} $file] >= 0} {
                error "$path: this script doesn't know the variable in $word"
            }
            if {![file isfile $file]} { error "missing HDL source: $file" }
            lappend files [file normalize $file]
        }
    }
    if {![llength $files]} { error "no HDL files in $path" }
    return $files
}

proc triangle_engine_project {script arguments} {
    set syn_dir  [file dirname $script]
    set unit_dir [file dirname $syn_dir]
    set ip_dir   [file normalize [file join $unit_dir .. .. ..]]
    set part     xc7z020clg484-1
    foreach argument $arguments {
        if {![string match xc* $argument]} { error "not a part: $argument" }
        set part $argument
    }
    if {![llength [get_parts -quiet $part]]} {
        error "This Vivado has no $part. Add its device family in the installer (Help > Add\
               Design Tools or Devices), or give another part; `get_parts` lists them."
    }

    set wanted [triangle_engine_filelist \
        [file join $unit_dir inc triangle_engine_filelist.mk] $unit_dir $ip_dir]
    lappend wanted [file normalize [file join $syn_dir triangle_engine_fit.sv]]

    if {[current_project -quiet] ne ""} { close_project }
    set dir [file join $unit_dir build vivado $part]
    set xpr [file join $dir triangle_engine.xpr]
    if {[file exists $xpr]} {
        open_project $xpr
        set new 0
    } else {
        create_project triangle_engine $dir -part $part
        set new 1
    }

    # The sources, by what the project has and what the list says
    set sources [get_filesets sources_1]
    set have {}
    foreach file [get_files -quiet -of_objects $sources] {
        set file [file normalize $file]
        if {$file in $wanted} {
            lappend have $file
        } else {
            remove_files -fileset $sources $file
            puts "IADTM: no longer in the list, removed: $file"
        }
    }
    set missing {}
    foreach file $wanted {
        if {$file ni $have} { lappend missing $file }
    }
    if {[llength $missing]} { add_files -norecurse -fileset $sources $missing }

    if {$new} {
        add_files -norecurse -fileset [get_filesets constrs_1] \
            [file normalize [file join $syn_dir triangle_engine_fit.xdc]]
        set_property verilog_define XILINX_VIVADO $sources
        set_property top triangle_engine_fit $sources
        # As the board builds' tcl/impl.tcl
        set_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED true [get_runs impl_1]
    }
    update_compile_order -fileset sources_1

    puts "IADTM: [expr {$new ? {made} : {opened}}] $xpr"
    puts "IADTM: [llength $wanted] sources, [llength $missing] of them new; part [get_property PART [current_project]]; 100 MHz"
    puts "IADTM: press Run Implementation. The timing report is then"
    puts "IADTM: [file join $dir triangle_engine.runs impl_1 triangle_engine_fit_timing_summary_routed.rpt]"
}

triangle_engine_project [file normalize [info script]] [expr {[info exists ::argv] ? $::argv : {}}]
