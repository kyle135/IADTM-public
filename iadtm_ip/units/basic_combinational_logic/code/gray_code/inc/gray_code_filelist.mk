# Author: Kyle D. Gilsdorf
#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export GRAY_CODE_INC_CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export GRAY_CODE_INC_MAKEFILE_DIRECTORY := $(dir $(GRAY_CODE_INC_CURRENT_MAKEFILE))
export GRAY_CODE_DIRECTORY              := $(abspath $(GRAY_CODE_INC_MAKEFILE_DIRECTORY)/..)
export GRAY_CODE_HDL_DIRECTORY          := $(abspath $(GRAY_CODE_INC_MAKEFILE_DIRECTORY)/../hdl)
export GRAY_CODE_HVL_DIRECTORY          := $(abspath $(GRAY_CODE_INC_MAKEFILE_DIRECTORY)/../hvl)

ALL_VERILOG_INCLUDE += \
    $(GRAY_CODE_DIRECTORY) \
    $(GRAY_CODE_HVL_DIRECTORY)

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
    $(GRAY_CODE_HDL_DIRECTORY)/gray_code_decode.sv \
    $(GRAY_CODE_HDL_DIRECTORY)/gray_code_encode.sv

#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
    $(GRAY_CODE_HVL_DIRECTORY)/gray_code_tb.sv
