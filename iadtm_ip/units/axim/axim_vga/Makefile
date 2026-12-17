# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Ingredients
#----------------------------------------------------------------------------------------
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
#----------------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#----------------------------------------------------------------------------------------
# Design variables
IP_NAME    := axim
UNIT_NAME  := axim_vga
TOP_NAME   := axim_vga
# The 640x480 framebuffer and its readback copy need 600 RAMB36 at the
# defaults, and Vivado checks block RAM capacity during synthesis: the
# xc7a35t has 50. The xcu50 is the smallest installed part with enough.
XILINX_SYNTH_PART := xcu50-fsvh2104-2-e
#----------------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/axim_vga_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS              := $(TOP_NAME)
VERILOG_INCLUDE   := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(sort $(ALL_VERILOG_HVL_FILES))
#----------------------------------------------------------------------------------------
# Recipes
clean:
	-rm -rf obj_dir_*
	-rm -f $(TOP_NAME)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.timestamp

verilator_all: .verilator.simulate.timestamp
xilinx_all:   .xilinx.simulate.timestamp
questa_all:   .questa.simulate.timestamp

.PHONY: clean verilator_all xilinx_all questa_all
