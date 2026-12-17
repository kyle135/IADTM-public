# Author: Kyle D. Gilsdorf
#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
SHELL     := /bin/bash
WHOAMI    := $(shell whoami)
HOST_TYPE := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
#------------------------------------------------------------------------------
# Design variables
IP_NAME   := peripheral
UNIT_NAME := tang_sdram
TOP_NAME  := tang_sdram
LIBRELANE_TOP  := tang_sdram
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
# The bench uses the GX150 board's behavioral SDRAM (protocol and timing checks). It is
# added here, not in the filelist, so a board that includes tang_sdram_filelist.mk gets
# only the RTL.
SDRAM_MODEL := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/hvl/sdram_model.sv)
ALL_VERILOG_HVL_FILES += \
	$(SDRAM_MODEL) \
	$(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/tang_sdram_tb.sv)
TOPS              := $(TOP_NAME)
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# Sipeed TANG SDRAM V1.1 wrapper over peripheral/sdram's sdram_512m16_controller.
# `make verilator_all` runs hvl/tang_sdram_tb.sv against sdram_model.
#------------------------------------------------------------------------------
clean:
	-rm -rf obj_dir_*
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so

verilator_all: .verilator.simulate.timestamp

.PHONY: clean verilator_all synthesize_design
