#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_multiply sub-unit.
#               Its bench (hvl/floating_point_multiply_tb.sv) runs here with
#               make verilator_all; floating_point's bench covers it too.
#------------------------------------------------------------------------------
export CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
export FP_MULTIPLY_DIRECTORY         := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FP_MULTIPLY_HDL_DIRECTORY     := $(abspath $(FP_MULTIPLY_DIRECTORY)/hdl)
export FP_MULTIPLY_HVL_DIRECTORY     := $(abspath $(FP_MULTIPLY_DIRECTORY)/hvl)
export FP_MULTIPLY_INC_DIRECTORY     := $(abspath $(FP_MULTIPLY_DIRECTORY)/inc)

FP_MULTIPLY_TOPS := floating_point_multiply

#------------------------------------------------------------------------------
# Cross-unit dependencies. floating_point_multiply instantiates
# fixed_point_add_subtract; pull in fixed_point's umbrella filelist.
include $(IADTM_IP_DIRECTORY)/units/math/fixed_point/inc/fixed_point_filelist.mk

#------------------------------------------------------------------------------
# Verilog Include Directories
ALL_VERILOG_INCLUDE += $(FP_MULTIPLY_INC_DIRECTORY)
# The bench includes its reference vectors (tools/gen_fp_vectors.py, BUG-066)
ALL_VERILOG_INCLUDE += $(FP_MULTIPLY_HVL_DIRECTORY)
#------------------------------------------------------------------------------
# HDL Files
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
    $(FP_MULTIPLY_HDL_DIRECTORY)/floating_point_multiply.sv
#------------------------------------------------------------------------------
# HVL Files
ALL_VERILOG_HVL_FILES += \
    $(FP_MULTIPLY_HVL_DIRECTORY)/floating_point_multiply_tb.sv
