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
export IP_DIRECTORY            := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../..)
export WORK_DIRECTORY          := $(IP_DIRECTORY)/units/DDS
# What is it we are testing/building?
export unit_name               := DDS
export top_name                := DDS
# Global directives
GLS_ENABLE                     := 0
ENABLE_C_MODEL                 := 0
# Bring in all of our dependencies
include $(IP_DIRECTORY)/inc/Tools.mk
include $(IP_DIRECTORY)/units/$(unit_name)/inc/$(unit_name)_filelist.mk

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

aldec_all: aldec_command_line_simulation

xilinx_all: xilinx_command_line_simulation

generate:
	-rm -rf log
	-mkdir log
	-rm -rf *.png
	-rm -rf *.html
	make aldec_fast_command_line_simulation

validate_tones:
	-rm -rf *.png
	python3 ./doc/ValidateWaves.py
