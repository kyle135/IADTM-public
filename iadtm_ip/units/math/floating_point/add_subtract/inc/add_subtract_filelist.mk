#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_add_subtract sub-unit.
#               This sub-unit has no standalone testbench; it is verified
#               through the top-level floating_point testbench.
#------------------------------------------------------------------------------
export CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
export FP_ADD_SUB_DIRECTORY          := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FP_ADD_SUB_HDL_DIRECTORY      := $(abspath $(FP_ADD_SUB_DIRECTORY)/hdl)
export FP_ADD_SUB_HVL_DIRECTORY      := $(abspath $(FP_ADD_SUB_DIRECTORY)/hvl)
export FP_ADD_SUB_INC_DIRECTORY      := $(abspath $(FP_ADD_SUB_DIRECTORY)/inc)

FP_ADD_SUB_TOPS := floating_point_add_subtract

#------------------------------------------------------------------------------
# Cross-unit dependencies. floating_point_add_subtract instantiates
# fixed_point_compare and fixed_point_add_subtract; pull in fixed_point's
# umbrella filelist so those cells exist in the work library.
include $(IADTM_IP_DIRECTORY)/units/math/fixed_point/inc/fixed_point_filelist.mk

#------------------------------------------------------------------------------
# Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FP_ADD_SUB_INC_DIRECTORY)
# The bench includes its reference vectors (tools/gen_fp_vectors.py, BUG-066)
ALL_VERILOG_INCLUDE += $(FP_ADD_SUB_HVL_DIRECTORY)
#------------------------------------------------------------------------------
# HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
    $(FP_ADD_SUB_HDL_DIRECTORY)/floating_point_add_subtract.sv
#------------------------------------------------------------------------------
# HVL Files
ALL_VERILOG_HVL_FILES += \
    $(FP_ADD_SUB_HVL_DIRECTORY)/floating_point_add_subtract_tb.sv
