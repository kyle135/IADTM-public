source [file join [file normalize [file dirname [info script]]] vivado_threads.tcl]

if {[llength $argv] < 1} {
  puts stderr "usage: vivado -mode batch -source build.tcl -tclargs <synth|pnr|bit|sta>"
  exit 2
}

set action [lindex $argv 0]
set script_dir [file normalize [file dirname [info script]]]
set project_file [file join $script_dir XCK70T.xpr]
set srcset_name sources_1

if {![file exists $project_file]} {
  puts stderr "project file not found: $project_file"
  exit 2
}

proc run_target {project_file action} {
  global script_dir
  open_project $project_file

  # Auto-upgrade any locked IP (for example, stale metadata after manual edits)
  # so target generation and dependent runs can proceed.
  set locked_ips [get_ips -quiet -filter {IS_LOCKED == 1}]
  if {[llength $locked_ips] > 0} {
    upgrade_ip $locked_ips
  }

  # Ensure required generated IP outputs exist before launching project runs.
  set all_ips [get_ips *]
  if {[llength $all_ips] > 0} {
    reset_target all $all_ips
    generate_target all $all_ips
    export_ip_user_files -of_objects $all_ips -no_script -sync -force
  }

  # Keep OOC IP synthesis runs current before top-level runs.
  set ip_synth_runs [list]
  foreach r [get_runs -quiet *_synth_1] {
    if {$r ne "synth_1"} {
      lappend ip_synth_runs $r
    }
  }
  if {[llength $ip_synth_runs] > 0} {
    foreach r $ip_synth_runs {
      reset_run $r
    }
    eval launch_runs $ip_synth_runs
    foreach r $ip_synth_runs {
      wait_on_run $r
    }
  }

  switch -- $action {
    synth {
      reset_run synth_1
      launch_runs synth_1
      wait_on_run synth_1
    }
    pnr {
      reset_run impl_1
      launch_runs impl_1 -to_step route_design
      wait_on_run impl_1
      # Post-route physical optimization: relocates cells to close marginal paths
      # that the router opened after placement phys_opt. Runs after route_design
      # on the in-memory design; results captured in a separate checkpoint/report.
      open_run impl_1 -name impl_1
      set postroute_physopt_rpt [file join $script_dir XCK70T.runs impl_1 \
          fpga_top_timing_summary_postroute_physopt.rpt]
      phys_opt_design -directive AggressiveExplore
      report_timing_summary -warn_on_violation -file $postroute_physopt_rpt
      set postroute_wns [get_property SLACK \
          [get_timing_paths -max_paths 1 -nworst 1 -setup]]
      puts "Post-route phys_opt WNS: $postroute_wns ns"
      write_checkpoint -force [file join $script_dir XCK70T.runs impl_1 \
          fpga_top_postroute_physopt.dcp]
    }
    bit {
      reset_run synth_1
      set_property strategy Flow_PerfOptimized_high [get_runs synth_1]
      launch_runs synth_1
      wait_on_run synth_1
      reset_run impl_1
      set_property strategy Performance_Explore [get_runs impl_1]
      set_property STEPS.PLACE_DESIGN.TCL.PRE \
          [list [file join $script_dir disable_lut_drc.tcl]] [get_runs impl_1]
      # Run through route_design only, then apply post-route phys_opt before bitstream.
      # The ALU DSP48 forwarding path (Round 8/9) requires AggressiveExplore post-route
      # phys_opt to close at 100 MHz; the standard impl flow does not run it automatically.
      launch_runs impl_1 -to_step route_design
      wait_on_run impl_1
      open_run impl_1 -name impl_1
      phys_opt_design -directive AggressiveExplore
      set bit_wns [get_property SLACK [get_timing_paths -max_paths 1 -nworst 1 -setup]]
      puts "Post-route phys_opt WNS: $bit_wns ns"
      write_bitstream -force [file join $script_dir XCK70T.runs impl_1 fpga_top.bit]
    }
    sta {
      open_run impl_1
      report_timing_summary -warn_on_violation \
          -file [file join [file dirname $project_file] XCK70T.runs impl_1 timing_summary.rpt]
    }
    default {
      puts stderr "unsupported action: $action"
      close_project
      exit 2
    }
  }

  if {$action ne "sta"} {
    set synth_status [get_property STATUS [get_runs synth_1]]
    set impl_status  [get_property STATUS [get_runs impl_1]]
    puts "synth_1 status: $synth_status"
    puts "impl_1 status:  $impl_status"
  }

  if {$action eq "bit"} {
    set bit_file [file join [file dirname $project_file] XCK70T.runs impl_1 fpga_top.bit]
    puts "bitstream: $bit_file"
  }

  if {$action eq "sta"} {
    set rpt_file [file join [file dirname $project_file] XCK70T.runs impl_1 timing_summary.rpt]
    puts "timing report: $rpt_file"
  }

  close_project
}

run_target $project_file $action