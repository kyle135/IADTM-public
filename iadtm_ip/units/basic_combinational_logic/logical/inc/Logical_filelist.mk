#########################################################################################
# XXX_VERILOG_RTL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_SIM_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#########################################################################################
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
export LOGICAL_INC_CURRENT_MAKEFILE   := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export LOGICAL_INC_MAKEFILE_DIRECTORY := $(dir $(LOGICAL_INC_CURRENT_MAKEFILE))
export LOGICAL_DIRECTORY              := $(abspath $(LOGICAL_INC_MAKEFILE_DIRECTORY)/..)
export LOGICAL_HDL_DIRECTORY          := $(abspath $(LOGICAL_INC_MAKEFILE_DIRECTORY)/../hdl)
export LOGICAL_HVL_DIRECTORY          := $(abspath $(LOGICAL_INC_MAKEFILE_DIRECTORY)/../hvl)

export LOGICAL_MODELING               := \
    Behavioral \
    DataFlow \
    Structural

export LOGICAL_TOPS                   := \
    Logical

ALL_VERILOG_INCLUDE += \
    $(LOGICAL_DIRECTORY) \
    $(LOGICAL_HVL_DIRECTORY)/SequenceItems/src \
    $(LOGICAL_HVL_DIRECTORY)/Config/src \
    $(LOGICAL_HVL_DIRECTORY)/Sequence/src \
    $(LOGICAL_HVL_DIRECTORY)/Sequencer/src \
    $(LOGICAL_HVL_DIRECTORY)/Monitor/src \
    $(LOGICAL_HVL_DIRECTORY)/Driver/src \
    $(LOGICAL_HVL_DIRECTORY)/Predictor/src \
    $(LOGICAL_HVL_DIRECTORY)/Agent/src \
    $(LOGICAL_HVL_DIRECTORY)/ScoreBoard/src \
    $(LOGICAL_HVL_DIRECTORY)/Environment/src \
    $(LOGICAL_HVL_DIRECTORY)/Test/src

#----------------------------------------------------------------------------------------
# Specify Verilog RTL Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HDL_FILES += \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_and.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_eq.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_gt.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_gteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_lt.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_lteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_neq.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_not.sv \
    $(LOGICAL_HDL_DIRECTORY)/behavioral_logical_or.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_and.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_eq.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_gt.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_gteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_lt.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_lteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_neq.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_not.sv \
    $(LOGICAL_HDL_DIRECTORY)/data_flow_logical_or.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_and.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_eq.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_gt.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_gteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_lt.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_lteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_neq.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_not.sv \
    $(LOGICAL_HDL_DIRECTORY)/logical_or.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_and.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_eq.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_gt.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_gteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_lt.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_lteq.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_neq.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_not.sv \
    $(LOGICAL_HDL_DIRECTORY)/structural_logical_or.sv
#----------------------------------------------------------------------------------------
# Specify Verilog Simulation Files
#----------------------------------------------------------------------------------------
ALL_VERILOG_HVL_FILES += \
    $(LOGICAL_HVL_DIRECTORY)/Interface/src/logical_interface.sv \
    $(LOGICAL_HVL_DIRECTORY)/logical_hvl_pkg.sv \
    $(LOGICAL_HVL_DIRECTORY)/logical_tb.sv
