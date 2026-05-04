#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
SHELL                          := /bin/bash
WHOAMI                         := $(shell whoami)
HOST_TYPE                      := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
THIS_MAKEFILE                  := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY        := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY             := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                        := dsp
UNIT_NAME                      := dds
TOP_NAME                       := dds
TOPS                           := $(TOP_NAME)
# Global directives
GLS_ENABLE                     := 0
ENABLE_C_MODEL                 := 0
# Bring in all of our dependencies
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/dsp/$(UNIT_NAME)/inc/$(UNIT_NAME)_filelist.mk

#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
VERILOG_HDL_INCLUDE            := $(call uniq,$(ALL_VERILOG_HDL_INCLUDE))
VERILOG_HVL_INCLUDE            := $(call uniq,$(ALL_VERILOG_HVL_INCLUDE))

VERILOG_HDL_FILES              := $(call uniq,$(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES              := $(call uniq,$(ALL_VERILOG_HVL_FILES))

VHDL_HDL_FILES                 := $(call uniq,$(ALL_VDHL_HDL_FILES))
VHDL_HVL_FILES                 := $(call uniq,$(ALL_VHDL_HVL_FILES))

#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
clean: clean_global

xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

generate:
	-rm -rf log
	-mkdir log
	-rm -rf *.png
	-rm -rf *.html
	$(MAKE) xilinx_all

validate_tones:
	-rm -rf *.png
	python3 ./doc/ValidateWaves.py

.PHONY: clean xilinx_all generate validate_tones
