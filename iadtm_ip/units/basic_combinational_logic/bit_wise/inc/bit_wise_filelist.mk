# Author: Kyle D. Gilsdorf
#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export BIT_WISE_INC_CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export BIT_WISE_INC_MAKEFILE_DIRECTORY := $(dir $(BIT_WISE_INC_CURRENT_MAKEFILE))
export BIT_WISE_DIRECTORY              := $(abspath $(BIT_WISE_INC_MAKEFILE_DIRECTORY)/..)
export BIT_WISE_HDL_DIRECTORY          := $(abspath $(BIT_WISE_INC_MAKEFILE_DIRECTORY)/../hdl)
export BIT_WISE_HVL_DIRECTORY          := $(abspath $(BIT_WISE_INC_MAKEFILE_DIRECTORY)/../hvl)

export BIT_WISE_MODELING               := \
    Behavioral \
    DataFlow \
    Structural

export BIT_WISE_TOPS                   := \
    BitWise

ALL_VERILOG_INCLUDE += \
    $(BIT_WISE_DIRECTORY) \
    $(BIT_WISE_HVL_DIRECTORY)/sequence_items/src \
    $(BIT_WISE_HVL_DIRECTORY)/config/src \
    $(BIT_WISE_HVL_DIRECTORY)/sequence/src \
    $(BIT_WISE_HVL_DIRECTORY)/sequencer/src \
    $(BIT_WISE_HVL_DIRECTORY)/monitor/src \
    $(BIT_WISE_HVL_DIRECTORY)/driver/src \
    $(BIT_WISE_HVL_DIRECTORY)/predictor/src \
    $(BIT_WISE_HVL_DIRECTORY)/agent/src \
    $(BIT_WISE_HVL_DIRECTORY)/score_board/src \
    $(BIT_WISE_HVL_DIRECTORY)/environment/src \
    $(BIT_WISE_HVL_DIRECTORY)/test/src

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_and.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_nand.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_nor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_not.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_or.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_shift_right.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_xnor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_xnor_shifted.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_xor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/behavioral_bit_wise_xor_shifted.sv \
    $(BIT_WISE_HDL_DIRECTORY)/bit_wise_and.sv \
    $(BIT_WISE_HDL_DIRECTORY)/bit_wise_nand.sv \
    $(BIT_WISE_HDL_DIRECTORY)/bit_wise_shift_mux.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_and.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_nand.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_nor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_not.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_or.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_shift_left.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_shift_right.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_xnor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/data_flow_bit_wise_xor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_and.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_nand.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_nor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_not.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_or.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_shift_left.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_shift_right.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_xnor.sv \
    $(BIT_WISE_HDL_DIRECTORY)/structural_bit_wise_xor.sv

#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
    $(BIT_WISE_HVL_DIRECTORY)/interface/src/bit_wise_interface.sv \
    $(BIT_WISE_HVL_DIRECTORY)/bit_wise_hvl_pkg.sv \
    $(BIT_WISE_HVL_DIRECTORY)/bit_wise_tb.sv \
    $(BIT_WISE_HVL_DIRECTORY)/bit_wise_shift_mux_tb.sv
