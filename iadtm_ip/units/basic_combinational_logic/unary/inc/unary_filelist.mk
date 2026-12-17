# Author: Kyle D. Gilsdorf
#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export UNARY_INC_CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export UNARY_INC_MAKEFILE_DIRECTORY := $(dir $(UNARY_INC_CURRENT_MAKEFILE))
export UNARY_DIRECTORY              := $(abspath $(UNARY_INC_MAKEFILE_DIRECTORY)/..)
export UNARY_HDL_DIRECTORY          := $(abspath $(UNARY_INC_MAKEFILE_DIRECTORY)/../hdl)
export UNARY_HVL_DIRECTORY          := $(abspath $(UNARY_INC_MAKEFILE_DIRECTORY)/../hvl)

export UNARY_MODELING               := \
    DataFlow \
    Structural \
    Behavioral

export UNARY_TOPS                   := \
    unary

ALL_VERILOG_INCLUDE += \
    $(UNARY_DIRECTORY) \
    $(UNARY_HVL_DIRECTORY) \
    $(UNARY_HVL_DIRECTORY)/interface/src \
    $(UNARY_HVL_DIRECTORY)/sequence_items/src \
    $(UNARY_HVL_DIRECTORY)/config/src \
    $(UNARY_HVL_DIRECTORY)/sequence/src \
    $(UNARY_HVL_DIRECTORY)/sequencer/src \
    $(UNARY_HVL_DIRECTORY)/monitor/src \
    $(UNARY_HVL_DIRECTORY)/driver/src \
    $(UNARY_HVL_DIRECTORY)/agent/src \
    $(UNARY_HVL_DIRECTORY)/score_board/src \
    $(UNARY_HVL_DIRECTORY)/environment/src \
    $(UNARY_HVL_DIRECTORY)/test/src

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
# • &  ~&  |  ~|  ^  ~^  ^~
ALL_VERILOG_HDL_FILES += \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_and.sv \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_nand.sv \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_nor.sv \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_nxor.sv \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_or.sv \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_xnor.sv \
    $(UNARY_HDL_DIRECTORY)/behavioral_unary_xor.sv

#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
    $(UNARY_HVL_DIRECTORY)/interface/src/unary_interface.sv \
    $(UNARY_HVL_DIRECTORY)/unary_hvl_pkg.sv \
    $(UNARY_HVL_DIRECTORY)/unary_tb.sv

