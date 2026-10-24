#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL := /bin/bash
WHOAMI := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)

IP_NAME := axim
UNIT_NAME := axim_uart
TOP_NAME := axim_uart
# axim_uart_tb uses neither UVM nor DPI, and hvl/c_model/uart.c is a placeholder
# that stops the build with #error, so the Verilator build links neither.
VERILATOR_USE_UVM    := 0
VERILATOR_EXTRA_SRCS :=

#------------------------------------------------------------------------------
# Include necessary files
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

#------------------------------------------------------------------------------
TOPS               := $(TOP_NAME)
C_FILES            := $(sort $(ALL_C_FILES))
VERILOG_INCLUDE    := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES  := $(sort $(ALL_VERILOG_HDL_FILES))
# axim_uart_tb drives the DUT with its own tasks; the shared AXI master BFM is not used
# (and does not compile under Icarus).
VERILOG_HVL_FILES  := $(filter-out %/axim_master_bfm.sv,$(sort $(ALL_VERILOG_HVL_FILES)))

clean:
	-rm -f *.vcd
	-rm -f *.fst
	-rm -f *.wdb
	-rm -f *.pn
	-rm -f .*.timestamp
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.jou
	-rm -f modelsim.ini
	-rm -rf xsim.dir
	-rm -rf obj_dir_*


questa_all: .questa.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
iverilog_all: .iverilog.simulate.timestamp
verilator_all: .verilator.simulate.timestamp

.PHONY: clean questa_all xilinx_all iverilog_all verilator_all
