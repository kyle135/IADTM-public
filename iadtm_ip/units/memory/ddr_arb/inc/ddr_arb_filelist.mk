# Author: Kyle D. Gilsdorf
# Reusable file list for the MIG-style DDR arbiter.
CURRENT_MAKEFILE        := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
MAKEFILE_DIRECTORY      := $(dir $(CURRENT_MAKEFILE))
DDR_ARB_ROOT            := $(abspath $(MAKEFILE_DIRECTORY)/..)
DDR_ARB_HDL_DIRECTORY   := $(DDR_ARB_ROOT)/hdl
DDR_ARB_HVL_DIRECTORY   := $(DDR_ARB_ROOT)/hvl

ALL_VERILOG_INCLUDE     += $(DDR_ARB_ROOT)/inc
ALL_VERILOG_HDL_FILES   += $(DDR_ARB_HDL_DIRECTORY)/ddr_arb.sv
ALL_VERILOG_HVL_FILES   += $(DDR_ARB_HVL_DIRECTORY)/ddr_arb_tb.sv
