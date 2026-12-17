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
export COMPARE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
export COMPARE_HDL_DIRECTORY := $(abspath $(COMPARE_DIRECTORY)/hdl)
export COMPARE_HVL_DIRECTORY := $(abspath $(COMPARE_DIRECTORY)/hvl)
export COMPARE_INC_DIRECTORY := $(abspath $(COMPARE_DIRECTORY)/inc)

COMPARE_MODELS := \
    Behavioral \
    DataFlow \
    Structural

COMPARE_TOPS := \
    compare
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(COMPARE_HVL_DIRECTORY)/c_model/compare.c
ALL_C_INCLUDE += \
    $(COMPARE_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(COMPARE_INC_DIRECTORY) \
    $(COMPARE_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
ALL_VERILOG_HDL_FILES += \
    $(COMPARE_HDL_DIRECTORY)/behavioral_compare.sv \
    $(COMPARE_HDL_DIRECTORY)/parallel_prefix_compare.sv \
    $(COMPARE_HDL_DIRECTORY)/subtraction_compare.sv \
    $(COMPARE_HDL_DIRECTORY)/compare.sv
#----------------------------------------------------------------------------------------
# Specify Verilog HVL Files (compile order matters: interface -> package -> testbench)
ALL_VERILOG_HVL_FILES += \
    $(COMPARE_HVL_DIRECTORY)/interface/src/compare_interface.sv \
    $(COMPARE_HVL_DIRECTORY)/compare_hdl_pkg.sv \
    $(COMPARE_HVL_DIRECTORY)/compare_tb.sv
