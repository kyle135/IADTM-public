#------------------------------------------------------------------------------
# Define System Variables
#------------------------------------------------------------------------------
export SHELL                   := /bin/bash
export WHOAMI                  := $(shell whoami)
export HOST_TYPE               := $(shell arch)
#------------------------------------------------------------------------------
# Find our top-level paths
#------------------------------------------------------------------------------
export THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
export THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
export IADTM_IP_DIRECTORY      := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IP_NAME                        := DSP
UNIT_NAME                      := DDS
TOP_NAME                       := DDS
TOPS                           := $(top_name)
export WORK_DIRECTORY          := $(IADTM_IP_DIRECTORY)/units/DSP/DDS
# What is it we are testing/building?
export unit_name               := DDS
export top_name                := DDS
# Global directives
GLS_ENABLE                     := 0
ENABLE_C_MODEL                 := 0
# Bring in all of our dependencies
include $(IADTM_IP_DIRECTORY)/inc/tools.mk
include $(IADTM_IP_DIRECTORY)/units/DSP/$(unit_name)/inc/$(unit_name)_filelist.mk

#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
export VERILOG_HDL_INCLUDE     := $(call uniq,$(ALL_VERILOG_HDL_INCLUDE))
export VERILOG_HVL_INCLUDE     := $(call uniq,$(ALL_VERILOG_HVL_INCLUDE))

export VERILOG_HDL_FILES       := $(call uniq,$(ALL_VERILOG_HDL_FILES))
export VERILOG_HVL_FILES       := $(call uniq,$(ALL_VERILOG_HVL_FILES))

export VHDL_HDL_FILES          := $(call uniq,$(ALL_VDHL_HDL_FILES))
export VHDL_HVL_FILES          := $(call uniq,$(ALL_VHDL_HVL_FILES))

#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
clean: clean_global

xilinx_all: .xilinx.simulate.timestamp

generate:
	-rm -rf log
	-mkdir log
	-rm -rf *.png
	-rm -rf *.html
	$(MAKE) xilinx_all

validate_tones:
	-rm -rf *.png
	python3 ./doc/ValidateWaves.py
