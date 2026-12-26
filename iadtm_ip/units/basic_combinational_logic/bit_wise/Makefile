#------------------------------------------------------------------------------
# Licensing:     Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
#                SPDX-License-Identifier: CERN-OHL-P-2.0
# Company:       It's All Digital To Me
# Author:        Kyle D. Gilsdorf
# Module Name:   Bitwise Makefile
# Description:   Makefile for simulation, synthesis, and verification of bitwise operators
#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                 := basic_combinational_logic
UNIT_NAME               := bit_wise
TOP_NAME                := bit_wise
LIBRELANE_TOP           := bit_wise_shift_mux
LIBRELANE_DIE_AREA      := 0 0 100 100
FPGA_SYNTH_TOP          := bit_wise_and bit_wise_nand behavioral_bit_wise_nor \
    behavioral_bit_wise_not behavioral_bit_wise_or \
    behavioral_bit_wise_shift_right behavioral_bit_wise_xnor \
    behavioral_bit_wise_xnor_shifted behavioral_bit_wise_xor \
    behavioral_bit_wise_xor_shifted data_flow_bit_wise_nor \
    data_flow_bit_wise_not data_flow_bit_wise_or \
    data_flow_bit_wise_shift_left data_flow_bit_wise_shift_right \
    data_flow_bit_wise_xnor data_flow_bit_wise_xor structural_bit_wise_nor \
    structural_bit_wise_not structural_bit_wise_or \
    structural_bit_wise_shift_left structural_bit_wise_shift_right \
    structural_bit_wise_xnor structural_bit_wise_xor
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/bit_wise_filelist.mk

VERILOG_INCLUDE         := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(call uniq, $(ALL_VERILOG_HVL_FILES))
WIDTH                   := 32
TOPS                    := bit_wise_shift_mux

#------------------------------------------------------------------------------
# Recipes
#------------------------------------------------------------------------------
# Clean build artifacts and simulation outputs
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so
	-rm -f transcript
	-rm -f modelsim.ini

# Simulate with Questa or Xilinx tools
questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize design (requires clean build)
.PHONY: clean questa_all xilinx_all synthesize_design
