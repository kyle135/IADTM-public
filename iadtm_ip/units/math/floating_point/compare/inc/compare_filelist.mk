#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_compare sub-unit.
#               This sub-unit has no standalone testbench; it is verified
#               through the top-level floating_point testbench.
#------------------------------------------------------------------------------
export CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
export FP_COMPARE_DIRECTORY          := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FP_COMPARE_HDL_DIRECTORY      := $(abspath $(FP_COMPARE_DIRECTORY)/hdl)
export FP_COMPARE_INC_DIRECTORY      := $(abspath $(FP_COMPARE_DIRECTORY)/inc)

FP_COMPARE_TOPS := floating_point_compare

#------------------------------------------------------------------------------
# Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FP_COMPARE_INC_DIRECTORY)
#------------------------------------------------------------------------------
# HDL Files
ALL_VERILOG_HDL_FILES += \
    $(FP_COMPARE_HDL_DIRECTORY)/floating_point_compare.sv
