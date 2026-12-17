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
# Reusable protocol core: UNIT_NAME (spi) is the directory, TOP_NAME/LIBRELANE_TOP
# is the synthesisable module (spi_master).
IP_NAME   := peripheral
UNIT_NAME := spi
TOP_NAME  := spi_master
LIBRELANE_TOP  := spi_master
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
# The core testbench lives in this unit only (added here, not in the shared
# spi_filelist.mk, so the apb_spi / axim_spi wrappers that include that filelist
# pull in the core RTL without dragging in spi_master_tb).
ALL_VERILOG_HVL_FILES += $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/spi_master_tb.sv) \
                         $(abspath $(THIS_MAKEFILE_DIRECTORY)/hvl/spi_nor_model.sv)
TOPS              := $(TOP_NAME)
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# Protocol core: real RTL plus a directed self-checking testbench
# (hvl/spi_master_tb.sv). `make verilator_all` runs the TB; `make synthesize_design`
# / `make librelane_synth` (inc/tools.mk) run synthesis. The core is also exercised
# through the apb_spi / axim_spi wrappers.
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
