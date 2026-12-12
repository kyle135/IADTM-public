#------------------------------------------------------------------------------
# Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#               SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:      It's All Digital To Me
# Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
# Description:  File list for the floating_point_divide sub-unit.
#               Its bench (hvl/floating_point_divide_tb.sv) runs here with
#               make verilator_all; floating_point's bench covers it too.
#------------------------------------------------------------------------------
export CURRENT_MAKEFILE              := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY            := $(dir $(CURRENT_MAKEFILE))
export FP_DIVIDE_DIRECTORY           := $(abspath $(MAKEFILE_DIRECTORY)/..)
export FP_DIVIDE_HDL_DIRECTORY       := $(abspath $(FP_DIVIDE_DIRECTORY)/hdl)
export FP_DIVIDE_HVL_DIRECTORY       := $(abspath $(FP_DIVIDE_DIRECTORY)/hvl)
export FP_DIVIDE_INC_DIRECTORY       := $(abspath $(FP_DIVIDE_DIRECTORY)/inc)

FP_DIVIDE_TOPS := floating_point_divide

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
