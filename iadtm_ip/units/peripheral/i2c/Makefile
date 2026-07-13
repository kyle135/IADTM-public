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
# Reusable protocol core: UNIT_NAME (i2c) is the directory; the filelist ships
# both i2c_master and i2c_slave. i2c_master is the synthesisable top used by the
# apb_i2c / axim_i2c wrappers.
IP_NAME   := peripheral
UNIT_NAME := i2c
TOP_NAME  := i2c_master
ORFS_TOP  := i2c_master
#------------------------------------------------------------------------------
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/$(IP_NAME)/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk)
#------------------------------------------------------------------------------
# HDL/HVL ingredients
TOPS              := $(TOP_NAME)
C_INCLUDE         := $(call uniq, $(ALL_C_INCLUDE))
C_FILES           := $(call uniq, $(ALL_C_FILES))
VERILOG_INCLUDE   := $(call uniq, $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES := $(call uniq, $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES := $(call uniq, $(ALL_VERILOG_HVL_FILES))

#------------------------------------------------------------------------------
# Recipes
#
# Protocol core with real RTL but no testbench of its own yet (it is exercised
# through the apb_i2c / axim_i2c wrappers). The synthesis flow
# (`make synthesize_design` / `make orfs_synth`, defined in inc/tools.mk) is the
# meaningful entry point here; the simulate flows need a <top>_tb and are wired
# up once this core grows its own HVL.
#------------------------------------------------------------------------------
clean:
	-rm -f .*.timestamp
	-rm -rf work
	-rm -f *.vcd
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir
	-rm -f *.so

.PHONY: clean synthesize_design orfs_synth
