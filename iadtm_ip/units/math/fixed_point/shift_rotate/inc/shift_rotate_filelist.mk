# Author: Kyle D. Gilsdorf
#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY:= $(dir $(CURRENT_MAKEFILE))
SHIFTROTATE_DIRECTORY := $(abspath $(MAKEFILE_DIRECTORY)/..)
SHIFTROTATE_HDL_DIRECTORY := $(abspath $(SHIFTROTATE_DIRECTORY)/hdl)
SHIFTROTATE_HVL_DIRECTORY := $(abspath $(SHIFTROTATE_DIRECTORY)/hvl)
SHIFTROTATE_INC_DIRECTORY := $(abspath $(SHIFTROTATE_DIRECTORY)/inc)

SHIFTROTATE_MODELS := \
    Behavioral \
    DataFlow \
    Structural

SHIFTROTATE_TOPS := \
    shift_rotate_tb

#----------------------------------------------------------------------------------------
# Specific C-Model (DPI) Includes
ALL_C_INCLUDE += $(SHIFTROTATE_HVL_DIRECTORY)/c_model
#----------------------------------------------------------------------------------------
# Specify all C-Model (DPI) files
ALL_C_FILES += \
    $(SHIFTROTATE_HVL_DIRECTORY)/c_model/shift_rotate.c
#----------------------------------------------------------------------------------------
#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += \
    $(SHIFTROTATE_DIRECTORY) \
    $(SHIFTROTATE_INC_DIRECTORY)
#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
# This unit's HDL imports math_common_pkg::clog2.
ALL_VERILOG_HDL_FILES += $(IADTM_IP_DIRECTORY)/units/math/hdl/math_common_pkg.sv
ALL_VERILOG_HDL_FILES += \
    $(SHIFTROTATE_HDL_DIRECTORY)/shift_rotate.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
	$(SHIFTROTATE_HVL_DIRECTORY)/interface/src/shift_rotate_interface.sv \
	$(SHIFTROTATE_HVL_DIRECTORY)/shift_rotate_hdl_pkg.sv \
	$(SHIFTROTATE_HVL_DIRECTORY)/shift_rotate_tb.sv
