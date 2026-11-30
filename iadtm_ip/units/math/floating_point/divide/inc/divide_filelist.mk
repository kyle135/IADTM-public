#------------------------------------------------------------------------------
# Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
#               under Creative Commons Attribution 4.0 International.
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_divide sub-unit.
#               This sub-unit has no standalone testbench; it is verified
#               through the top-level floating_point testbench.
#------------------------------------------------------------------------------
export CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
export FP_DIVIDE_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FP_DIVIDE_HDL_DIRECTORY       := $(abspath $(FP_DIVIDE_DIRECTORY)/hdl)
export FP_DIVIDE_HVL_DIRECTORY       := $(abspath $(FP_DIVIDE_DIRECTORY)/hvl)
export FP_DIVIDE_INC_DIRECTORY       := $(abspath $(FP_DIVIDE_DIRECTORY)/inc)

FP_DIVIDE_TOPS := floating_point_divide

#------------------------------------------------------------------------------
# Cross-unit dependencies. floating_point_divide instantiates
# fixed_point_add_subtract; pull in fixed_point's umbrella filelist.
include $(IADTM_IP_DIRECTORY)/units/math/fixed_point/inc/fixed_point_filelist.mk

#------------------------------------------------------------------------------
# Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FP_DIVIDE_INC_DIRECTORY)
# The bench includes its reference vectors (tools/gen_fp_vectors.py, BUG-066)
ALL_VERILOG_INCLUDE += $(FP_DIVIDE_HVL_DIRECTORY)
#------------------------------------------------------------------------------
# HDL Files
ALL_VERILOG_HDL_FILES += \
    $(FP_DIVIDE_HDL_DIRECTORY)/floating_point_divide.sv
#------------------------------------------------------------------------------
# HVL Files
ALL_VERILOG_HVL_FILES += \
    $(FP_DIVIDE_HVL_DIRECTORY)/floating_point_divide_tb.sv
