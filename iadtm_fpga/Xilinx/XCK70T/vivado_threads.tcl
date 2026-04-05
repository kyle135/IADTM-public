proc iadtm_detect_host_threads {} {
  foreach command {{nproc} {getconf _NPROCESSORS_ONLN}} {
    if {![catch {exec {*}$command} result]} {
      set value [string trim $result]
      if {[string is integer -strict $value] && $value > 0} {
        return $value
      }
    }
  }

  return 1
}

proc iadtm_effective_vivado_threads {host_threads} {
  set vivado_max_threads 32

  if {$host_threads < 1} {
    return 1
  }

  if {$host_threads > $vivado_max_threads} {
    return $vivado_max_threads
  }

  return $host_threads
}

set iadtm_host_threads [iadtm_detect_host_threads]
set iadtm_vivado_threads [iadtm_effective_vivado_threads $iadtm_host_threads]
set iadtm_chipscope_jobs [expr {($iadtm_vivado_threads + 1) / 2}]

set_param general.maxThreads $iadtm_vivado_threads
set_param runs.launchOptions [format { -jobs %d } $iadtm_vivado_threads]
set_param chipscope.maxJobs $iadtm_chipscope_jobs

puts [format {IADTM thread configuration: hostThreads=%d general.maxThreads=%d runs.launchOptions=-jobs %d chipscope.maxJobs=%d} \
  $iadtm_host_threads $iadtm_vivado_threads $iadtm_vivado_threads $iadtm_chipscope_jobs]