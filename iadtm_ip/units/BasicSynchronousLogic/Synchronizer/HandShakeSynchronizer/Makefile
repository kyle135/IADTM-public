#------------------------------------------------------------------------------
# Ingredients
#------------------------------------------------------------------------------
# Define System Variables
SHELL                   := /bin/bash
WHOAMI                  := $(shell whoami)
HOST_TYPE               := $(shell arch)
# Find our top-level paths
THIS_MAKEFILE           := $(word $(words $(MAKEFILE_LIST)),$(MAKEFILE_LIST))
THIS_MAKEFILE_DIRECTORY := $(dir $(THIS_MAKEFILE))
IADTM_IP_DIRECTORY            := $(abspath $(THIS_MAKEFILE_DIRECTORY)/../../../..)
IADTM_VIP_DIRECTORY           := $(abspath $(IADTM_IP_DIRECTORY)/../iadtm_vip)
# Design variables
export unit_name        := HandShakeSynchronizer
export top_name         := HandShakeSynchronizer
IP_NAME                 := BasicSynchronousLogic
UNIT_NAME               := HandShakeSynchronizer
TOP_NAME                := HandShakeSynchronizer
# Include dependencies
include $(abspath $(IADTM_IP_DIRECTORY)/inc/tools.mk)
include $(abspath $(IADTM_IP_DIRECTORY)/units/BasicSynchronousLogic/Synchronizer/$(top_name)/inc/$(top_name)_filelist.mk)
-include $(abspath $(IADTM_VIP_DIRECTORY)/units/BasicSynchronousLogic/Synchronizer/$(top_name)/inc/$(top_name)_filelist.mk)
#----------------------------------------------------------------------------------------
# HDL/HVL ingredients
#----------------------------------------------------------------------------------------
TOPS                    := $(top_name)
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
	-rm -f $(fpga_name)_$(top_name)_tb
	-rm -f *.vcd
	-rm -f *.vcd.fst
	-rm -f *.jou
	-rm -f *.log
	-rm -f *.pb
	-rm -f *.wdb
	-rm -rf xsim.dir

# Simulate
iverilog_all: .iverilog.simulate.timestamp
xilinx_all: .xilinx.simulate.timestamp

# Synthesize
synthesize_design: clean_global
