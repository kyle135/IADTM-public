
#---------------------------------------------------------------------------------------
# Licensing:       Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#                  SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:         It's All Digital To Me
# Author:          Kyle D. Gilsdorf
# Design Name:     apb
# Unit Name:       apb_bist_sequencer
# XXX_VERILOG_HDL_FILES: These are files that are required for synthesis and simulation
# XXX_VERILOG_HVL_FILES: These are files that are required for simulation only
# XXX_VERILOG_SYN_FILES: These are files that are required for synthesis only
#----------------------------------------------------------------------------------------
# Locate our damn selves.
#----------------------------------------------------------------------------------------
CURRENT_MAKEFILE                  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY                := $(dir $(CURRENT_MAKEFILE))
APB_BIST_SEQUENCER_DIRECTORY      := $(abspath $(MAKEFILE_DIRECTORY)/..)
APB_BIST_SEQUENCER_HDL_DIRECTORY  := $(abspath $(APB_BIST_SEQUENCER_DIRECTORY)/hdl)
APB_BIST_SEQUENCER_HVL_DIRECTORY  := $(abspath $(APB_BIST_SEQUENCER_DIRECTORY)/hvl)
APB_BIST_SEQUENCER_INCLUDE        := $(abspath $(APB_BIST_SEQUENCER_DIRECTORY)/inc)

#----------------------------------------------------------------------------------------
# Specify Verilog Include Directories
ALL_VERILOG_INCLUDE += $(APB_BIST_SEQUENCER_INCLUDE)

#----------------------------------------------------------------------------------------
# Specify Verilog HDL Files
ALL_VERILOG_HDL_FILES += \
	$(APB_BIST_SEQUENCER_HDL_DIRECTORY)/apb_bist_sequencer.sv

ALL_VERILOG_HVL_FILES += \
	$(APB_BIST_SEQUENCER_HVL_DIRECTORY)/apb_bist_sequencer_tb.sv
