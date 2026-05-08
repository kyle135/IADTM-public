# Disable the hard DRC error for LUT over-utilization.
# Synthesis reports "Final LUT count is typically lower after opt_design" —
# allow the placer to attempt packing before declaring failure.
set_param drc.disableLUTOverUtilError 1
