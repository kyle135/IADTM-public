# Author: Kyle D. Gilsdorf
#----------------------------------------------------------------------------------------
# Ingredients
#----------------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY        := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../..)
IADTM_VIP_DIRECTORY       := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
# Design variables
IP_NAME                 := axim
UNIT_NAME               := axim_to_axil
TOP_NAME                := axim_to_axil
# The bench is plain SystemVerilog (no UVM)
VERILATOR_USE_UVM       := 0
# Include dependencies
# Mapped for area this unit is smaller and also faster at the slow corner than with the default
# DELAY 1 (HW-041). \u0020 is a JSON space, as Make splits this list at spaces.
LIBRELANE_CONFIG_OVERRIDES := 'SYNTH_STRATEGY="AREA\u00200"'
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/axim/axim_to_axil/inc/axim_to_axil_filelist.mk)
-include $(abspath $(IADTM_VIP_DIRECTORY)/units/axim/axim_to_axil/inc/axim_to_axil_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
TOPS                    := $(TOP_NAME)
VERILOG_INCLUDE         := $(sort $(ALL_VERILOG_INCLUDE))
VERILOG_HDL_FILES       := $(sort $(ALL_VERILOG_HDL_FILES))
VERILOG_HVL_FILES       := $(sort $(ALL_VERILOG_HVL_FILES))
#----------------------------------------------------------------------------------------
# Test Parameters
#----------------------------------------------------------------------------------------

#----------------------------------------------------------------------------------------
# Recipes
#----------------------------------------------------------------------------------------
# Clean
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

# Simulate
verilator_all: .verilator.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp
questa_all: .questa.simulate.timestamp

# Synthesize
.PHONY: clean verilator_all xilinx_all synthesize_design
