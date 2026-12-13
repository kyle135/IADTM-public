#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_compare sub-unit.
#               Its bench (hvl/floating_point_compare_tb.sv) runs here with
#               make verilator_all; floating_point's bench covers it too.
#------------------------------------------------------------------------------
export CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
export FP_COMPARE_DIRECTORY          := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FP_COMPARE_HDL_DIRECTORY      := $(abspath $(FP_COMPARE_DIRECTORY)/hdl)
export FP_COMPARE_HVL_DIRECTORY      := $(abspath $(FP_COMPARE_DIRECTORY)/hvl)
export FP_COMPARE_INC_DIRECTORY      := $(abspath $(FP_COMPARE_DIRECTORY)/inc)

FP_COMPARE_TOPS := floating_point_compare

#------------------------------------------------------------------------------
# Cross-unit dependencies. floating_point_compare instantiates
# fixed_point_compare; pull in fixed_point's umbrella filelist.
include $(IADTM_IP_DIRECTORY)/units/math/fixed_point/inc/fixed_point_filelist.mk

#------------------------------------------------------------------------------
# Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FP_COMPARE_INC_DIRECTORY)
#------------------------------------------------------------------------------
# HDL Files
ALL_VERILOG_HDL_FILES += \
    $(FP_COMPARE_HDL_DIRECTORY)/floating_point_compare.sv
#------------------------------------------------------------------------------
# HVL Files
ALL_VERILOG_HVL_FILES += \
    $(FP_COMPARE_HVL_DIRECTORY)/floating_point_compare_tb.sv
