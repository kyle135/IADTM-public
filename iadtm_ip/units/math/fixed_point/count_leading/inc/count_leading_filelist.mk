# Author: Kyle D. Gilsdorf
#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export MAKEFILE_DIRECTORY:= $(dir $(CURRENT_MAKEFILE))
export COUNTLEADING_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
export COUNTLEADING_HDL_DIRECTORY := $(abspath $(COUNTLEADING_DIRECTORY)/hdl)
export COUNTLEADING_HVL_DIRECTORY := $(abspath $(COUNTLEADING_DIRECTORY)/hvl)
export COUNTLEADING_INC_DIRECTORY := $(abspath $(COUNTLEADING_DIRECTORY)/inc)

COUNTLEADING_TOPS := \
    count_leading

#----------------------------------------------------------------------------------------
# Include submodules

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(COUNTLEADING_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(COUNTLEADING_HVL_DIRECTORY)/c_model/count_leading.c
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(COUNTLEADING_INC_DIRECTORY) \
    $(COUNTLEADING_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
    $(COUNTLEADING_HDL_DIRECTORY)/count_leading_ones.sv \
    $(COUNTLEADING_HDL_DIRECTORY)/count_leading_zeros.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
    $(COUNTLEADING_HVL_DIRECTORY)/interface/src/count_leading_interface.sv \
    $(COUNTLEADING_HVL_DIRECTORY)/count_leading_hdl_pkg.sv \
    $(COUNTLEADING_HVL_DIRECTORY)/count_leading_zeros_tb.sv
#----------------------------------------------------------------------------------------
